///|
const GENERATION : String = "generation"

///|
/// A confirmed launch and review in a scratch state root, as the session writes them.
priv struct ReturnRig {
  root : String
  env : @environment.Env
  directory : String
  return_event : String
}

///|
fn ReturnRig::new(extra~ : Array[(String, String)] = []) -> ReturnRig {
  let root = "\{@ostestkit.temp_base()}/crew-return-\{@store.new_uuid()}"
  let vars = [("HOME", root), ("XDG_STATE_HOME", root)]
  vars.append(extra)
  let env = @testkit.env_of(vars)
  let directory = @store.state_directory(env.state_root(), "review", "a")
  let return_event = review_return_event_id(
    parent="parent",
    generation=GENERATION,
    task="task",
    worker="worker",
    round=1,
    base="base",
    head="head",
  )
  let rig = { root, env, directory, return_event, }

  rig.save("launch", "project\ntask", "state", {
    "parentThreadId": "parent",
    "autonomyGeneration": GENERATION,
    "threadId": "worker",
  })
  rig.save_review("state", rig.review({}))
  rig
}

///|
fn ReturnRig::review(self : ReturnRig, changes : Map[String, Json]) -> Json {
  let record : Map[String, Json] = {
    "reviewer": "reviewer",
    "parentThreadId": "parent",
    "autonomyGeneration": GENERATION,
    "autonomyEventId": "crew-review-1",
    "autonomyReturnEventId": Json::string(self.return_event),
    "autonomyReturnRound": 1,
    "candidate": {
      "taskId": "task",
      "projectId": "project",
      "workerChatId": "worker",
      "base": "base",
      "head": "head",
    },
  }

  for key, value in changes {
    if value is Null {
      record.remove(key)
    } else {
      record[key] = value
    }
  }

  Json::object(record)
}

///|
fn ReturnRig::save(
  self : ReturnRig,
  kind : String,
  key : String,
  name : String,
  record : Json,
) -> Unit {
  let directory = @store.state_directory(self.env.state_root(), kind, key)
  @store.save_json("\{directory}/\{name}.json", record, exclusive=false) catch {
    _ => abort("save failed")
  }
}

///|
fn ReturnRig::save_review(
  self : ReturnRig,
  name : String,
  record : Json,
) -> Unit {
  @store.save_json("\{self.directory}/\{name}.json", record, exclusive=false) catch {
    _ => abort("save failed")
  }
}

///|
fn ReturnRig::shown(self : ReturnRig) -> Map[String, Json]? {
  let records = @store.read_records(self.directory) catch {
    _ => abort("read failed")
  }

  match (records.pending, records.state) {
    (Some(Object(pending)), _) => Some(pending)
    (_, Some(Object(state))) => Some(state)
    _ => None
  }
}

///|
async fn ReturnRig::delivery(self : ReturnRig, history : Json?) -> Json {
  let shown = review_return_delivery(
    self.env,
    self.directory,
    self.shown(),
    (pending, state) => if pending is Some(_) { pending } else { state },
    _ => history,
  ) catch {
    _ => abort("lookup failed")
  }
  @ostestkit.remove_tree(self.root)
  shown
}

///|
fn receipt(
  event : String,
  caller : String,
  kind : String,
  outcome : String,
  generation~ : String = GENERATION,
) -> Json {
  {
    "generation": Json::string(generation),
    "eventId": Json::string(event),
    "caller": Json::string(caller),
    "kind": Json::string(kind),
    "outcome": Json::string(outcome),
    "created": 1,
    "acknowledgement": Json::null(),
  }
}

///|
fn request_receipt() -> Json {
  receipt("crew-review-1", "worker", "delegate", "done")
}

///|
fn settled(status : String, event : String, reason? : String) -> Json {
  let shown : Map[String, Json] = {
    "status": Json::string(status),
    "eventId": Json::string(event),
  }

  if reason is Some(reason) {
    shown["reason"] = Json::string(reason)
  }

  Json::object(shown)
}

///|
fn outside(reason : String) -> Json {
  { "status": "not_applicable", "reason": Json::string(reason) }
}

