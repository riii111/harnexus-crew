///|
struct Row {
  step : String
  status : String
  actor : String
}

///|
fn required_pairs() -> Map[String, Array[String]] {
  let exceptions = ["stalled", "failed", "interrupted", "unobservable"]
  {
    "handoff": ["pending", "unconfirmed"],
    "implementation": ["working"] + exceptions,
    "independent_review": ["requested"] + exceptions,
    "review_return": ["unconfirmed", "processed"],
    "review_threads": ["unresolved"],
    "conflict": ["conflicting"],
    "ci": ["pending", "failed", "required_unknown", "passed"],
    "merge_condition": ["open", "accepted"],
    "completion": ["report_unconfirmed", "accepted"],
    "follow_up": ["open", "accepted"],
    "pr": ["unobservable"],
    "all": ["unobservable"],
  }
}

///|
fn parse(source : String) -> Array[Row] raise {
  let required = required_pairs()
  let rows : Array[Row] = []

  for line in source.split("\n") {
    if line.is_empty() {
      continue
    }

    // Only flat triples describe a single assignment, so no nested forms or evaluation are needed.
    guard line.has_prefix("(") && line.has_suffix(")") else {
      fail("invalid row: \{line}")
    }
    guard line[1:line.length() - 1].split(" ").collect() is [s, t, a] else {
      fail("expected three symbols: \{line}")
    }
    let (step, status, actor) = (s.to_owned(), t.to_owned(), a.to_owned())
    // Aggregated and overall states cannot identify an individual observation.
    guard required.get(step) is Some(statuses) && statuses.contains(status) else {
      fail("unexpected pair: \{line}")
    }
    guard !rows.any(r => r.step == step && r.status == status) else {
      fail("duplicate pair: \{line}")
    }

    // Only open conditions carry an owner. Terminal rows must have no next actor.
    let valid = match status {
      "open" => actor == "$owner"
      "accepted" | "passed" | "processed" => actor == "none"
      "unresolved" => actor == "unknown"
      "requested" => actor == "reviewer"
      "pending" if step == "ci" => actor == "ci"
      _ => actor == "worker" || actor == "orchestrator"
    }

    guard valid else { fail("invalid actor: \{line}") }
    rows.push({ step, status, actor, })
  }

  for step, statuses in required {
    for status in statuses {
      guard rows.any(r => r.step == step && r.status == status) else {
        fail("missing \{step} \{status}")
      }
    }
  }

  rows
}
