///|
pub(all) struct Survey {
  targets : Json?
  decision : Json
  findings : Array[(String, String)]
  // None holds every category for this target.
  uncertain_targets : Map[String, Array[String]?]
}

///|
pub fn owner(
  key : String,
  tasks : Array[String],
) -> (String?, String?, String?) {
  let unknown = (None, None, Some(key))
  guard key.find(":") is Some(pos) else { return unknown }
  let kind = key[:pos].to_owned()
  let rest = key[pos + 1:].to_owned()

  if kind == "scope" {
    return (Some(kind), Some(rest), None)
  }

  guard kind is ("launch" | "review" | "pr") else { return unknown }
  let mut best = -1

  for task in tasks {
    if task.length() > best && rest.has_prefix(task + ":") {
      best = task.length()
    }
  }

  let separator = if kind == "pr" { ":https://github.com/" } else { ":" }

  let split = if best >= 0 {
    best
  } else {
    rest.rev_find(separator).unwrap_or(-1)
  }

  if split < 0 {
    return unknown
  }

  (Some(kind), Some(rest[:split].to_owned()), Some(rest[split + 1:].to_owned()))
}

///|
pub fn unconfirmed(
  known : Array[(String, String)],
  uncertain_targets : Map[String, Array[String]?],
) -> Array[(String, String)] {
  known.filter(item => {
    let (key, issue) = item
    match uncertain_targets.get(key) {
      None => false
      Some(None) => true
      Some(Some(categories)) =>
        categories.contains(
          issue[:issue.find(":").unwrap_or(issue.length())].to_owned(),
        )
    }
  })
}

///|
pub fn carried(
  uncertain : Array[(String, String)],
  findings : Array[(String, String)],
) -> Array[(String, String)] {
  let current = Set::from_array(findings)
  uncertain.filter(item => !current.contains(item))
}

///|
fn same_progress(previous : String, progress : String, review~ : Bool) -> Bool {
  if previous == progress {
    return true
  }

  // Only structured samples have JSON formatting differences. Tokens remain opaque.
  let a = @json.parse(previous) catch { _ => return false }
  let b = @json.parse(progress) catch { _ => return false }
  guard a is Array(left) && b is Array(right) else { return false }

  if review &&
    left is [base, head, String(old)] &&
    right is [b, h, String(next)] {
    return base == b && head == h && same_progress(old, next, review=false)
  }

  match left {
    [
      String(_),
      String("inProgress" | "completed" | "failed" | "interrupted"),
      _,
    ] => !review && left == right
    [
      String(_),
      String("OPEN" | "CLOSED" | "MERGED"),
      String(_),
      Object(_),
      Object(_),
    ] => !review && left == right
    _ => false
  }
}

///|
fn previous_timers(
  previous : Json,
  parent : String,
  generation : String,
  now : Double,
) -> Map[String, Json] raise @failure.TaskFailed {
  if previous is Null {
    return Map([])
  }

  guard previous
    is {
      "parent": String(p),
      "generation": String(g),
      "observed_at": Number(at, ..),
      "targets": Object(timers),
      ..
    } else {
    @failure.fail("invalid previous decision")
  }

  if p != parent || g != generation {
    @failure.fail("observation belongs to a different parent or generation")
  }

  if now < at {
    @failure.fail("observation time moved backwards")
  }

  timers
}

///|
fn issues_of(target : Json) -> Array[String] raise @failure.TaskFailed {
  if target is Null {
    return []
  }

  guard target is { "issues": Array(values), .. } else {
    @failure.fail("invalid observation issues")
  }
  let issues : Set[String] = Set([])

  for value in values {
    guard value is String(issue) else {
      @failure.fail("invalid observation issue")
    }
    issues.add(issue)
  }

  let sorted = issues.to_array()
  sorted.sort_by(compare_text)
  sorted
}

