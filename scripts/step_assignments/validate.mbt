///|
struct Row {
  step : String
  status : String
  actor : String
}

///|
fn parse(source : String) -> Array[Row] raise {
  let rows : Array[Row] = []

  for line in source.split("\n") {
    if line.is_empty() {
      continue
    }

    // Keep assignments as flat data. Observation predicates belong in MoonBit.
    guard line.has_prefix("(") &&
      line.has_suffix(")") &&
      line[1:line.length() - 1]
      .split(" ")
      .filter(word => !word.is_empty())
      .collect()
      is [s, t, a] else {
      fail("expected three symbols: \{line}")
    }
    let (step, status, actor) = (s.to_owned(), t.to_owned(), a.to_owned())
    guard step_names.contains(step) &&
      status
      .split("_")
      .all(word => {
        !word.is_empty() && word.iter().all(c => c >= 'a' && c <= 'z')
      }) &&
      status != "mixed" else {
      fail("invalid step or status: \{line}")
    }
    guard !rows.any(r => r.step == step && r.status == status) else {
      fail("duplicate pair: \{line}")
    }

    let valid = match status {
      "open" =>
        (step == "merge_condition" || step == "follow_up") && actor == "$owner"
      "accepted" | "passed" | "processed" => actor == "none"
      "unresolved" => actor == "unknown"
      "requested" => actor == "reviewer"
      "pending" if step == "ci" => actor == "ci"
      _ => actor == "worker" || actor == "orchestrator"
    }

    guard valid else { fail("invalid actor: \{line}") }
    rows.push({ step, status, actor, })
  }

  guard !rows.is_empty() else { fail("empty assignment table") }
  rows
}