///|
test "a return event ID is fixed by its request and differs for another round or version" {
  let id = fn(round : Int32, head : String) {
    review_return_event_id(
      parent="parent",
      generation=GENERATION,
      task="task",
      worker="worker",
      round~,
      base="base",
      head~,
    )
  }

  assert_eq(id(1, "head"), id(1, "head"))
  assert_true(id(1, "head") != id(2, "head"))
  assert_true(id(1, "head") != id(1, "other"))
  assert_true(id(1, "head").length() <= 256)
}

///|
async test "each host outcome of the return is told apart" {
  for
    pair in [
      ("done", "processed"),
      ("pending", "pending"),
      ("not_sent", "not_sent"),
      ("unknown", "unknown"),
    ] {
    let (outcome, status) = pair
    let rig = ReturnRig::new()
    let shown = rig.delivery(
      Some([receipt(rig.return_event, "reviewer", "event", outcome)]),
    )

    assert_eq(shown, settled(status, rig.return_event))
  }

  let rig = ReturnRig::new()
  let shown = rig.delivery(
    Some([receipt(rig.return_event, "reviewer", "event", "recovered")]),
  )

  assert_eq(
    shown,
    settled("unverifiable", rig.return_event, reason="outcome_unrecognized"),
  )
}

///|
async test "a missing return is reported only while the request's receipt is still listed" {
  let listed = ReturnRig::new()

  assert_eq(
    listed.delivery(
      Some([receipt("other", "reviewer", "event", "done"), request_receipt()]),
    ),
    settled("no_record", listed.return_event),
  )
  let rotated = ReturnRig::new()

  assert_eq(
    rotated.delivery(Some([receipt("other", "reviewer", "event", "done")])),
    settled("unverifiable", rotated.return_event, reason="history_out_of_range"),
  )
  let other_generation = ReturnRig::new()

  assert_eq(
    other_generation.delivery(
      Some([
        receipt("crew-review-1", "worker", "delegate", "done", generation="old"),
      ]),
    ),
    settled(
      "unverifiable",
      other_generation.return_event,
      reason="history_out_of_range",
    ),
  )
}

///|
async test "a receipt from another sender, kind or generation is not tied to the request" {
  for
    made in [
      (event : String) => receipt(event, "worker", "event", "done"),
      event => receipt(event, "reviewer", "continue", "done"),
    ] {
    let rig = ReturnRig::new()

    assert_eq(
      rig.delivery(Some([made(rig.return_event), request_receipt()])),
      settled("unverifiable", rig.return_event, reason="receipt_mismatch"),
    )
  }

  let rig = ReturnRig::new()

  assert_eq(
    rig.delivery(
      Some([
        receipt(rig.return_event, "reviewer", "event", "done", generation="old"),
        request_receipt(),
      ]),
    ),
    settled("no_record", rig.return_event),
  )
}

///|
async test "an unreadable or malformed history proves nothing" {
  for history in [None, Some(Json::string("x")), Some([Json::number(1)])] {
    let rig = ReturnRig::new()

    assert_eq(
      rig.delivery(history),
      settled("unverifiable", rig.return_event, reason="history_unavailable"),
    )
  }
}

///|
async test "a return is tied only to a record and delegation that agree" {
  let unrelated = ReturnRig::new()
  unrelated.save("launch", "project\ntask", "state", {
    "parentThreadId": "parent",
    "autonomyGeneration": GENERATION,
    "threadId": "another-worker",
  })

  assert_eq(
    unrelated.delivery(Some([request_receipt()])),
    settled(
      "unverifiable",
      unrelated.return_event,
      reason="delegation_unconfirmed",
    ),
  )
  let rebound = ReturnRig::new()
  rebound.save_review("state", rebound.review({ "autonomyReturnRound": 2 }))

  assert_eq(
    rebound.delivery(Some([request_receipt()])),
    settled("unverifiable", rebound.return_event, reason="record_invalid"),
  )
  let unknown_reviewer = ReturnRig::new()
  unknown_reviewer.save_review(
    "state",
    unknown_reviewer.review({ "reviewer": Json::null() }),
  )

  assert_eq(
    unknown_reviewer.delivery(Some([request_receipt()])),
    settled(
      "unverifiable",
      unknown_reviewer.return_event,
      reason="reviewer_unknown",
    ),
  )
}

