///|
priv struct Row {
  step : @rules.Step
  parts : Map[(String, String?, Bool), Map[String, (Json, Int32?)]]
}

///|
priv struct Rows {
  groups : Map[(String?, Int32, String), Row]
}

///|
fn Rows::new() -> Rows {
  { groups: {}, }
}

///|
fn Rows::add(
  self : Rows,
  task : String?,
  step : @rules.Step,
  status : @rules.Status,
  reference : Json,
  owner? : String,
  reason? : String,
  carry~ : Bool = false,
  count~ : Int32? = Some(1),
) -> Unit raise @failure.TaskFailed {
  guard step.actor(status, owner?) is Some(actor) else {
    @failure.fail("invalid task step \{step.wire()} \{status.wire()}")
  }
  let key = (task, step.order(), actor.wire())
  let group = self.groups.get_or_default(key, { step, parts: {}, })
  let part = (status.wire(), reason, carry)
  let entries = group.parts.get_or_default(part, {})
  entries[reference.stringify()] = (reference, if carry { None } else { count })
  group.parts[part] = entries
  self.groups[key] = group
}

///|
fn total(a : Int32?, b : Int32?) -> Int32? {
  match (a, b) {
    (Some(x), Some(y)) => Some(x + y)
    _ => None
  }
}

///|
fn Rows::render(self : Rows, overall : Map[String, String]) -> Array[Json] {
  let keys = self.groups.keys().to_array()

  keys.sort_by((a, b) => {
    let by_task = match (a.0, b.0) {
      (Some(x), Some(y)) => x.lexical_compare(y)
      (None, Some(_)) => 1
      (Some(_), None) => -1
      _ => 0
    }

    if by_task != 0 {
      by_task
    } else if a.1 != b.1 {
      a.1.compare(b.1)
    } else {
      a.2.lexical_compare(b.2)
    }
  })

  let result : Array[Json] = []

  for key in keys {
    let (task, _, actor) = key
    let mut status = ""
    let mut count = Some(0)
    let breakdown : Array[Json] = []

    for part, entries in self.groups[key].parts {
      let (state, reason, carry) = part
      status = if status == "" || status == state { state } else { "mixed" }
      let mut subtotal = Some(0)
      let refs : Array[Json] = []

      for _, entry in entries {
        refs.push(entry.0)
        subtotal = total(subtotal, entry.1)
      }

      count = total(count, subtotal)
      breakdown.push({
        "status": state,
        "reason": reason.map(Json::string).unwrap_or(Json::null()),
        "carried": carry,
        "count": count_json(subtotal),
        "refs": refs,
      })
    }

    let current = match task {
      Some(name) => overall.get_or_default(name, "unknown")
      None => "unknown"
    }

    result.push({
      "task": task.map(Json::string).unwrap_or(Json::null()),
      "overall": current,
      "step": self.groups[key].step.wire(),
      "actor": actor,
      "count": count_json(count),
      "status": status,
      "breakdown": breakdown,
    })
  }

  result
}

///|
fn count_json(n : Int32?) -> Json {
  n.map(i => Json::number(i.to_double())).unwrap_or(Json::null())
}
