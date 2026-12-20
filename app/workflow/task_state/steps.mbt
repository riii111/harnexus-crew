///|
fn Rows::session(
  self : Rows,
  name : String,
  step : @rules.Step,
  key : String,
  target : Json,
) -> Unit raise @failure.TaskFailed {
  let fields : Map[String, Json] = { "session": Json::string(key) }

  if @jsonio.field(target, "version") is Object(version) {
    for k, v in version {
      fields[k] = v
    }
  }

  let turn = @jsonio.field(target, "turn")
  let issues = array(@jsonio.field(target, "issues"))

  if turn is String("inProgress") &&
    !issues.contains("crew_pending") &&
    !issues.contains("binding_unconfirmed") {
    self.add(
      Some(name),
      step,
      if step == Implementation {
        Working
      } else {
        Requested
      },
      Json::object(fields),
    )
  }

  let review = @jsonio.field(target, "review")
  if turn is String("completed") && !(review is Null) {
    if @jsonio.field(review, "basis") is String(basis) {
      self.add(
        Some(name),
        ReviewReturn,
        Processed,
        Json::object(fields),
        reason=basis,
      )
    } else {
      let reasons = ["return", "reason"]
        .map(k => text(@jsonio.field(review, k)))
        .filter(s => s != "")
      self.add(
        Some(name),
        ReviewReturn,
        Unconfirmed,
        Json::object(fields),
        reason=reasons.join(":"),
      )
    }
  }
}

///|
fn Rows::conditions(
  self : Rows,
  review : Review,
) -> Unit raise @failure.TaskFailed {
  for condition in array(@jsonio.field(review.request, "conditions")) {
    let step : @rules.Step = if @jsonio.field(condition, "when")
      is String("before_merge") {
      MergeCondition
    } else {
      FollowUp
    }

    let reference : Json = {
      "session": review.key,
      "condition": @jsonio.field(condition, "id"),
      "trigger": @jsonio.field(condition, "trigger"),
      "done": @jsonio.field(condition, "done"),
      "refs": @jsonio.field(condition, "refs"),
      "observed": @jsonio.field(condition, "observed"),
      "recordedFor": review.head,
      "current": review.matches_head.map(Json::boolean).unwrap_or(Json::null()),
    }
    self.add(
      Some(review.task),
      step,
      if @jsonio.field(condition, "accepted") is True {
        Accepted
      } else {
        Open
      },
      reference,
      owner=text(@jsonio.field(condition, "owner")),
    )
  }
}

///|
fn quantity(checks : Json, key : String) -> Int32 {
  match @jsonio.field(checks, key) {
    Number(n, ..) => n.to_int()
    _ => 0
  }
}

///|
fn Rows::checks(
  self : Rows,
  name : String,
  url : String,
  facts : Json,
) -> Unit raise @failure.TaskFailed {
  let checks = @jsonio.field(facts, "checks")
  if quantity(checks, "required") == 0 {
    return
  }

  let reference : Json = { "pr": url, "head": @jsonio.field(facts, "head") }
  let pending = quantity(checks, "pending")
  if pending > 0 {
    self.add(Some(name), Ci, Pending, reference, count=Some(pending))
  } else if quantity(checks, "failed") == 0 {
    self.add(
      Some(name),
      Ci,
      Passed,
      reference,
      count=Some(quantity(checks, "passed")),
    )
  }
}

///|
fn Rows::finding(
  self : Rows,
  kind : Subject,
  key : String,
  reason : String,
  carry : Bool,
  facts : Json,
) -> Unit raise @failure.TaskFailed {
  let (name, detail) = match reason.find(":") {
    Some(i) => (reason[:i].to_owned(), reason[i + 1:].to_owned())
    None => (reason, "")
  }

  match kind {
    Scope(task) =>
      self.add(Some(task), All, Unobservable, { "task": task }, reason~, carry~)
    Other =>
      self.add(None, All, Unobservable, { "record": key }, reason~, carry~)
    Session(task, step, _) => {
      let (stage, status) : (@rules.Step, @rules.Status) = match name {
        "crew_pending" => (Handoff, Pending)
        "binding_unconfirmed" => (Handoff, Unconfirmed)
        "stalled" => (step, Stalled)
        "failed" => (step, Failed)
        "interrupted" => (step, Interrupted)
        _ => (step, Unobservable)
      }

      self.add(
        Some(task),
        stage,
        status,
        { "session": key },
        reason=name,
        carry~,
      )
    }
    Pull(task, url) => {
      let value : Json = if detail.has_prefix(url + ":") {
        Json::string(detail[url.length() + 1:].to_owned())
      } else {
        Json::null()
      }

      if name == "review_unresolved" {
        self.add(
          Some(task),
          ReviewThreads,
          Unresolved,
          { "pr": url, "thread": value },
          carry~,
        )
        return
      }

      let reference : Json = if value is Null {
        { "pr": url }
      } else {
        { "pr": url, "head": value }
      }

      let (step, status, count) : (@rules.Step, @rules.Status, Int32?) = match
        name {
        "ci_failed" => (Ci, Failed, failed_count(facts, value))
        "ci_unknown" => (Ci, RequiredUnknown, None)
        "pr_conflict" => (Conflict, Conflicting, Some(1))
        "pr_merged" | "pr_closed" => (Completion, ReportUnconfirmed, Some(1))
        _ => (Pr, Unobservable, Some(1))
      }
      self.add(Some(task), step, status, reference, reason=name, count~, carry~)
    }
  }
}

///|
fn failed_count(facts : Json, head : Json) -> Int32? {
  guard !(facts is Null) && @jsonio.field(facts, "head") == head else {
    return None
  }

  Some(quantity(@jsonio.field(facts, "checks"), "failed"))
}
