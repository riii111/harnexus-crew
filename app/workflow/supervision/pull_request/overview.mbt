///|
async fn query(
  run : Query,
  command : String,
  url : String,
) -> Json raise @failure.TaskFailed {
  guard run(["gh-loupe", "pr", command, url], None)
    is { "schemaVersion": Number(1, ..), "data": data, .. } else {
    @failure.fail("unsupported PR schema")
  }
  data
}

///|
fn checks_summary(
  checks : Json,
  key : String,
) -> Json raise @failure.TaskFailed {
  guard count(@jsonio.field(checks, key)) is Some(total) &&
    count(@jsonio.field(checks, "passed")) is Some(passed) &&
    count(@jsonio.field(checks, "pending")) is Some(pending) &&
    count(@jsonio.field(checks, "failed")) is Some(failed) &&
    passed <= total &&
    pending <= total - passed &&
    failed == total - passed - pending else {
    @failure.fail("inconsistent PR checks")
  }
  let summary : Map[String, Json] = {
    "passed": @json.to_json(passed),
    "pending": @json.to_json(pending),
    "failed": @json.to_json(failed),
  }
  summary[key] = @json.to_json(total)
  Json::object(summary)
}

///|
fn text(value : Json) -> Json {
  if value is String(_) {
    value
  } else {
    Json::null()
  }
}

///|
async fn observe(
  run : Query,
  url : String,
  ended : Bool,
  issues : Array[String],
  include_reviews~ : Bool = true,
) -> (Json, Json) raise @failure.TaskFailed {
  let data = query(run, "overview", url)
  let pr = @jsonio.field(data, "pullRequest")
  guard pr
    is {
      "url": String(actual),
      "headRefOid": String(head),
      "state": String(state),
      "mergeStateStatus": String(merge),
      ..
    } &&
    actual.to_lower() == url.to_lower() &&
    state is ("OPEN" | "MERGED" | "CLOSED") else {
    @failure.fail("PR head unavailable")
  }

  if ended && state == "OPEN" {
    issues.push("pr_watch_unavailable:\{url}")
  }

  let checks = @jsonio.field(data, "checks")
  let required = checks_summary(checks, "required")
  let all = checks_summary(@jsonio.field(checks, "all"), "total")
  let threads = @jsonio.field(data, "reviewThreads")
  guard count(@jsonio.field(threads, "unresolved")) is Some(unresolved) else {
    @failure.fail("PR threads unavailable")
  }
  let ids : Array[String] = []

  if unresolved > 0 {
    guard @jsonio.field(query(run, "review-threads", url), "reviewThreads")
      is Array(items) &&
      items.length() == unresolved else {
      @failure.fail("PR review threads unavailable")
    }

    for item in items {
      guard item is { "id": String(id), .. } else {
        @failure.fail("PR review thread identity unavailable")
      }
      ids.push(id)
    }
  }

  // Review failures leave CI and conflicts usable.
  let reviews = if include_reviews {
    submitted_reviews(query(run, "reviews", url), head) catch {
      _ => Json::null()
    }
  } else {
    Json::null()
  }

  let confirmed = query(run, "overview", url)
  let current = @jsonio.field(confirmed, "pullRequest")

  guard @jsonio.as_text(@jsonio.field(current, "url")).to_lower() ==
    actual.to_lower() &&
    ["headRefOid", "state", "mergeStateStatus", "isDraft"].all(key => {
      @jsonio.field(current, key) == @jsonio.field(pr, key)
    }) &&
    @jsonio.field(confirmed, "checks") == checks &&
    @jsonio.field(confirmed, "reviewThreads") == threads else {
    @failure.fail("PR changed during observation")
  }

  let version = "\{url}:\{head}"

  if state != "OPEN" {
    issues.push("pr_\{state.to_lower()}:\{version}")
  }

  if merge == "DIRTY" {
    issues.push("pr_conflict:\{version}")
  }

  if truthy(@jsonio.field(required, "failed")) {
    issues.push("ci_failed:\{version}")
  } else if !truthy(@jsonio.field(required, "required")) {
    issues.push("ci_unknown:\{version}")
  }

  for id in ids {
    issues.push("review_unresolved:\{url}:\{id}")
  }

  let progress : Json = [
    @json.to_json(head),
    @json.to_json(state),
    @json.to_json(merge),
    sorted_fields(checks),
    sorted_fields(threads),
  ]
  let draft = @jsonio.field(pr, "isDraft")
  let facts : Json = {
    "head": @json.to_json(head),
    "state": @json.to_json(state),
    "checks": required,
    "allChecks": all,
    "base": text(@jsonio.field(pr, "baseRefOid")),
    "draft": if draft is (True | False) {
      draft
    } else {
      Json::null()
    },
    "mergeState": @json.to_json(merge),
    "reviewDecision": text(@jsonio.field(pr, "reviewDecision")),
    "unresolvedThreads": @json.to_json(unresolved),
    "reviews": reviews,
  }
  (Json::string(progress.stringify()), facts)
}

///|
fn sorted_fields(value : Json) -> Json {
  match value {
    Object(fields) => {
      let keys = fields.keys().collect()
      keys.sort()
      let sorted : Map[String, Json] = Map([])

      for key in keys {
        sorted[key] = sorted_fields(fields[key])
      }

      Json::object(sorted)
    }
    Array(items) => Json::array(items.map(sorted_fields))
    other => other
  }
}
