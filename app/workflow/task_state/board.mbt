///|
priv enum Subject {
  Session(String, @rules.Step)
  Pull(String, String)
  Scope(String)
  Other
}

///|
fn subject(key : String, names : Map[String, Task]) -> Subject {
  guard key.find(":") is Some(i) else { return Other }
  let kind = key[:i].to_owned()
  let rest = key[i + 1:].to_owned()

  match kind {
    "scope" => return Scope(rest)
    "pr" | "launch" | "review" => ()
    _ => return Other
  }

  // Task IDs may contain colons, so prefer the longest known prefix.
  let mut split = -1

  for i, unit in rest.code_units() {
    if unit == ':' && names.contains(rest[:i].to_owned()) {
      split = i
    }
  }

  if split < 0 {
    let separator = if kind == "pr" { ":https://github.com/" } else { ":" }
    guard rest.rev_find(separator) is Some(pos) else { return Other }
    split = pos
  }

  let task = rest[:split].to_owned()

  match kind {
    "pr" => Pull(task, rest[split + 1:].to_owned())
    "review" => Session(task, IndependentReview)
    _ => Session(task, Implementation)
  }
}

///|
fn array(value : Json) -> Array[Json] {
  match value {
    Array(xs) => xs
    _ => []
  }
}

///|
fn text(value : Json) -> String {
  match value {
    String(s) => s
    _ => ""
  }
}

///|
priv struct Task {
  turns : Array[Json]
  heads : Map[String, String]
  reviews : Array[Review]
}

///|
fn Task::new() -> Task {
  { turns: [], heads: {}, reviews: [], }
}

///|
fn task_for(indexed : Map[String, Task], name : String) -> Task {
  if indexed.get(name) is Some(task) {
    return task
  }

  let task = Task::new()
  indexed[name] = task
  task
}

///|
fn Task::overall(self : Task, accepted : Bool) -> String {
  if accepted {
    "finished"
  } else if self.turns.contains("inProgress") {
    "working"
  } else if self.turns.is_empty() || self.turns.contains(Json::null()) {
    "unknown"
  } else {
    "waiting"
  }
}

///|
/// None means collection failed. Carried findings retain their references with an unknown count.
pub fn board(
  tasks : Json,
  targets : Json?,
  findings : Array[(String, String)],
  carried : Array[(String, String)],
) -> Json raise @failure.TaskFailed {
  guard tasks is Object(specs) else { @failure.fail("expected task object") }

  let observations : Map[String, Json] = match targets {
    None => Map([])
    Some(Object(values)) => values
    _ => @failure.fail("expected target object")
  }

  let indexed : Map[String, Task] = Map([])

  for name, _ in specs {
    indexed[name] = Task::new()
  }

  let missing : Map[String, String] = Map([])

  for (key, reason) in findings {
    if key.has_prefix("scope:") {
      let name = key[6:].to_owned()
      missing[name] = reason
      indexed[name] = Task::new()
    }
  }

  let declared = indexed.copy()
  let subjects = observations.map((key, _) => subject(key, declared))
  let pulls : Array[(String, String, String)] = []

  for key, kind in subjects {
    let target = observations[key]

    match kind {
      Pull(name, url) => {
        let task = task_for(indexed, name)
        task.heads[url] = text(
          @jsonio.field(@jsonio.field(target, "pr"), "head"),
        )
        pulls.push((key, name, url))
      }
      Session(name, _) => {
        let task = task_for(indexed, name)
        task.turns.push(@jsonio.field(target, "turn"))
      }
      _ => ()
    }
  }

  let rows = Rows::new()
  let overall : Map[String, String] = Map([])

  for name, _ in declared {
    let accepted = !missing.contains(name) &&
      @jsonio.field(@jsonio.field(tasks, name), "acknowledged") is True
    overall[name] = indexed[name].overall(accepted)

    if accepted {
      rows.add(Some(name), Completion, Accepted, { "task": name })
    }
  }

  let reviews : Array[Review] = []

  for key, kind in subjects {
    let target = observations[key]

    match kind {
      Pull(name, url) => rows.checks(name, url, @jsonio.field(target, "pr"))
      Session(name, step) => {
        rows.session(name, step, key, target)

        if step == IndependentReview &&
          !(@jsonio.field(target, "version") is Null) {
          let task = indexed[name]
          let review = Review::new(name, key, target, task.heads)
          rows.conditions(review)
          reviews.push(review)
        }
      }
      _ => ()
    }
  }

  for (carry, source) in [(false, findings), (true, carried)] {
    for (key, reason) in source {
      let kind = match subjects.get(key) {
        Some(k) => k
        None => subject(key, declared)
      }

      rows.finding(
        kind,
        key,
        reason,
        carry,
        @jsonio.field(observations.get_or_default(key, Json::null()), "pr"),
      )
    }
  }

  let gaps : Array[Json] = []

  for name, reason in missing {
    gaps.push({ "scope": "targets", "task": name, "reason": reason })
  }

  reviews.sort_by((a, b) => a.key.lexical_compare(b.key))

  for review in reviews {
    indexed[review.task].reviews.push(review)
    review.version_gap(gaps)
  }

  pulls.sort_by((a, b) => a.0.lexical_compare(b.0))
  let evidence : Array[Json] = []

  for (key, name, url) in pulls {
    evidence.push(
      pr_evidence(name, url, observations[key], indexed[name].reviews, gaps),
    )
  }

  {
    "tasks": overall,
    "rows": rows.render(overall),
    "evidence": evidence,
    "gaps": gaps,
  }
}