///|
async test "a request that changes during the lookup keeps the earlier result out" {
  let rig = ReturnRig::new()
  let next = review_return_event_id(
    parent="parent",
    generation=GENERATION,
    task="task",
    worker="worker",
    round=2,
    base="base",
    head="next",
  )
  let shown = review_return_delivery(
    rig.env,
    rig.directory,
    rig.shown(),
    (pending, state) => if pending is Some(_) { pending } else { state },
    _ => {
      rig.save_review(
        "pending",
        rig.review({
          "status": "sending",
          "autonomyReturnEventId": Json::string(next),
          "autonomyReturnRound": 2,
        }),
      )
      Some([receipt(rig.return_event, "reviewer", "event", "done")])
    },
  ) catch {
    _ => abort("lookup failed")
  }

  assert_eq(
    shown,
    settled("unverifiable", rig.return_event, reason="request_changed"),
  )
  @ostestkit.remove_tree(rig.root)
}

///|
async test "the lookup leaves the records as they were" {
  let rig = ReturnRig::new()
  let before = @store.read_records(rig.directory) catch {
    _ => abort("read failed")
  }
  ignore(
    review_return_delivery(
      rig.env,
      rig.directory,
      rig.shown(),
      (pending, state) => if pending is Some(_) { pending } else { state },
      _ => Some([receipt(rig.return_event, "reviewer", "event", "done")]),
    ) catch {
      _ => abort("lookup failed")
    },
  )
  let after = @store.read_records(rig.directory) catch {
    _ => abort("read failed")
  }

  assert_eq(after.loaded, before.loaded)
  assert_eq(after.pending, None)
  @ostestkit.remove_tree(rig.root)
}

///|
async test "requests outside the automatic lookup say why" {
  let done = fn(rig : ReturnRig) -> Json? {
    Some([receipt(rig.return_event, "reviewer", "event", "done")])
  }
  let manual = ReturnRig::new()
  manual.save_review(
    "state",
    manual.review({
      "parentThreadId": Json::null(),
      "autonomyGeneration": Json::null(),
      "autonomyEventId": Json::null(),
      "autonomyReturnEventId": Json::null(),
    }),
  )

  assert_eq(manual.delivery(done(manual)), outside("manual_review"))
  let legacy = ReturnRig::new()
  legacy.save_review(
    "state",
    legacy.review({
      "autonomyReturnEventId": Json::null(),
      "autonomyReturnRound": Json::null(),
    }),
  )

  assert_eq(legacy.delivery(done(legacy)), outside("legacy_request"))
  let refused = ReturnRig::new()
  refused.save_review("pending", refused.review({ "status": "refused" }))

  assert_eq(refused.delivery(done(refused)), outside("refused_request"))
  let t3 = ReturnRig::new(extra=[("T3CODE_THREAD_ID", "t")])

  assert_eq(t3.delivery(done(t3)), outside("t3"))
  let cloud = ReturnRig::new(extra=[("HARNEXUS_EXECUTION_ENV", "cloud")])

  assert_eq(cloud.delivery(done(cloud)), outside("cloud"))
  let empty = ReturnRig::new()
  @ostestkit.remove_tree(empty.directory)

  assert_eq(empty.delivery(None), outside("no_request"))
}

///|
async test "a request sent after the caller read its record is not shown beside the earlier version" {
  let rig = ReturnRig::new()
  let shown = rig.shown()
  rig.save_review("state", rig.review({ "autonomyEventId": "crew-review-2" }))
  let delivery = review_return_delivery(
    rig.env,
    rig.directory,
    shown,
    (pending, state) => if pending is Some(_) { pending } else { state },
    _ => Some([receipt(rig.return_event, "reviewer", "event", "done")]),
  ) catch {
    _ => abort("lookup failed")
  }

  assert_eq(delivery, { "status": "unverifiable", "reason": "request_changed" })
  @ostestkit.remove_tree(rig.root)
}
