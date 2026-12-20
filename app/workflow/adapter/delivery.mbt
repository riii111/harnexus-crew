///|
priv struct Delivery {
  outcome : String
  thread_id : String?
}

///|
/// Tries every waiting review once, keeping those surely not shown for the next try.
async fn Adapter::drain(self : Adapter) -> Unit noraise {
  if !self.writing || !self.ready {
    return
  }

  let waiting = self.deps.observations.read_pending_items() catch {
    failed => {
      self.log_failure("pending_unreadable", failed)
      return
    }
  }

  // Missing queues still need their initial file, so skip only an existing empty list.
  if waiting is Some([]) {
    return
  }

  let settled : Map[String, Bool] = Map([])

  for entry in pending_in(waiting.unwrap_or([])) {
    if !should_retry(self.deliver(entry)) {
      settled[entry.review.key] = true
    }
  }

  // Only the reviews settled here leave the list, so one another adapter added meanwhile stays.
  self.deps.observations.remove_pending(settled) catch {
    failed => self.log_failure("pending_unwritable", failed)
  }
}

///|
async fn Adapter::deliver(
  self : Adapter,
  entry : PendingReview,
) -> String noraise {
  @store.with_lock(self.deps.locks, lock_name(entry.review.reviewer), () => {
    self.deliver_locked(entry)
  }) catch {
    _ => "not_kept"
  }
}

///|
async fn Adapter::deliver_locked(
  self : Adapter,
  entry : PendingReview,
) -> String noraise {
  let review = entry.review
  let store = self.deps.store

  match store.read_state(review.key) {
    Sent => return "done"
    Held => return "held"
    _ => ()
  }

  match store.claim(review.key) {
    Taken =>
      return if store.read_state(review.key) is Sent {
        "done"
      } else {
        "reserved"
      }
    Failed => return "not_kept"
    Claimed => ()
  }

  if (Ok(store.keep_unsent(review)) catch { e => Err(e) }) is Err(_) {
    store.unclaim(review.key)
    return "not_kept"
  }

  let chats = store.read_chats() catch {
    _ => {
      store.unclaim(review.key)
      return "held"
    }
  }

  let text = @host.review_text(review)

  // While a chat's first review waits for its first turn, a later review of the same reviewer waits too, so it is neither shown first nor opens another chat.
  let recorded = self.deps.observations.read_opening(review.reviewer) catch {
    _ => {
      store.unclaim(review.key)
      return "awaiting_chat"
    }
  }

  if recorded is Some(opening) && opening.key != review.key {
    store.unclaim(review.key)
    return "awaiting_chat"
  }

  let mut shown : Delivery? = None

  if chats.get(review.reviewer) is Some(chat) {
    let posted = self.post_text(review.reviewer, text)
    if !(posted.outcome == "rejected" && posted.reason() == Some("unbound")) {
      shown = Some({ outcome: posted.outcome, thread_id: Some(chat.thread_id), })
    }

    // A message from the chat goes to the session that ran this review, which a chat kept from before may not name yet.
    if (posted.outcome == "done" || posted.outcome == "unknown") &&
      entry.session_id is Some(session) &&
      chat.session != Some(session) {
      store.keep_chat(review.reviewer, {
        thread_id: chat.thread_id,
        session: entry.session_id,
      }) catch {
        failed => self.log_failure("chat_unwritable", failed)
      }
    }
  }

  let delivery = match shown {
    Some(delivery) => delivery
    None => self.open_chat(entry, text)
  }

  if delivery.outcome == "done" || delivery.outcome == "unknown" {
    store.mark_sent(review, delivery.thread_id) catch {
      _ =>
        (self.deps.log)([
          ("step", Json::string("sent_not_recorded")),
          ("key", Json::string(review.key)),
        ])
    }
  } else {
    store.unclaim(review.key)
  }

  delivery.outcome
}

