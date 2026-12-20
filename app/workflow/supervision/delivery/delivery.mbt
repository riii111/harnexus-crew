///|
type Finding = (String, String)

///|
#derive(ToJson, FromJson)
priv struct Pending {
  outcome : String
  event : Json
  findings : Array[Finding]
}

///|
#derive(ToJson, FromJson)
priv struct Delivery {
  parent : String
  generation : String
  sequence : Int32
  reported : Array[Finding]
  pending : Array[Pending]
}

///|
fn compare_text(a : String, b : String) -> Int32 {
  // Python compares Unicode code points, while String::compare checks length first.
  let right = b.iter()

  for c in a {
    guard right.next() is Some(d) else { return 1 }

    if c != d {
      return c.compare(d)
    }
  }

  if right.next() is None {
    0
  } else {
    -1
  }
}

///|
fn unique(items : Array[Finding]) -> Array[Finding] {
  let result = @hashset.from_array(items).to_array()
  result.sort_by(fn(a, b) {
    if a.0 == b.0 {
      compare_text(a.1, b.1)
    } else {
      compare_text(a.0, b.0)
    }
  })
  result
}

///|
/// Persist the returned state before sending the optional event.
pub fn prepare(
  previous : Json,
  parent~ : String,
  generation~ : String,
  findings~ : Array[(String, String)],
  uncertain_findings~ : Array[(String, String)],
  tasks~ : Array[String],
) -> (Json, Json?) raise {
  let state : Delivery = match previous {
    Null => { parent, generation, sequence: 0, reported: [], pending: [], }
    _ => @json.from_json(previous)
  }

  guard state.parent == parent && state.generation == generation else {
    fail("delivery belongs to a different parent or generation")
  }
  let active = @hashset.from_array(findings)
  let uncertain = @hashset.from_array(uncertain_findings)
  let keep = fn(item) { active.contains(item) || uncertain.contains(item) }
  let reported = unique(state.reported.filter(keep))
  let pending = []
  let held = []
  let unread = fn(item) { uncertain.contains(item) && !active.contains(item) }

  for p in state.pending {
    if p.outcome != "not_sent" ||
      p.findings.all(fn(item) { active.contains(item) }) ||
      p.findings.all(unread) {
      pending.push(p)
    } else {
      // The old ID names the whole batch, so a partial retry needs separate reservations.
      for item in p.findings {
        if unread(item) {
          held.push(item)
        }
      }
    }
  }

  let mut next = { ..state, reported, pending, }

  if !held.is_empty() {
    next = reserve(next, unique(held), tasks, "not_sent").0
  }

  let reserved = @hashset.from_array(reported)

  for p in pending {
    for item in p.findings {
      reserved.add(item)
    }
  }

  let fresh = unique(findings.filter(fn(item) { !reserved.contains(item) }))
  if fresh.is_empty() {
    for i, p in pending {
      if p.outcome == "not_sent" &&
        p.findings.all(fn(item) { active.contains(item) }) {
        guard p.event
          is {
            "threadId": String(dest),
            "generation": String(gen),
            "eventId": String(id),
            "prompt": String(_),
            ..
          } &&
          dest == parent &&
          gen == generation &&
          id != "" else {
          fail("invalid reserved event")
        }
        pending[i] = { ..p, outcome: "sending", }
        return (@json.ToJson::to_json(next), Some(p.event))
      }
    }

    return (@json.ToJson::to_json(next), None)
  }

  let (sending, event) = reserve(next, fresh, tasks, "sending")
  (@json.ToJson::to_json(sending), Some(event))
}

///|
fn reserve(
  state : Delivery,
  fresh : Array[Finding],
  tasks : Array[String],
  outcome : String,
) -> (Delivery, Json) raise {
  let { parent, generation, .. } = state
  let sequence = state.sequence + 1
  guard sequence > 0 else { fail("invalid delivery sequence") }
  let identity = "[\{quoted(parent)},\{quoted(generation)},\{sequence}]"
  let lines = fresh.map(fn(item) { "- " + finding_text(item.0, item.1, tasks) })
  let event : Json = {
    "threadId": parent,
    "generation": generation,
    "eventId": "crew-wake-" + @store.sha256_hex(identity),
    "prompt": lines.join("\n") +
    "\n\n元の世代と対象を再確認してください。",
  }
  state.pending.push({ outcome, event, findings: fresh, })
  ({ ..state, sequence, }, event)
}

///|
fn quoted(text : String) -> String {
  // Python's ensure_ascii escapes each UTF-16 surrogate separately.
  let out = StringBuilder()
  out.write_string("\"")

  for i in 0..<text.length() {
    let unit = text[i]
    match unit.to_int() {
      8 => out.write_string("\\b")
      9 => out.write_string("\\t")
      10 => out.write_string("\\n")
      12 => out.write_string("\\f")
      13 => out.write_string("\\r")
      34 => out.write_string("\\\"")
      92 => out.write_string("\\\\")
      32..<=126 => out.write_char(unit.to_int().unsafe_to_char())
      _ => {
        let hex = unit.to_string(radix=16)
        out.write_string("\\u" + "0".repeat(4 - hex.length()) + hex)
      }
    }
  }

  out.write_string("\"")
  out.to_string()
}

///|
fn event_id(p : Pending) -> String raise {
  guard p.event is { "eventId": String(id), .. } else { fail("invalid event") }
  id
}

///|
pub fn settle(previous : Json, id : String, outcome : String) -> Json raise {
  let state : Delivery = @json.from_json(previous)
  for i, p in state.pending {
    if event_id(p) != id {
      continue
    }

    if outcome == "done" {
      ignore(state.pending.remove(i))
      return @json.ToJson::to_json({
        ..state,
        reported: unique(state.reported + p.findings),
      })
    }

    state.pending[i] = {
      ..p,
      outcome: if outcome == "not_sent" {
        outcome
      } else {
        "unknown"
      },
    }
    return @json.ToJson::to_json(state)
  }

  fail("no event is pending")
}

///|
pub fn reconcile(
  previous : Json,
  receipts : Json,
  observer : String,
  resolved : Json,
) -> Json raise {
  if previous is Null {
    return previous
  }

  let state : Delivery = @json.from_json(previous)
  let explicit : Array[Identity] = @json.from_json(resolved)
  let outcomes = read_receipts(receipts, state.generation)
  let pending = []
  let reported = state.reported

  for p in state.pending {
    let id = event_id(p)
    let key = ("observer:" + observer, "event", id)
    if explicit.contains(key) || outcomes.contains((key, "done")) {
      reported.append(p.findings)
    } else if outcomes.contains((key, "not_sent")) {
      pending.push({ ..p, outcome: "not_sent", })
    } else {
      pending.push(p)
    }
  }

  @json.ToJson::to_json({ ..state, reported: unique(reported), pending, })
}
