///|
fn canonical_key(value : Json) -> String? raise @failure.TaskFailed {
  match value {
    String(raw) => {
      guard raw == @text.js_trim(raw) &&
        !raw.to_lower().has_prefix("gh:manual:") else {
        return None
      }

      issue_key(raw, [])
    }
    _ => None
  }
}

///|
fn nonempty(value : Json, key : String) -> String? {
  match @jsonio.field(value, key) {
    String(s) if !@text.is_blank(s) && s[:] == s.trim() => Some(s)
    _ => None
  }
}

///|
fn instant(value : Json, key : String) -> Double? {
  match nonempty(value, key) {
    Some(s) => rfc3339(s)
    None => None
  }
}

///|
fn rfc3339(value : String) -> Double? {
  guard value.length() >= 20 && value[10] == 'T' && !value.contains(",") else {
    return None
  }
  let length = value.length()

  if value[19] == '.' {
    let mut end = 20
    while end < length && value[end] >= '0' && value[end] <= '9' {
      end += 1
    }

    // The shared parser truncates finer precision, which could admit a reservation early.
    if end - 20 > 6 {
      return None
    }
  }

  guard value[length - 1] == 'Z' ||
    (
      length >= 25 &&
      (value[length - 6] == '+' || value[length - 6] == '-') &&
      value[length - 3] == ':'
    ) else {
    return None
  }
  @timestamp.parse(value)
}

///|
fn add_alias(
  index : Map[String, String],
  ambiguous : Set[String],
  name : String,
  key : String,
) -> Unit {
  match index.get(name) {
    Some(previous) if previous != key => {
      ambiguous.add(name)
      ambiguous.add(previous)
      ambiguous.add(key)
    }
    _ => index[name] = key
  }
}

///|
fn resolve_key(
  value : Json,
  index : Map[String, String],
) -> String? raise @failure.TaskFailed {
  match canonical_key(value) {
    Some(key) => Some(index.get(key).unwrap_or(key))
    None => None
  }
}

///|
fn legacy_comparison(value : Json, now : String) -> Json {
  try {
    guard value
      is {
        "item": Object(_),
        "checksPassed": True
        | False,
        "autonomyClear": True
        | False,
        "handoff": True
        | False,
        ..
      } else {
      return { "status": "unknown", "reasons": ["legacy_evidence_missing"] }
    }
    let item = Item::new(@jsonio.field(value, "item"), now)
    let approval = item.approval()
    let reasons : Array[String] = []

    if !(approval is { "unused_plan": true, "approved": true, .. }) {
      reasons.push("legacy_approval")
    }

    if value is { "checksPassed": false, .. } {
      reasons.push("legacy_checks")
    }

    if value is { "autonomyClear": false, .. } {
      reasons.push("legacy_assignment")
    }

    let expected = if value is { "handoff": true, .. } {
      "review_ready"
    } else {
      "ready"
    }

    if item.get("status") != expected || item.get("worker_thread") != "" {
      reasons.push("legacy_item_state")
    }

    {
      "status": Json(if reasons.is_empty() { "eligible" } else { "excluded" }),
      "reasons": Json(reasons),
    }
  } catch {
    _ => { "status": "unknown", "reasons": ["legacy_evidence_invalid"] }
  }
}

