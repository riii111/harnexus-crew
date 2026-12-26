///|
fn structured_verdict(
  expected : Json,
  record : Json,
  findings : Json,
  now : Double,
) -> Result[String, String] {
  for
    key in [
      "parentThreadId", "generation", "eventId", "workerThreadId", "reviewerThreadId",
      "taskId", "base", "head", "requestEventId",
    ] {
    guard @jsonio.field(expected, key) is String(value) &&
      !value.trim().is_empty() &&
      @jsonio.field(record, key) == Json::string(value) else {
      return Err("verdict_identity_mismatch")
    }
  }
  guard commit_id(@jsonio.field(expected, "base")) &&
    commit_id(@jsonio.field(expected, "head")) &&
    @jsonio.field(expected, "workerThreadId") !=
    @jsonio.field(expected, "reviewerThreadId") &&
    record
    is {
      "at": Number(at, ..),
      "verdict": String(verdict),
      "findingIds": Array(ids),
      "evidence": String(evidence),
      ..
    } &&
    at > 0 &&
    at.floor() == at &&
    at <= now &&
    !evidence.trim().is_empty() &&
    ["lgtm", "changes", "pending"].contains(verdict) else {
    return Err("invalid_verdict")
  }
  let wanted : Set[String] = Set([])

  for id in ids {
    guard id is String(id) && !id.trim().is_empty() && !wanted.contains(id) else {
      return Err("invalid_finding_ids")
    }
    wanted.add(id)
  }

  guard findings is Array(items) else { return Err("findings_unavailable") }
  let recent : Map[String, (Double, Json)] = Map([])

  for item in items {
    guard item
      is {
        "taskId": task,
        "worker": worker,
        "reviewer": reviewer,
        "finding": String(id),
        "base": String(base),
        "head": String(head),
        "at": String(time),
        ..
      } &&
      task == @jsonio.field(expected, "taskId") &&
      worker == @jsonio.field(expected, "workerThreadId") &&
      reviewer == @jsonio.field(expected, "reviewerThreadId") &&
      !id.trim().is_empty() &&
      commit_id(Json::string(base)) &&
      commit_id(Json::string(head)) &&
      @timestamp.parse(time) is Some(timestamp) else {
      return Err("invalid_finding_record")
    }
    let key = Json::array([
      Json::string(id),
      Json::string(base),
      Json::string(head),
      @jsonio.field(item, "reviewEventId"),
    ]).stringify()

    match recent.get(key) {
      Some((previous, _)) if previous == timestamp =>
        return Err("ambiguous_finding")
      Some((previous, _)) if previous > timestamp => ()
      _ => recent[key] = (timestamp, item)
    }
  }

  for id in wanted {
    let key = Json::array([
      Json::string(id),
      @jsonio.field(expected, "base"),
      @jsonio.field(expected, "head"),
      @jsonio.field(expected, "eventId"),
    ]).stringify()

    if !recent.contains(key) {
      return Err("finding_record_missing")
    }
  }

  for _, (_, finding) in recent {
    let decision = @jsonio.field(finding, "decision")
    let resolution = @jsonio.field(finding, "resolution")

    if !["accepted", "rejected", "deferred", "unknown"].contains(
        @jsonio.as_text(decision),
      ) ||
      !["resolved", "unresolved", "unknown"].contains(
        @jsonio.as_text(resolution),
      ) ||
      decision == Json::string("unknown") ||
      (
        decision == Json::string("accepted") &&
        resolution == Json::string("unknown")
      ) {
      return Err("finding_unconfirmed")
    }

    if @jsonio.field(finding, "decision") != Json::string("rejected") &&
      !(@jsonio.field(finding, "decision") == Json::string("accepted") &&
      @jsonio.field(finding, "resolution") == Json::string("resolved")) {
      return Ok("changes")
    }
  }

  Ok(verdict)
}

