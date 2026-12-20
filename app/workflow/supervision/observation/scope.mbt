///|
fn field(value : Json, key : String) -> Json {
  @jsonio.field(value, key)
}

///|
fn optional(value : Json, key : String, fallback : Json) -> Json {
  match value {
    Object(m) => m.get(key).unwrap_or(fallback)
    _ => fallback
  }
}

///|
fn strings(value : Json) -> Bool {
  value is Array(items) && items.all(item => item is String(_))
}

///|
fn valid_review(item : Json) -> Bool {
  item is { "base": String(_), "head": String(_), .. } &&
  optional(item, "reviewer", "") is String(_) &&
  optional(item, "returnEventId", "") is String(_)
}

///|
fn scope_error(group : Array[Json], spec : Json) -> String? {
  let launches = group.filter(s => s is { "kind": "launch", .. })
  if launches.length() > 1 {
    return Some("task_ambiguous")
  }

  if group.is_empty() {
    return Some("session_missing")
  }

  guard spec is Object(_) else { return Some("task_unregistered") }

  if launches.is_empty() {
    return Some("launch_missing")
  }

  guard field(spec, "acknowledged") is (True | False) &&
    strings(field(spec, "prs")) else {
    return Some("invalid_scope")
  }
  guard optional(spec, "acceptedReviews", []) is Array(reviews) &&
    reviews.all(valid_review) else {
    return Some("invalid_reviews")
  }

  if !strings(optional(spec, "acceptedConditions", [])) {
    return Some("invalid_conditions")
  }

  guard spec is { "worker": String(worker), .. } && !worker.is_empty() else {
    return Some("worker_missing")
  }
  let seen : Set[String] = Set([])

  for s in group {
    guard s is { "kind": String(kind), "pending": _, "autonomyBound": _, .. } &&
      (kind == "launch" || kind == "review") else {
      return Some("invalid_session")
    }
    let owner = field(
      s,
      if kind == "launch" {
        "threadId"
      } else {
        "workerThreadId"
      },
    )

    if owner != Json::string(worker) {
      return Some("worker_mismatch")
    }

    guard field(s, "threadId") is (Null | String(_)) else {
      return Some("invalid_session")
    }
    let id = session_key(s)
    if seen.contains(id) {
      return Some("task_ambiguous")
    }

    seen.add(id)
  }

  if field(spec, "prsKnown") != @json.to_json(true) {
    return Some("prs_unconfirmed")
  }

  None
}

///|
fn session_key(s : Json) -> String {
  let child = match field(s, "threadId") {
    String(id) if !id.is_empty() => id
    _ => "missing"
  }

  let kind = @jsonio.as_text(field(s, "kind"))
  let task = @jsonio.as_text(field(s, "taskId"))
  "\{kind}:\{task}:\{child}"
}
