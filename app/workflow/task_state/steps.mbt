///|
fn Rows::session(
  self : Rows,
  name : String,
  step : SessionKind,
  key : String,
  target : Json,
) -> Unit {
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
      match step {
        Implementation => ImplementationWorking
        IndependentReview => IndependentReviewRequested
      },
      Json::object(fields),
    )
  }

  let review = @jsonio.field(target, "review")

  if turn is String("completed") &&
    step is Implementation &&
    !issues.contains("crew_pending") &&
    !issues.contains("binding_unconfirmed") {
    self.add(
      Some(name),
      CompletionConfirmationNeeded,
      Json::object(fields),
      reason="turn_completed",
    )
  }

  if turn is String("completed") && !(review is Null) {
    if @jsonio.field(review, "basis") is String(basis) {
      self.add(
        Some(name),
        ReviewReturnProcessed,
        Json::object(fields),
        reason=basis,
      )
    } else {
      let reasons = ["return", "reason"]
        .map(k => text(@jsonio.field(review, k)))
        .filter(s => s != "")
      self.add(
        Some(name),
        ReviewReturnUnconfirmed,
        Json::object(fields),
        reason=reasons.join(":"),
      )
    }
  }
}

///|
fn Rows::conditions(self : Rows, review : Review) -> Unit {
  for condition in array(@jsonio.field(review.request, "conditions")) {
    let before = @jsonio.field(condition, "when") is String("before_merge")

    let assignment : @assignments.Assignment = if @jsonio.field(
        condition, "accepted",
      )
      is True {
      if before {
        MergeConditionAccepted
      } else {
        FollowUpAccepted
      }
    } else {
      let owner = @assignments.condition_owner(
        text(@jsonio.field(condition, "owner")),
      )

      if before {
        MergeConditionOpen(owner)
      } else {
        FollowUpOpen(owner)
      }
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
    self.add(Some(review.task), assignment, reference)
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
fn Rows::checks(self : Rows, name : String, url : String, facts : Json) -> Unit {
  let checks = @jsonio.field(facts, "checks")
  if quantity(checks, "required") == 0 {
    return
  }

  let reference : Json = { "pr": url, "head": @jsonio.field(facts, "head") }
  let pending = quantity(checks, "pending")
  if pending > 0 {
    self.add(Some(name), CiPending, reference, count=Some(pending))
  } else if quantity(checks, "failed") == 0 {
    self.add(
      Some(name),
      CiPassed,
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
) -> Unit {
  let (name, detail) = match reason.find(":") {
    Some(i) => (reason[:i].to_owned(), reason[i + 1:].to_owned())
    None => (reason, "")
  }

  match kind {
    Scope(task) =>
      self.add(Some(task), AllUnobservable, { "task": task }, reason~, carry~)
    Other => self.add(None, AllUnobservable, { "record": key }, reason~, carry~)
    Session(task, step, _) => {
      let assignment : @assignments.Assignment = match (step, name) {
        (_, "crew_pending") => HandoffPending
        (_, "binding_unconfirmed") => HandoffUnconfirmed
        (Implementation, "stalled") => ImplementationStalled
        (Implementation, "failed") => ImplementationFailed
        (Implementation, "interrupted") => ImplementationInterrupted
        (Implementation, _) => ImplementationUnobservable
        (IndependentReview, "stalled") => IndependentReviewStalled
        (IndependentReview, "failed") => IndependentReviewFailed
        (IndependentReview, "interrupted") => IndependentReviewInterrupted
        (IndependentReview, _) => IndependentReviewUnobservable
      }

      self.add(Some(task), assignment, { "session": key }, reason=name, carry~)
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
          ReviewThreadsUnresolved,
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

      let (assignment, count) : (@assignments.Assignment, Int32?) = match name {
        "ci_failed" => (CiFailed, failed_count(facts, value))
        "ci_unknown" => (CiRequiredUnknown, None)
        "pr_conflict" => (ConflictConflicting, Some(1))
        "pr_merged" | "pr_closed" => (CompletionReportUnconfirmed, Some(1))
        _ => (PrUnobservable, Some(1))
      }

      self.add(Some(task), assignment, reference, reason=name, count~, carry~)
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
