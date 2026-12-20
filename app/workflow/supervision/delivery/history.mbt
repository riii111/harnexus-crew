///|
type Identity = (String, String, String)

///|
#derive(ToJson, FromJson)
priv struct History {
  window : Array[Identity]
  unknown : Array[Identity]
  gap : Bool
  reconciled : String?
}

///|
fn compare_identity(a : Identity, b : Identity) -> Int32 {
  if a.0 != b.0 {
    @text.compare_code_points(a.0, b.0)
  } else if a.1 != b.1 {
    @text.compare_code_points(a.1, b.1)
  } else {
    @text.compare_code_points(a.2, b.2)
  }
}

///|
fn read_receipts(
  receipts : Json,
  generation : String,
) -> Array[(Identity, String)] raise {
  guard receipts is Array(items) else { fail("history is unavailable") }
  let result = []

  for item in items {
    guard item is { "generation": String(g), .. } && g == generation else {
      continue
    }
    guard item
      is {
        "caller": String(caller),
        "kind": String(kind),
        "eventId": String(id),
        "outcome": String(outcome),
        ..
      } &&
      caller != "" &&
      kind != "" &&
      id != "" else {
      fail("invalid receipt")
    }
    result.push(((caller, kind, id), outcome))
  }

  result
}

///|
pub fn observe(
  previous : Json,
  receipts : Json,
  generation~ : String,
  reconciled~ : String,
  resolved~ : Json,
) -> (Json, Array[(String, String)]) raise {
  guard receipts is Array(items) && reconciled != "" else {
    fail("history or reconciliation is unavailable")
  }

  let state : History = match previous {
    Null => { window: [], unknown: [], gap: false, reconciled: None, }
    _ => @json.from_json(previous)
  }

  let current = Map([])

  for pair in read_receipts(receipts, generation) {
    current[pair.0] = pair.1
  }

  let window = current.keys().to_array()
  window.sort_by(compare_identity)
  // The shared 200-entry window can be exhausted by other generations.
  let gap = state.reconciled == Some(reconciled) &&
    (
      state.gap ||
      (
        items.length() >= 200 &&
        !state.window.any(fn(key) { current.contains(key) })
      )
    )
  let unresolved = @hashset.from_array(state.unknown)

  for key, outcome in current {
    match outcome {
      "pending" | "unknown" => unresolved.add(key)
      "done" | "not_sent" => unresolved.remove(key)
      _ => ()
    }
  }

  let explicit : Array[Identity] = @json.from_json(resolved)
  for key in explicit {
    unresolved.remove(key)
  }

  let unknown = unresolved.to_array()
  unknown.sort_by(compare_identity)
  let next : History = { window, unknown, gap, reconciled: Some(reconciled), }
  let findings = unknown.map(fn(key) {
    ("receipt:" + key.0 + ":" + key.1 + ":" + key.2, "delivery_unknown")
  })

  if gap {
    findings.push(("history", "coverage_unknown"))
  }

  (@json.ToJson::to_json(next), findings)
}
