///|
fn ledger_identifier(value : String) -> Bool {
  let chars = value.code_units()
  chars.length() > 0 &&
  chars.length() <= 128 &&
  chars
  .iter()
  .all(c => {
    (c >= 'a' && c <= 'z') ||
    (c >= 'A' && c <= 'Z') ||
    (c >= '0' && c <= '9') ||
    c == '-' ||
    c == '_' ||
    c == '.'
  })
}

///|
fn ledger_sha(value : String, length : Int32) -> Bool {
  value.length() == length &&
  value
  .code_units()
  .iter()
  .all(c => (c >= 'a' && c <= 'f') || (c >= '0' && c <= '9'))
}

///|
fn ledger_same_event(previous : Json, expected : Json) -> Bool {
  guard previous is Object(fields) && fields.get("at") is Some(String(_)) else {
    return false
  }
  let copy = fields.copy()
  copy.remove("at")
  Json::object(copy) == expected
}

///|
fn ledger_timestamp(event : Json) -> Json {
  guard event is Object(fields) else { abort("invalid event") }
  let copy = fields.copy()
  copy["at"] = Json::string(@store.now_iso())
  Json::object(copy)
}

///|
fn ledger_directory(env : @environment.Env, monitor : Monitor) -> String {
  let key : Json = [
    Json::string(monitor.parent),
    Json::string(monitor.generation),
  ]
  @store.state_directory(env.state_root(), "delivery", key.stringify())
}

///|
fn ledger_read(
  path : String,
  monitor : Monitor,
) -> Array[Json] raise @failure.TaskFailed {
  match @store.read_json_or_null(path) {
    Null => []
    {
      "parent": String(parent),
      "generation": String(generation),
      "deliveries": Array(items),
      ..
    } if parent == monitor.parent && generation == monitor.generation =>
      items.copy()
    _ => @failure.fail("invalid delivery ledger identity or contents")
  }
}

///|
fn ledger_save(
  path : String,
  monitor : Monitor,
  items : Array[Json],
) -> Unit raise @failure.TaskFailed {
  let value : Json = {
    "parent": Json::string(monitor.parent),
    "generation": Json::string(monitor.generation),
    "deliveries": Json::array(items),
  }
  @store.save_json(path, value, exclusive=false)
}

///|
async fn ledger_monitor(
  manifest : Json,
  state_path : String,
  env : @environment.Env,
  run : Query,
) -> (Monitor, Json) raise @failure.TaskFailed {
  let monitor = Monitor::new(
    manifest,
    @store.read_regular_json(state_path),
    run,
    () => 0.0,
  )

  if env.get_nonempty("CODEX_THREAD_ID") != Some(monitor.parent) {
    @failure.fail("delivery operations require the parent thread")
  }

  (monitor, monitor.repositories())
}

///|
fn ledger_url(
  url : String,
  repositories : Array[String],
) -> String raise @failure.TaskFailed {
  let canonical = url.to_lower()
  if !@pull_request.authorized_url(canonical, repositories) {
    @failure.fail(
      "delivery PR is invalid or outside the authorized repositories",
    )
  }

  canonical
}

///|
fn ledger_planned_condition(
  spec : Json,
  condition : String,
  upstream : String,
  downstream : String,
) -> Bool {
  guard @jsonio.field(spec, "deliveryConditions") is Array(conditions) else {
    return false
  }

  let matches = conditions.filter(item => {
    @jsonio.field(item, "id") == Json::string(condition)
  })

  matches is [{ "upstream": String(before), "downstream": String(after), .. }] &&
  before.to_lower() == upstream &&
  after.to_lower() == downstream
}

///|
async fn delivery_record(
  manifest : Json,
  manifest_path : String,
  state_path : String,
  env : @environment.Env,
  run : Query,
  input : String,
  reserve~ : Bool,
) -> Json raise @failure.TaskFailed {
  let request = @store.read_regular_json(input)
  let (monitor, authorized) = ledger_monitor(manifest, state_path, env, run)
  guard authorized is Array(repos) && repos.all(repo => repo is String(_)) else {
    @failure.fail("authorized repositories unavailable")
  }
  let repositories = repos.map(@jsonio.as_text)
  let directory = ledger_directory(env, monitor)
  let path = directory + "/ledger.json"

  @store.with_lock(directory, "ledger", () => {
    let items = ledger_read(path, monitor)

    let answer = if reserve {
      ledger_reserve(items, request, monitor, repositories)
    } else {
      ledger_update(items, request, monitor, repositories)
    }

    if monitor.repositories() != authorized ||
      @store.read_regular_json(manifest_path) != manifest {
      @failure.fail("authorization or plan changed")
    }

    ignore(
      Monitor::new(manifest, @store.read_regular_json(state_path), run, () => {
        0.0
      }),
    )
    ledger_save(path, monitor, items)
    answer
  })
}