///|
pub fn survey(
  manifest : Json,
  state : Json,
  targets : Json?,
  now : Double,
  known : Array[(String, String)],
) -> Survey raise @failure.TaskFailed {
  let previous = @jsonio.field(state, "decision")
  let uncertain_targets : Map[String, Array[String]?] = Map([])
  guard targets is Some(collected) else {
    for item in known {
      if !item.0.has_prefix("receipt:") && item.0 != "history" {
        uncertain_targets[item.0] = None
      }
    }

    return {
      targets: None,
      decision: previous,
      findings: [("observer", "collection_unavailable")],
      uncertain_targets,
    }
  }
  guard manifest
    is {
      "parent": String(parent),
      "generation": String(generation),
      "tasks": Object(tasks),
      ..
    } &&
    collected is Object(samples) else {
    @failure.fail("invalid survey input")
  }
  let old = previous_timers(previous, parent, generation, now)
  let timers : Map[String, Json] = Map([])
  let visible : Map[String, Json] = Map([])
  let findings = []
  let missing : Map[String, String] = Map([])
  let keys = samples.keys().collect()
  keys.sort_by(compare_text)

  for key in keys {
    let sample = samples[key]

    if key.has_prefix("scope:") {
      guard sample is { "issues": Array([String(reason), ..]), .. } else {
        @failure.fail("missing scope reason")
      }
      missing[key[6:].to_owned()] = reason
      continue
    }

    visible[key] = sample
    evaluate(
      key,
      sample,
      old.get(key),
      now,
      timers,
      findings,
      uncertain_targets,
    )
  }

  if !missing.is_empty() {
    let names = tasks.keys().collect()

    for task, reason in missing {
      names.push(task)
      findings.push(("scope:" + task, reason))
    }

    for item in known {
      let key = item.0
      if !key.has_prefix("scope:") &&
        owner(key, names).1 is Some(task) &&
        missing.contains(task) {
        uncertain_targets[key] = None
      }
    }

    for key, timer in old {
      if owner(key, names).1 is Some(task) && missing.contains(task) {
        timers[key] = timer
      }
    }
  }

  let decision : Json = {
    "parent": Json::string(parent),
    "generation": Json::string(generation),
    "observed_at": Json::number(now),
    "targets": Json::object(timers),
  }
  {
    targets: Some(Json::object(visible)),
    decision,
    findings,
    uncertain_targets,
  }
}

///|
fn evaluate(
  key : String,
  sample : Json,
  old : Json?,
  now : Double,
  timers : Map[String, Json],
  findings : Array[(String, String)],
  uncertain_targets : Map[String, Array[String]?],
) -> Unit raise @failure.TaskFailed {
  let issues = issues_of(sample)
  for issue in issues {
    findings.push((key, issue))
  }

  let categories : Array[String] = []
  uncertain_targets[key] = Some(categories)

  if issues.any(issue => issue.has_prefix("pr_watch_unavailable:")) {
    categories.push("pr_notice_pending")
  }

  match @jsonio.field(sample, "progress") {
    Null => {
      if !issues.any(issue => issue.has_prefix("pr_unavailable:")) {
        findings.push((key, "unavailable"))
      }

      if key.has_prefix("pr:") {
        categories.append([
          "ci_failed", "ci_unknown", "review_unresolved", "pr_conflict", "pr_closed",
          "pr_merged",
        ])
      } else {
        categories.append(["stalled", "failed", "interrupted"])
      }
    }
    String(progress) => {
      let since = match old {
        Some({ "progress": String(before), "since": Number(start, ..), .. }) =>
          if same_progress(before, progress, review=key.has_prefix("review:")) {
            start
          } else {
            now
          }
        None => now
        _ => @failure.fail("invalid previous timer")
      }

      timers[key] = {
        "progress": Json::string(progress),
        "since": Json::number(since),
      }
      let complete = @jsonio.field(sample, "complete")
      guard complete is (True | False) else {
        @failure.fail("invalid completion flag")
      }

      if complete is False && now - since >= 3600.0 {
        findings.push((key, "stalled"))
      }
    }
    _ => @failure.fail("invalid progress")
  }
}

///|
fn compare_text(a : String, b : String) -> Int32 {
  // Python orders findings by Unicode code point, which determines delivery order.
  let right = b.iter()

  for ch in a {
    guard right.next() is Some(other) else { return 1 }

    if ch != other {
      return ch.compare(other)
    }
  }

  if right.next() is None {
    0
  } else {
    -1
  }
}
