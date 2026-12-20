///|
fn integer(value : Json) -> Bool {
  guard value is Number(n, repr~) && n.to_int64().to_double() == n else {
    return false
  }
  !(repr is Some(s) && (s.contains(".") || s.contains("e") || s.contains("E")))
}

///|
fn target_from_progress(
  child : String,
  result : Json,
  now_ms : Double,
) -> (Json, Json) {
  let missing = (Json::null(), Json::null())
  guard result
    is {
      "outcome": "done",
      "childThreadId": String(id),
      "observedAt": Number(at, ..),
      "turnId": String(turn),
      "status": String(status),
      ..
    } &&
    id == child &&
    integer(field(result, "observedAt")) &&
    at >= now_ms - 120000 &&
    at <= now_ms + 30000 &&
    !turn.is_empty() &&
    ["inProgress", "completed", "failed", "interrupted"].contains(status) else {
    return missing
  }
  let token = field(result, "progressToken")
  if status == "inProgress" && !(token is String(t) && !t.is_empty()) {
    return (Json::string(status), Json::null())
  }

  let progress : Json = [Json::string(turn), Json::string(status), token]
  (Json::string(status), Json::string(progress.stringify()))
}

///|
async fn progress(source : Source, s : Json) -> (Json, Json) noraise {
  guard s is { "threadId": String(child), .. } && !child.is_empty() else {
    return (Json::null(), Json::null())
  }
  let payload : Json = {
    "threadId": Json::string(source.parent),
    "generation": Json::string(source.generation),
    "childThreadId": Json::string(child),
  }
  let result = (source.run)(
    ["harnexus", "observer", "progress", source.observer],
    Some(payload),
  ) catch {
    _ => return (Json::null(), Json::null())
  }
  target_from_progress(child, result, ((source.clock)() * 1000).trunc())
}

///|
async fn observe_session(
  source : Source,
  s : Json,
  spec : Json,
  automatic : Bool,
) -> Json? raise @failure.TaskFailed {
  let acknowledged = field(spec, "acknowledged") is True
  let review = field(s, "kind") == Json::string("review")
  if acknowledged && !review {
    return None
  }

  let (turn, token) = if acknowledged {
    (Json::null(), Json::string("acknowledged"))
  } else {
    progress(source, s)
  }

  let issues : Array[Json] = []

  if !acknowledged {
    if turn is String("failed" | "interrupted") {
      issues.push(turn)
    }

    if field(s, "pending") != Json::null() {
      issues.push("crew_pending")
    }

    if field(s, "autonomyBound") != @json.to_json(true) {
      issues.push("binding_unconfirmed")
    }
  }

  let target : Map[String, Json] = {
    "progress": token,
    "turn": turn,
    "issues": Json::array(issues),
    "complete": @json.to_json(acknowledged),
  }

  if review {
    let base = field(s, "base")
    let head = field(s, "head")
    guard optional(spec, "acceptedConditions", []) is Array(settled) &&
      optional(spec, "acceptedReviews", []) is Array(accepted) else {
      @failure.fail("invalid review scope")
    }
    let request = review_request(source, s, settled)
    target["version"] = { "base": base, "head": head }
    target["request"] = request

    if acknowledged {
      guard request is { "conditions": Array(conditions), .. } &&
        conditions.any(c => c is { "accepted": false, .. }) else {
        return None
      }
    } else {
      let judgement = review_judgement(s, turn, accepted, automatic)
      target["review"] = judgement
      target["complete"] = @json.to_json(
        field(judgement, "basis") != Json::null(),
      )

      if token is String(_) {
        let versioned : Json = [base, head, token]
        target["progress"] = Json::string(versioned.stringify())
      }
    }
  }

  Some(Json::object(target))
}