///|
async fn Adapter::open_chat(
  self : Adapter,
  entry : PendingReview,
  text : String,
) -> Delivery noraise {
  let review = entry.review
  let listed = self.request("list_projects", [
    ("callerThreadId", Json::string(entry.parent_thread_id)),
  ])

  if listed.outcome != "done" {
    return { outcome: "not_sent", thread_id: None, }
  }

  guard self.review_project(listed.field("result")) is Some(project_id) else {
    return { outcome: "no_project", thread_id: None, }
  }

  // To avoid creating another chat after an unknown result, record its opening review before sending the create request.
  let recorded = Ok(
    self.deps.observations.keep_opening(review.reviewer, {
      key: review.key,
      text,
      session_id: entry.session_id,
      showing: false,
    }),
  ) catch {
    e => Err(e)
  }

  if recorded is Err(_) {
    return { outcome: "not_kept", thread_id: None, }
  }

  let title = "\{@host.CLOUD_MARK} Review｜\{review.task_id.unwrap_or(review.reviewer)}"
  let created = self.request("create_conversation", [
    ("conversationId", Json::string(review.reviewer)),
    ("callerThreadId", Json::string(entry.parent_thread_id)),
    (
      "arguments",
      object([
        (
          "target",
          object([
            ("type", Json::string("project")),
            ("projectId", Json::string(project_id)),
            ("environment", object([("type", Json::string("local"))])),
          ]),
        ),
        ("title", Json::string(title)),
        ("model", Json::string(REVIEW_CHAT_MODEL)),
      ]),
    ),
  ])
  let thread_id = text_or_none(created.field("threadId"))

  // An unknown create may still bind the chat and open its first turn later, so only a create surely not carried out lets the record go.
  if created.outcome != "done" && created.outcome != "unknown" {
    self.deps.observations.drop_opening(review.reviewer) catch {
      _ => ()
    }
  }

  if thread_id is Some(thread_id) {
    self.deps.store.keep_chat(review.reviewer, {
      thread_id,
      session: entry.session_id,
    }) catch {
      _ => ()
    }
  }

  // A conversation the bridge already binds opens no turn, so the review is posted to its chat instead.
  if created.outcome == "done" && created.field("existing") is Some(True) {
    self.deps.observations.drop_opening(review.reviewer) catch {
      _ => ()
    }

    let posted = self.post_text(review.reviewer, text)
    return { outcome: posted.outcome, thread_id, }
  }

  { outcome: created.outcome, thread_id, }
}

///|
fn Adapter::review_project(self : Adapter, result : Json?) -> String? {
  @bridge.find_project_id(result, self.deps.review_home)
}

///|
/// Serializes a chat's first review and report whether it may have been shown.
async fn Adapter::show_opening(
  self : Adapter,
  reviewer : String,
  show : async (String) -> Bool noraise,
) -> Bool noraise {
  @store.with_lock(self.deps.locks, "opening-\{lock_name(reviewer)}", () => {
    let observations = self.deps.observations
    let record = match
      (Ok(observations.read_opening(reviewer)) catch { e => Err(e) }) {
      Ok(Some(found)) => found
      _ => return false
    }

    // The previous connection may have ended after showing the review, so never show one already marked as showing again.
    if record.showing {
      (self.deps.log)([
        ("step", Json::string("opening_maybe_shown")),
        ("reviewer", Json::string(reviewer)),
        ("key", Json::string(record.key)),
      ])
      observations.drop_opening(reviewer) catch {
        _ => ()
      }
      return false
    }

    if (Ok(observations.keep_opening(reviewer, { ..record, showing: true, })) catch {
        e => Err(e)
      })
      is Err(_) {
      return false
    }

    let shown = show(record.text)

    // A post surely not carried out may be repeated, so its record is put back as it was for the next connection.
    if shown {
      observations.drop_opening(reviewer) catch {
        _ => ()
      }
    } else {
      observations.keep_opening(reviewer, record) catch {
        _ => ()
      }
    }

    shown
  }) catch {
    _ => false
  }
}

///|
async fn Adapter::bind_opening(
  self : Adapter,
  reviewer : String,
  thread_id : String,
  chats : Map[String, Chat],
  bindings : Array[Json],
  conflicts : Json?,
) -> String? noraise {
  let opening = self.deps.observations.read_opening(reviewer) catch {
    _ => return None
  }
  guard opening is Some(record) else { return None }

  for other, chat in chats {
    if (other == reviewer) != (chat.thread_id == thread_id) {
      return record.session_id
    }
  }

  for binding in bindings {
    if (text_member(binding, "conversationId") == Some(reviewer)) !=
      (text_member(binding, "threadId") == Some(thread_id)) {
      return record.session_id
    }
  }

  if conflicts is Some(Array(ids)) && ids.contains(Json::string(thread_id)) {
    return record.session_id
  }

  if self.writing && reviewer != "" && thread_id != "" {
    self.deps.store.bind_review(record, reviewer, thread_id) catch {
      failed => self.log_failure("review_unwritable", failed)
    }
  }

  record.session_id
}

///|
fn lock_name(reviewer : String) -> String {
  "reviewer-\{short_hash(reviewer)}"
}

///|
fn should_retry(outcome : String) -> Bool {
  // To avoid showing a review twice after an unknown result, retry only outcomes that prove it was not shown.
  match outcome {
    "not_sent"
    | "awaiting_chat"
    | "rejected"
    | "invalid"
    | "no_project"
    | "not_kept"
    | "held" => true
    _ => false
  }
}
