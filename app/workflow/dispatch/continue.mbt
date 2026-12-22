///|
fn tokens(s : String) -> Array[String] {
  let out = []
  let mut start = 0

  for i in 0..<s.length() {
    if @text.is_space(s[i].to_int()) {
      if i > start {
        out.push(s[start:i].to_owned())
      }

      start = i + 1
    }
  }

  if start < s.length() {
    out.push(s[start:].to_owned())
  }

  out
}

///|
fn marker(row : Json) -> String? raise @failure.TaskFailed {
  for word in tokens(note(row)) {
    if word.strip_prefix("種類=") is Some(kind) && !kind.is_empty() {
      return Some(kind.to_owned())
    }
  }

  None
}

///|
fn Item::previous_kind(
  self : Item,
  path : String,
) -> String raise @failure.TaskFailed {
  let mut failed = false
  let mut batch = None

  for row in self.rows.rev_iter() {
    match required(row, "result") {
      "launched" => break
      "continue_sent" => {
        let date = required(row, "date")
        // Multiple reasons at one timestamp describe a single delivery.
        if batch is Some(last) && last != date {
          failed = false
        }

        batch = Some(date)

        if !failed && marker(row) is Some(kind) {
          return kind
        }
      }
      result => {
        let detail = note(row)
        failed = result == "failed" &&
          !detail.has_prefix("照合") &&
          !detail.has_prefix("起動")
        batch = None
      }
    }
  }

  let source = @store.read_text_if_exists(path) catch {
    e => @failure.fail(e.user_message())
  }
  guard source is Some(text) else { return "implementation" }
  let request = parse(text)
  guard required(request, "taskId") == task_id(self.get("key")) &&
    request is { "documentRefs": Array(refs), .. } &&
    !refs.is_empty() &&
    refs.all(r => r is String(s) && s != "") else {
    @failure.fail("cannot identify launch request")
  }

  if refs.any(r => {
      r is String(s) && s.has_suffix("/task-worker/references/research.md")
    }) {
    "research"
  } else {
    "implementation"
  }
}

///|
fn sent_reason(row : Json) -> (String, String) raise @failure.TaskFailed {
  let text = note(row)
  guard text.split_once(" ref=") is Some((reason, rest)) &&
    (reason == "resume" || reason == "stopped") else {
    @failure.fail("cannot interpret continue history")
  }
  let mut end = 0
  while end < rest.length() && !@text.is_space(rest[end].to_int()) {
    end += 1
  }

  (reason.to_owned(), rest[:end].to_owned())
}

///|
fn Item::decision(
  self : Item,
  entry : Json,
  previous : String,
) -> String raise @failure.TaskFailed {
  let reason = required(entry, "reason", allowed=["resume", "stopped"])
  let reference = required(entry, "ref")
  guard !reference.iter().any(c => c.is_whitespace()) else {
    @failure.fail("invalid ref")
  }

  if required(entry, "turn", allowed=["active", "finished"]) == "active" {
    return "wait"
  }

  let limit = count(entry, "max_continues")
  let kind = self.get("kind", fallback="implementation")
  guard (kind == "implementation" || kind == "research") &&
    (previous == "implementation" || previous == "research") else {
    @failure.fail("invalid kind")
  }
  let mut launch = -1
  let mut boundary = -1
  let mut recorded = ""

  for i, row in self.rows {
    match required(row, "result") {
      "launched" => launch = i
      "continue_sent" =>
        if marker(row) is Some(value) {
          boundary = i
          recorded = value
        }
      _ => ()
    }
  }

  let mut last = None
  let mut sent = 0

  // Even an unconfirmed change of kind must block another send of the same request.
  if previous == kind || (boundary > launch && recorded == kind) {
    for i, row in self.rows {
      if i < boundary || !(row is { "result": "continue_sent", .. }) {
        continue
      }

      let (why, id) = sent_reason(row)
      if why == reason {
        if i > launch {
          sent += 1
        }

        if id == reference {
          last = Some(row)
        }
      }
    }
  }

  if last is Some(row) {
    guard timestamp(required(entry, "turn_ended_at")) is Some(ended) &&
      timestamp(required(row, "date")) is Some(at) else {
      @failure.fail("invalid continuation timestamp")
    }
    return if ended > at { "no_progress" } else { "confirm_delivery" }
  }

  if sent >= limit {
    "limit"
  } else {
    "send"
  }
}

///|
fn Item::continuation(
  self : Item,
  op : String,
  facts : Json,
  path : String,
  response : Map[String, Json],
) -> Json raise @failure.TaskFailed {
  let prepare = op == "prepare_continue"
  let reasons = if prepare {
    guard facts
      is {
        "autonomy_clear": true,
        "eligible": true,
        "reasons": Array(entries),
        ..
      } &&
      !entries.is_empty() else {
      @failure.fail(
        "continuation eligibility, autonomy lookup or reasons unavailable",
      )
    }
    entries
  } else {
    [facts]
  }

  let previous = if reasons.any(r => r is { "turn": "finished", .. }) {
    let kind = self.previous_kind(path)
    response["last_kind"] = Json(kind)
    kind
  } else {
    ""
  }

  let decisions = reasons.map(r => self.decision(r, previous))

  if !prepare {
    let result = decisions[0]

    if op == "continue" &&
      ["no_progress", "confirm_delivery", "limit"].contains(result) {
      self.data["next_action"] = Json(line(facts, "detail"))
      self.transition("needs_decision", result)
    }

    return Json(result)
  }

  if decisions.all(d => d == "send") {
    let kind = self.get("kind", fallback="implementation")
    let seen : Set[String] = Set([])

    for i, entry in reasons {
      let pair = required(entry, "reason") + " ref=" + required(entry, "ref")
      guard !seen.contains(pair) else {
        @failure.fail("duplicate continuation reason")
      }
      seen.add(pair)

      let suffix = if i == 0 && previous != kind {
        " 種類=\{kind}"
      } else {
        ""
      }

      self.attempt("continue_sent", note=pair + suffix)
    }
  }

  Json(decisions)
}
