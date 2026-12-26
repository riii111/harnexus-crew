///|
type Query = async (Array[String], Json?) -> Json raise @failure.TaskFailed

///|
pub async fn report_observation(
  run : Query,
  url : String,
  repositories : Array[String],
) -> Json raise @failure.TaskFailed {
  if !authorized_url(url, repositories) {
    @failure.fail("PR is outside the authorized repositories")
  }

  let issues : Array[String] = []
  let (_, facts) = observe(run, url, false, issues)
  { "issues": @json.to_json(issues), "pr": facts }
}

///|
fn repository(url : String) -> String? {
  guard url.split("/").collect()
    is ["https:", "", "github.com", owner, repo, "pull", number] &&
    !owner.is_empty() &&
    !repo.is_empty() &&
    !number.is_empty() &&
    number[0] != '0' &&
    number.iter().all(c => c >= '0' && c <= '9') else {
    return None
  }
  Some("\{owner}/\{repo}".to_lower())
}

///|
pub fn authorized_url(url : String, repositories : Array[String]) -> Bool {
  repository(url) is Some(name) &&
  repositories.any(repo => repo.to_lower() == name)
}

///|
/// Non-PR references have no observation, while unauthorized PRs remain visible.
pub async fn pr_reference(
  run : Query,
  url : String,
  repositories : Array[String],
  now : Double,
) -> Json? {
  guard repository(url) is Some(_) else { return None }
  let result : Map[String, Json] = {
    "pr": @json.to_json(url),
    "observedAt": @json.to_json(now),
  }

  if !authorized_url(url, repositories) {
    result["unavailable"] = "outside_repositories"
  } else {
    let response = run(["gh-loupe", "pr", "overview", url], None) catch {
      _ => Json::null()
    }

    if response
      is {
        "data": {
          "pullRequest": {
            "url": String(actual),
            "state": String(state),
            "headRefOid": String(head),
            ..
          },
          ..
        },
        ..
      } &&
      actual == url {
      result["state"] = @json.to_json(state)
      result["head"] = @json.to_json(head)
    } else {
      result["unavailable"] = "unreadable"
    }
  }

  Some(Json::object(result))
}

///|
fn truthy(value : Json) -> Bool {
  match value {
    Null | False => false
    True => true
    Number(n, ..) => n != 0
    String(s) => !s.is_empty()
    Array(items) => !items.is_empty()
    Object(fields) => !fields.is_empty()
  }
}

///|
fn count(value : Json) -> Int32? {
  guard value is Number(n, repr~) &&
    n >= 0 &&
    n <= 2147483647 &&
    n.to_int().to_double() == n else {
    return None
  }

  if repr is Some(s) && (s.contains(".") || s.contains("e") || s.contains("E")) {
    return None
  }

  Some(n.to_int())
}

///|
/// Parse responses with preserve_number_repr=true to distinguish 1.0 from integer counts.
pub async fn pr_observation(
  run : Query,
  watch : Json,
  repositories : Array[String],
  now : Double,
  include_reviews~ : Bool = true,
) -> Json raise @failure.TaskFailed {
  guard watch is { "pr": String(url), .. } && authorized_url(url, repositories) else {
    @failure.fail("PR is outside the authorized repositories")
  }
  let issues : Array[String] = []
  let status = @jsonio.field(watch, "status")
  let pending = @jsonio.field(watch, "pending")
  let follow_up = @jsonio.field(watch, "followUp")
  let fresh = @jsonio.field(watch, "checkedAt") is String(timestamp) &&
    @timestamp.parse(timestamp) is Some(at) &&
    now >= at &&
    now - at <= 600

  if !(status is String("watching" | "ended")) ||
    count(pending) is None ||
    count(follow_up) is None ||
    !(@jsonio.field(watch, "handingOver") is False) ||
    (
      status is String("watching") &&
      (truthy(@jsonio.field(watch, "reason")) || !fresh)
    ) {
    issues.push("pr_watch_unavailable:\{url}")
  }

  if truthy(pending) || truthy(follow_up) {
    issues.push("pr_notice_pending:\{url}")
  }

  let (progress, facts) = observe(
    run,
    url,
    status is String("ended"),
    issues,
    include_reviews~,
  ) catch {
    _ => {
      issues.push("pr_unavailable:\{url}")
      (Json::null(), Json::null())
    }
  }
  let suppress_stall = true
  {
    "progress": progress,
    "complete": @json.to_json(suppress_stall),
    "issues": @json.to_json(issues),
    "pr": facts,
  }
}