///|
async fn ledger_reserve(
  items : Array[Json],
  request : Json,
  monitor : Monitor,
  repositories : Array[String],
) -> Json raise @failure.TaskFailed {
  guard request
    is {
      "eventId": String(event),
      "taskId": String(task),
      "conditionId": String(condition),
      "upstream": String(upstream),
      "mergeState": "MERGED",
      "mergeCommit": String(commit),
      "mergeEvidence": String(merge_evidence),
      "downstream": String(downstream),
      "head": String(head),
      ..
    } &&
    ledger_identifier(event) &&
    ledger_identifier(task) &&
    ledger_identifier(condition) &&
    ledger_sha(commit, 40) &&
    ledger_sha(head, 40) &&
    !merge_evidence.is_empty() else {
    @failure.fail("invalid reservation")
  }
  let upstream = ledger_url(upstream, repositories)
  let downstream = ledger_url(downstream, repositories)
  let spec = @jsonio.field(monitor.tasks, task)
  guard spec
    is { "worker": String(worker), "prs": Array(prs), "prsKnown": True, .. } &&
    !worker.is_empty() &&
    prs.any(pr => pr is String(url) && url.to_lower() == downstream) else {
    @failure.fail("task owner or downstream PR is not confirmed in the plan")
  }

  if !ledger_planned_condition(spec, condition, upstream, downstream) {
    @failure.fail("delivery condition is missing or ambiguous in the plan")
  }

  let launch = confirmed_launch(monitor, task, worker)
  let key : Json = [
    Json::string(upstream),
    Json::string(commit),
    Json::string(downstream),
    Json::string(condition),
  ]
  let id = @store.sha256_hex(key.stringify())
  let entry : Json = {
    "eventId": Json::string(event),
    "action": "reserved",
    "head": Json::string(head),
    "mergeEvidence": Json::string(merge_evidence),
  }

  for item in items {
    guard item is { "id": String(existing), "events": Array(events), .. } else {
      @failure.fail("invalid delivery record")
    }

    for previous in events {
      if @jsonio.field(previous, "eventId") == Json::string(event) {
        if existing == id &&
          ledger_same_event(previous, entry) &&
          @jsonio.field(item, "taskId") == Json::string(task) &&
          @jsonio.field(item, "worker") == Json::string(worker) {
          return { "id": Json::string(id), "recorded": false }
        }

        @failure.fail("event ID already used")
      }
    }

    if existing == id {
      @failure.fail("condition already reserved")
    }
  }

  if confirmed_launch(monitor, task, worker) != launch {
    @failure.fail("worker launch changed")
  }

  items.push({
    "id": Json::string(id),
    "taskId": Json::string(task),
    "worker": Json::string(worker),
    "upstream": Json::string(upstream),
    "mergeState": "MERGED",
    "mergeCommit": Json::string(commit),
    "downstream": Json::string(downstream),
    "conditionId": Json::string(condition),
    "events": [ledger_timestamp(entry)],
  })
  { "id": Json::string(id), "recorded": true }
}