///|
pub fn compare_reservations(data : Json) -> Json raise @failure.TaskFailed {
  let now_text = required(data, "now")
  guard rfc3339(now_text) is Some(now) else {
    @failure.fail("invalid comparison time")
  }
  let aliases : Map[String, String] = Map([])
  let ambiguous : Set[String] = Set([])

  for entry in array(@jsonio.field(data, "aliases")) {
    guard canonical_key(@jsonio.field(entry, "key")) is Some(key) else {
      @failure.fail("invalid alias key")
    }
    add_alias(aliases, ambiguous, key, key)

    for alias_value in array(@jsonio.field(entry, "aliases")) {
      guard canonical_key(alias_value) is Some(name) else {
        @failure.fail("invalid alias")
      }
      add_alias(aliases, ambiguous, name, key)
    }
  }

  let owners = assignments(@jsonio.field(data, "assignments"))
  guard array(@jsonio.field(owners, "unresolved")).is_empty() else {
    @failure.fail("unresolved active assignments")
  }
  let occupied : Map[String, String] = Map([])

  for key, _ in fields(@jsonio.field(owners, "owners")) {
    let resolved = resolve_key(Json(key), aliases).unwrap_or(key)
    occupied[resolved] = "active_assignment"
  }

  for item in array(@jsonio.field(data, "conflicts")) {
    let kind = required(item, "kind", allowed=["pr", "worker"])
    guard resolve_key(@jsonio.field(item, "key"), aliases) is Some(key) else {
      @failure.fail("invalid conflict key")
    }
    occupied[key] = kind
  }

  let remaining : Map[String, Int32] = Map([])
  let windows : Map[String, (Double, Double)] = Map([])

  for slot in array(@jsonio.field(data, "slots")) {
    let id = line(slot, "id")
    guard !remaining.contains(id) else { @failure.fail("duplicate slot") }
    guard (instant(slot, "startsAt"), instant(slot, "endsAt"))
      is (Some(start), Some(end)) &&
      start < end else {
      @failure.fail("invalid slot window")
    }

    for _, (other_start, other_end) in windows {
      guard start >= other_end || end <= other_start else {
        @failure.fail("overlapping slot windows")
      }
    }

    windows[id] = (start, end)
    let limit = count(slot, "limit")
    let used = count(slot, "used")
    guard used <= limit else { @failure.fail("invalid slot usage") }
    remaining[id] = limit - used
  }

  let seen_ids : Set[String] = Set([])
  let seen_keys : Set[String] = Set([])
  let results : Array[Json] = []

  for item in array(@jsonio.field(data, "reservations")) {
    let reasons : Array[String] = []
    let id = nonempty(item, "reservationId")
    let revision = nonempty(item, "revision")
    let selected_revision = nonempty(item, "selectedRevision")
    let raw_key = canonical_key(@jsonio.field(item, "key"))
    let key = resolve_key(@jsonio.field(item, "key"), aliases)

    if id is None ||
      revision is None ||
      selected_revision is None ||
      key is None {
      reasons.push("missing_identity")
    }

    if id is Some(id) {
      if seen_ids.contains(id) {
        reasons.push("duplicate_reservation")
      }

      seen_ids.add(id)
    }

    if revision is Some(r) && selected_revision is Some(s) && r != s {
      reasons.push("revision_changed")
    }

    if raw_key is Some(raw) &&
      (ambiguous.contains(raw) || (key is Some(k) && ambiguous.contains(k))) {
      reasons.push("ambiguous_alias")
    }

    if key is Some(k) {
      if seen_keys.contains(k) {
        reasons.push("duplicate_task")
      }

      if occupied.get(k) is Some(reason) {
        reasons.push(reason)
      }
    }

    if !(@jsonio.field(item, "selected") is True) {
      reasons.push("not_selected")
    }

    if !(@jsonio.field(item, "cancelled") is False) {
      reasons.push("cancelled_or_unknown")
    }

    let permission = @jsonio.field(item, "permission")
    let requested = @jsonio.field(item, "requested")

    let scope_present = match @jsonio.field(permission, "scope") {
      Object(scope) => !scope.is_empty()
      _ => false
    }

    if !(permission
      is { "autonomy": true, "scope": Object(_), "target": String(_), .. }) ||
      !scope_present ||
      !(requested is { "scope": Object(_), "target": String(_), .. }) ||
      @jsonio.field(permission, "scope") != @jsonio.field(requested, "scope") ||
      @jsonio.field(permission, "target") != @jsonio.field(requested, "target") ||
      !(nonempty(permission, "target")
      is Some("research" | "implementation" | "draft_pr" | "merge")) {
      reasons.push("permission_mismatch")
    }

    let hour = now_text[11:13]

    if @jsonio.field(requested, "target") == "merge" {
      reasons.push("merge_not_permitted")
    }

    if hour >= "22" || hour < "05" {
      reasons.push("night_write_restriction")
    }

    match
      (
        instant(item, "startsAt"),
        instant(item, "endsAt"),
        instant(item, "expiresAt"),
      ) {
      (Some(start), Some(end), Some(expiry)) if start < end => {
        if now < start || now >= end {
          reasons.push("outside_window")
        }

        if now >= expiry {
          reasons.push("expired")
        }
      }
      _ => reasons.push("invalid_time")
    }
    let slot = nonempty(item, "slot")
    match slot {
      Some(s) =>
        match remaining.get(s) {
          Some(n) if n > 0 => {
            let (start, end) = windows[s]
            if instant(item, "startsAt") != Some(start) ||
              instant(item, "endsAt") != Some(end) {
              reasons.push("slot_window_mismatch")
            }
          }
          Some(_) => reasons.push("slot_full")
          None => reasons.push("unknown_slot")
        }
      None => reasons.push("unknown_slot")
    }

    if reasons.is_empty() {
      if key is Some(k) {
        seen_keys.add(k)
      }

      if slot is Some(s) {
        remaining[s] = remaining[s] - 1
      }
    }

    results.push({
      "reservationId": @jsonio.field(item, "reservationId"),
      "key": match key {
        Some(k) => Json(k)
        None => Json::null()
      },
      "eligible": Json(reasons.is_empty()),
      "reasons": Json(reasons),
      "legacy": legacy_comparison(@jsonio.field(item, "legacy"), now_text),
    })
  }

  { "reservations": Json(results) }
}
