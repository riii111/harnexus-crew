///|
fn selection_set(
  selection : Map[String, Json],
  key : String,
  known : Set[String],
) -> Set[String] raise @failure.TaskFailed {
  let selected : Set[String] = Set([])

  for entry in array(selection.get(key).unwrap_or([])) {
    let name = string(entry)
    guard known.contains(name) && !selected.contains(name) else {
      @failure.fail("unknown or duplicate selection")
    }
    selected.add(name)
  }

  selected
}

///|
pub fn select(data : Json) -> Json raise @failure.TaskFailed {
  let limit = count(data, "limit")
  let keys : Set[String] = Set([])
  let purposes : Set[String] = Set([])
  let candidates = []
  let mut previous = 0

  for candidate in array(@jsonio.field(data, "candidates")) {
    let key = required(candidate, "key")
    let purpose = required(candidate, "purpose")
    let rank = count(candidate, "rank")
    guard key != "" && !keys.contains(key) && purpose != "" && rank >= previous else {
      @failure.fail("invalid candidate or priority order")
    }
    keys.add(key)
    purposes.add(purpose)
    previous = rank
    candidates.push((key, purpose, rank))
  }

  let selected = []

  match @jsonio.field(data, "selection") {
    Null => {
      // A different purpose closes its rank, but peers at that rank are still eligible.
      let mut stop_after = None

      for (key, purpose, rank) in candidates {
        if selected.length() == limit ||
          (stop_after is Some(last) && rank > last) {
          break
        }

        if purpose == candidates[0].1 {
          selected.push(key)
        } else {
          stop_after = Some(rank)
        }
      }
    }
    selection => {
      let obj = fields(selection)
      let groups = selection_set(obj, "purposes", purposes)
      let items = selection_set(obj, "keys", keys)

      for (key, purpose, _) in candidates {
        if groups.contains(purpose) || items.contains(key) {
          selected.push(key)
        }
      }

      guard !selected.is_empty() &&
        selected.length() == count(selection, "count") &&
        selected.length() <= limit else {
        @failure.fail("empty selection, count mismatch or limit exceeded")
      }
    }
  }

  { "selected": Json(selected) }
}