///|
async fn ledger_update(
  items : Array[Json],
  request : Json,
  monitor : Monitor,
  repositories : Array[String],
) -> Json raise @failure.TaskFailed {
  guard request
    is {
      "id": String(id),
      "eventId": String(event),
      "previousEventId": String(previous_event),
      "action": String(action),
      "head": String(head),
      "evidence": String(evidence),
      ..
    } &&
    ledger_sha(id, 64) &&
    ledger_identifier(event) &&
    ledger_identifier(previous_event) &&
    ledger_sha(head, 40) &&
    !evidence.is_empty() else {
    @failure.fail("invalid delivery event")
  }
  let observed = @jsonio.field(request, "observedHead")

  let recovery = match @jsonio.field(request, "recovery") {
    Null | False => false
    True if action == "started" => true
    _ => @failure.fail("invalid recovery flag")
  }

  if action == "started" && recovery {
    if !(observed is String(current) && ledger_sha(current, 40)) {
      @failure.fail("recovery requires the independently observed current head")
    }
  } else if ["reserved", "started", "applied", "accepted"].contains(action) &&
    observed != Json::string(head) {
    @failure.fail("action requires the independently observed current head")
  }

  let entry : Json = {
    "eventId": Json::string(event),
    "previousEventId": Json::string(previous_event),
    "action": Json::string(action),
    "head": Json::string(head),
    "observedHead": observed,
    "sourceHead": @jsonio.field(request, "sourceHead"),
    "recovery": Json::boolean(recovery),
    "evidence": Json::string(evidence),
  }
  let mut index = -1

  for i = 0; i < items.length(); i = i + 1 {
    guard items[i] is { "id": String(existing), "events": Array(events), .. } else {
      @failure.fail("invalid delivery record")
    }

    for previous in events {
      if @jsonio.field(previous, "eventId") == Json::string(event) {
        if existing == id && ledger_same_event(previous, entry) {
          return { "id": Json::string(id), "recorded": false }
        }

        @failure.fail("event ID already used")
      }
    }

    if existing == id {
      index = i
    }
  }

  guard index >= 0 &&
    items[index] is Object(fields) &&
    fields.get("events") is Some(Array(events)) &&
    fields.get("taskId") is Some(String(task)) &&
    fields.get("worker") is Some(String(worker)) &&
    fields.get("upstream") is Some(String(upstream)) &&
    fields.get("downstream") is Some(String(downstream)) &&
    fields.get("conditionId") is Some(String(condition)) &&
    events.last() is Some(previous) &&
    @jsonio.field(previous, "eventId") == Json::string(previous_event) &&
    @jsonio.field(previous, "action") is String(old) &&
    @jsonio.field(previous, "head") is String(old_head) else {
    @failure.fail("delivery not found or invalid")
  }
  ignore(ledger_url(upstream, repositories))
  ignore(ledger_url(downstream, repositories))
  let spec = @jsonio.field(monitor.tasks, task)
  guard spec
    is { "worker": String(owner), "prs": Array(prs), "prsKnown": True, .. } &&
    owner == worker &&
    prs.any(pr => pr is String(url) && url.to_lower() == downstream) else {
    @failure.fail("task owner or downstream PR changed in the plan")
  }

  if action == "reserved" &&
    !ledger_planned_condition(spec, condition, upstream, downstream) {
    @failure.fail("delivery condition is missing or ambiguous in the plan")
  }

  let launch = confirmed_launch(monitor, task, worker)

  let permitted = match action {
    "delivery_unknown" => old == "reserved" && head == old_head
    "not_sent" =>
      (old == "reserved" || old == "delivery_unknown") && head == old_head
    "reserved" => old == "not_sent"
    "started" =>
      (["reserved", "delivery_unknown"].contains(old) && head == old_head) ||
      old == "stopped" ||
      (["applied", "accepted"].contains(old) && head != old_head)
    "stopped" =>
      (old == "started" || old == "delivery_unknown") && head == old_head
    "applied" =>
      old == "started" &&
      @jsonio.field(request, "sourceHead") == Json::string(old_head)
    "accepted" => old == "applied" && head == old_head
    _ => false
  }

  if !permitted {
    @failure.fail("invalid delivery transition")
  }

  if confirmed_launch(monitor, task, worker) != launch {
    @failure.fail("worker launch changed")
  }

  let next = fields.copy()
  let updated = events.copy()
  updated.push(ledger_timestamp(entry))
  next["events"] = Json::array(updated)
  items[index] = Json::object(next)
  { "id": Json::string(id), "recorded": true }
}

///|
async fn delivery_list(
  manifest : Json,
  state_path : String,
  env : @environment.Env,
  run : Query,
  input : String?,
) -> Json raise @failure.TaskFailed {
  let (monitor, authorized) = ledger_monitor(manifest, state_path, env, run)
  let items = ledger_read(
    ledger_directory(env, monitor) + "/ledger.json",
    monitor,
  )

  let heads = match input {
    None => Json::object({})
    Some(path) => @store.read_regular_json(path)
  }

  guard heads is Object(observed) else {
    @failure.fail("invalid current heads")
  }
  let result = []

  for item in items {
    guard item is Object(fields) &&
      fields.get("downstream") is Some(String(url)) &&
      fields.get("events") is Some(Array(events)) &&
      events.last() is Some(last) else {
      @failure.fail("invalid delivery record")
    }
    let current = observed.get(url).unwrap_or(Json::null())
    if !(current is Null || (current is String(head) && ledger_sha(head, 40))) {
      @failure.fail("invalid observed head")
    }

    let copy = fields.copy()
    copy["currentHead"] = current
    copy["matchesHead"] = if current is Null {
      Json::null()
    } else {
      Json::boolean(current == @jsonio.field(last, "head"))
    }
    result.push(Json::object(copy))
  }

  if monitor.repositories() != authorized {
    @failure.fail("authorized repositories changed")
  }

  {
    "parent": Json::string(monitor.parent),
    "generation": Json::string(monitor.generation),
    "deliveries": Json::array(result),
  }
}