///|
async fn structured_result(
  run : Query,
  matched : ReviewMatch,
  now : Double,
  rechecked? : Json,
) -> Result[Json, String] noraise {
  let state = matched.state
  let candidate = matched.candidate
  guard state
    is {
      "reviewProtocol": 1,
      "parentThreadId": String(parent),
      "autonomyGeneration": String(generation),
      "autonomyReturnEventId": String(event),
      "autonomyEventId": String(request_event),
      "reviewer": String(reviewer),
      ..
    } &&
    candidate
    is {
      "workerChatId": String(worker),
      "taskId": String(task),
      "base": String(base),
      "head": String(head),
      ..
    } &&
    matched.pending is Null else {
    return Err("request_unconfirmed")
  }
  let expected : Json = {
    "parentThreadId": Json::string(parent),
    "generation": Json::string(generation),
    "eventId": Json::string(event),
    "requestEventId": Json::string(request_event),
    "workerThreadId": Json::string(worker),
    "reviewerThreadId": Json::string(reviewer),
    "taskId": Json::string(task),
    "base": Json::string(base),
    "head": Json::string(head),
  }

  let shown = match rechecked {
    Some(snapshot) => snapshot
    None =>
      run(
        [
          "harnexus-crew", "state", "--parent", parent, "--generation", generation,
        ],
        None,
      ) catch {
        _ => return Err("return_unconfirmed")
      }
  }

  guard @jsonio.field(shown, "parentThreadId") == Json::string(parent) &&
    @jsonio.field(shown, "autonomyGeneration") == Json::string(generation) else {
    return Err("request_unconfirmed")
  }
  guard shown is { "sessions": Array(sessions), .. } else {
    return Err("return_unconfirmed")
  }

  let found = sessions.filter(s => {
    @jsonio.field(s, "statePath") == Json::string(matched.path)
  })

  guard found is [session] &&
    @jsonio.field(session, "pending") is Null &&
    @jsonio.field(session, "autonomyBound") is True else {
    return Err("request_unconfirmed")
  }

  let response = match rechecked {
    Some(_) => @jsonio.field(session, "reviewResult")
    None =>
      run(
        ["harnexus", "autonomy", "review-status"],
        Some({
          "parentThreadId": Json::string(parent),
          "generation": Json::string(generation),
          "eventId": Json::string(event),
        }),
      ) catch {
        _ => return Err("verdict_unavailable")
      }
  }

  if @jsonio.field(response, "verdict") == Json::string("not_recorded") {
    return Err("verdict_missing")
  }

  if !(@jsonio.field(response, "verdict")
    is String("lgtm" | "changes" | "pending")) {
    return Err("verdict_unavailable")
  }

  if @jsonio.field(response, "deliveryOutcome") != Json::string("done") {
    return Err("return_unconfirmed")
  }

  guard @jsonio.field(session, "returnDelivery")
    is { "status": "processed", "eventId": String(delivered), .. } &&
    delivered == event else {
    return Err("return_unconfirmed")
  }

  match structured_verdict(expected, response, matched.findings, now) {
    Ok(verdict) =>
      Ok({
        "verdict": Json::string(verdict),
        "source": Json::string(event),
        "at": @jsonio.field(response, "at"),
      })
    Err(reason) => Err(reason)
  }
}

///|
fn monitor_review_match(
  files : Json,
  task : Json,
  review : Json,
) -> ReviewMatch? {
  guard files is Object(items) else { return None }
  let matches : Array[ReviewMatch] = []

  for path, state in items {
    if !path.has_suffix("/state.json") || !path.contains("/review/") {
      continue
    }

    let candidate = @jsonio.field(state, "candidate")
    if @jsonio.field(candidate, "taskId") != task ||
      @jsonio.field(candidate, "workerChatId") !=
      @jsonio.field(review, "worker") ||
      @jsonio.field(candidate, "head") != @jsonio.field(review, "head") ||
      @jsonio.field(candidate, "base") != @jsonio.field(review, "base") ||
      @jsonio.field(state, "reviewer") != @jsonio.field(review, "reviewer") {
      continue
    }

    let dir = path[:path.rev_find("/").unwrap()].to_owned()
    matches.push({
      path,
      state,
      candidate,
      pending: items.get(dir + "/pending.json").unwrap_or(Json::null()),
      findings: items.get(dir + "/findings.json").unwrap_or(Json::array([])),
    })
  }

  match matches {
    [single] => Some(single)
    _ => None
  }
}
