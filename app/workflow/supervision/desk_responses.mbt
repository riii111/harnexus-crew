///|
pub async fn desk_action(
  action : String,
  input : Json,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let call : Query = (argv, payload) => {
    desk_host_call(env, argv, payload, which~)
  }

  desk_action_in(
    action,
    input,
    env.get_nonempty("CODEX_THREAD_ID"),
    call,
    (p, g) => @status.autonomy_state_command(env, p, g, which~),
    () => @status.state_command(env),
    env.state_root(),
    env.get_nonempty("HARNEXUS_CREW_DESK_SEND") == Some("1"),
  )
}

///|
async fn desk_host_call(
  env : @environment.Env,
  argv : Array[String],
  payload : Json?,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  guard which("harnexus") is Some(binary) else {
    @failure.fail("Desk host unavailable")
  }
  let result = @process.run_process(
    binary,
    argv,
    match payload {
      Some(value) => value.stringify()
      None => ""
    },
    cwd=".",
    env=env.to_map(),
    timeout_ms=30000,
    kill_grace_ms=5000,
  ) catch {
    _ => @failure.fail("Desk host unavailable")
  }
  guard result.ended is Exit else { @failure.fail("Desk host unavailable") }
  let body = @jsonio.parse(result.stdout, preserve_number_repr=true) catch {
    _ => @failure.fail("Desk host response unavailable")
  }
  { "exit": @json.to_json(result.status), "body": body }
}

///|
async fn desk_success(
  call : Query,
  operation : String,
  payload : Json?,
) -> Json raise @failure.TaskFailed {
  let result = call(["autonomy", operation], payload)
  guard result is { "exit": Number(0, ..), "body": body, .. } else {
    @failure.fail("Desk host operation failed or outcome unknown")
  }
  body
}

///|
async fn desk_action_in(
  action : String,
  input : Json,
  caller : String?,
  call : Query,
  read_sessions : async (String, String) -> Json raise @failure.TaskFailed,
  read_states : () -> Json raise @failure.TaskFailed,
  root : String,
  enabled : Bool,
) -> Json raise @failure.TaskFailed {
  guard input
    is {
      "parentThreadId": String(parent),
      "generation": String(generation),
      ..
    } &&
    !parent.trim().is_empty() &&
    !generation.trim().is_empty() else {
    @failure.fail("invalid Desk identity")
  }

  if action == "desk-status" {
    guard report_fields(input, ["parentThreadId", "generation", "eventId"]) &&
      report_text(@jsonio.field(input, "eventId")) else {
      @failure.fail("invalid Desk status request")
    }
    return desk_receipt(call, input)
  }

  let capability = desk_success(call, "desk-capabilities", None)
  guard capability is { "deskProtocol": Number(1, ..), .. } else {
    @failure.fail("Desk response protocol unavailable")
  }
  guard @jsonio.field(input, "taskId") is String(task) &&
    !task.trim().is_empty() else {
    @failure.fail("invalid Desk task")
  }
  let key : Json = {
    "parentThreadId": Json::string(parent),
    "generation": Json::string(generation),
    "taskId": Json::string(task),
  }

  if action == "desk-get" {
    guard report_fields(input, ["parentThreadId", "generation", "taskId"]) else {
      @failure.fail("invalid Desk get request")
    }
    let registered = desk_success(call, "desk-get", Some(key))
    match @jsonio.field(registered, "status") {
      String("unregistered" | "expired" | "stopped" | "stale") =>
        return registered
      String("registered") => ()
      _ => @failure.fail("invalid Desk registration response")
    }

    let before = desk_report_context(
      parent, generation, task, call, read_sessions, read_states,
    )

    if !desk_registration_matches(key, registered, before) {
      @failure.fail("Desk registration and report differ")
    }

    let after = desk_report_context(
      parent, generation, task, call, read_sessions, read_states,
    )

    if before != after ||
      registered != desk_success(call, "desk-get", Some(key)) {
      @failure.fail("Desk registration or report changed during collection")
    }

    return registered
  }

  if action == "desk-register" {
    guard caller == Some(parent) &&
      report_fields(input, [
        "parentThreadId", "generation", "taskId", "workerThreadId", "revision", "reportRevision",
        "expiresAt", "questions",
      ]) &&
      report_text(@jsonio.field(input, "revision")) &&
      @jsonio.field(input, "expiresAt") is String(expiry) &&
      @timestamp.parse(expiry) is Some(_) else {
      @failure.fail("invalid parent Desk registration")
    }
    let before = desk_report_context(
      parent, generation, task, call, read_sessions, read_states,
    )
    guard desk_snapshot_matches_report(
      parent,
      input,
      @jsonio.field(before, "record"),
    ) else {
      @failure.fail("Desk registration and report differ")
    }

    if before !=
      desk_report_context(
        parent, generation, task, call, read_sessions, read_states,
      ) {
      @failure.fail("Desk report changed during registration")
    }

    guard input is Object(fields) else {
      @failure.fail("invalid Desk registration")
    }
    let host_input = fields.copy()
    host_input.remove("parentThreadId")
    let result = desk_success(
      call,
      "desk-register",
      Some(Json::object(host_input)),
    )
    guard result is { "registered": true, .. } else {
      @failure.fail("Desk registration outcome unknown")
    }
    return result
  }

  guard action == "desk-send" &&
    desk_id(Json::string(parent)) &&
    desk_id(Json::string(generation)) &&
    desk_id(Json::string(task)) &&
    report_fields(input, [
      "parentThreadId", "generation", "taskId", "workerThreadId", "revision", "reportRevision",
      "eventId", "response",
    ]) &&
    desk_id(@jsonio.field(input, "eventId")) &&
    desk_id(@jsonio.field(input, "revision")) &&
    desk_id(@jsonio.field(input, "workerThreadId")) &&
    desk_response_shape(@jsonio.field(input, "response")) else {
    @failure.fail("invalid Desk response")
  }
  guard enabled else { @failure.fail("Desk sending is disabled") }
  let directory = @store.state_directory(root, "desk-response", key.stringify())

  @store.with_lock(directory, "send", () => {
    desk_send_locked(
      input, key, parent, generation, task, call, read_sessions, read_states, directory,
    )
  })
}

///|
async fn desk_report_context(
  parent : String,
  generation : String,
  task : String,
  call : Query,
  read_sessions : async (String, String) -> Json raise @failure.TaskFailed,
  read_states : () -> Json raise @failure.TaskFailed,
) -> Json raise @failure.TaskFailed {
  let sessions = read_sessions(parent, generation)
  guard sessions
    is {
      "parentThreadId": String(p),
      "autonomyGeneration": String(g),
      "sessions": Array(items),
      ..
    } &&
    p == parent &&
    g == generation else {
    @failure.fail("Desk launch records unavailable")
  }
  let raw = read_states()
  let scope = report_session_snapshot(sessions, raw, task)
  let listed = desk_success(
    call,
    "report-list",
    Some({
      "parentThreadId": Json::string(parent),
      "generation": Json::string(generation),
    }),
  )
  guard listed is { "records": Array(records), .. } &&
    records.filter(r => @jsonio.field(r, "taskId") == Json::string(task))
    is [record] else {
    @failure.fail("Desk report unavailable or ambiguous")
  }

  let launches = items.filter(item => {
    @jsonio.field(item, "kind") == Json::string("launch") &&
    @jsonio.field(item, "taskId") == Json::string(task)
  })

  match @jsonio.field(record, "workerThreadId") {
    Null if launches.is_empty() => ()
    String(worker) => {
      guard launches is [launch] &&
        @jsonio.field(launch, "threadId") == Json::string(worker) &&
        @jsonio.field(launch, "pending") is Null &&
        @jsonio.field(launch, "autonomyBound") is True &&
        @jsonio.field(launch, "recordConflict") is False &&
        @jsonio.field(launch, "statePath") is String(path) else {
        @failure.fail("Desk assignment unavailable")
      }
      let saved = @jsonio.field(raw, path)
      guard @jsonio.field(saved, "parentThreadId") == Json::string(parent) &&
        @jsonio.field(saved, "autonomyGeneration") == Json::string(generation) &&
        @jsonio.field(@jsonio.field(saved, "request"), "taskId") ==
        Json::string(task) else {
        @failure.fail("Desk assignment changed")
      }
    }
    _ => @failure.fail("Desk assignment unavailable")
  }

  { "record": record, "sessions": scope }
}

///|
fn desk_registration_matches(
  key : Json,
  registration : Json,
  context : Json,
) -> Bool {
  @jsonio.field(registration, "status") == Json::string("registered") &&
  @jsonio.field(registration, "parentThreadId") ==
  @jsonio.field(key, "parentThreadId") &&
  @jsonio.field(registration, "generation") == @jsonio.field(key, "generation") &&
  @jsonio.field(registration, "taskId") == @jsonio.field(key, "taskId") &&
  report_text(@jsonio.field(registration, "revision")) &&
  @jsonio.field(registration, "expiresAt") is String(expiry) &&
  @timestamp.parse(expiry) is Some(_) &&
  @jsonio.field(registration, "questions") is Array(questions) &&
  questions.all(q => @jsonio.field(q, "consumed") is (True | False)) &&
  desk_snapshot_matches_report(
    @jsonio.as_text(@jsonio.field(key, "parentThreadId")),
    registration,
    @jsonio.field(context, "record"),
  )
}

///|
async fn desk_send_locked(
  input : Json,
  key : Json,
  parent : String,
  generation : String,
  task : String,
  call : Query,
  read_sessions : async (String, String) -> Json raise @failure.TaskFailed,
  read_states : () -> Json raise @failure.TaskFailed,
  directory : String,
) -> Json raise @failure.TaskFailed {
  let state_path = directory + "/operation.json"
  let prior = @store.read_json_or_null(state_path)
  if prior is Null && @store.path_exists(state_path) {
    @failure.fail("Desk operation state invalid")
  }

  let operations : Array[Json] = match prior {
    Null => []
    { "input": old, .. } if report_fields(prior, ["input"]) => [old]
    { "operations": Array(items), .. } if report_fields(prior, ["operations"]) &&
      !items.is_empty() => items.copy()
    _ => @failure.fail("Desk operation state invalid")
  }

  let seen : Set[String] = Set([])
  let mut retry = false

  for old in operations {
    guard @jsonio.field(old, "eventId") is String(old_event) &&
      desk_id(Json::string(old_event)) &&
      !seen.contains(old_event) &&
      @jsonio.field(old, "parentThreadId") == Json::string(parent) &&
      @jsonio.field(old, "generation") == Json::string(generation) &&
      @jsonio.field(old, "taskId") == Json::string(task) &&
      desk_response_shape(@jsonio.field(old, "response")) else {
      @failure.fail("Desk operation state invalid")
    }
    seen.add(old_event)
    let status = desk_receipt(call, {
      "parentThreadId": Json::string(parent),
      "generation": Json::string(generation),
      "eventId": Json::string(old_event),
    })

    match @jsonio.field(status, "outcome") {
      String("done") => if old == input { return status }
      String("not_sent") if old == input => retry = true
      String("not_sent") if desk_distinct_operation(old, input) => ()
      _ =>
        @failure.fail(
          "previous Desk operation unresolved; do not resend or use a new event",
        )
    }
  }

  let event = @jsonio.field(input, "eventId")

  if !retry {
    let status = desk_receipt(call, {
      "parentThreadId": Json::string(parent),
      "generation": Json::string(generation),
      "eventId": event,
    })
    guard @jsonio.field(status, "outcome") == Json::string("not_recorded") else {
      @failure.fail("Desk event already recorded or unknown")
    }
  }

  let registration = desk_success(call, "desk-get", Some(key))
  let before = desk_report_context(
    parent, generation, task, call, read_sessions, read_states,
  )
  guard desk_registration_matches(key, registration, before) &&
    @jsonio.field(input, "workerThreadId") ==
    @jsonio.field(registration, "workerThreadId") &&
    @jsonio.field(input, "revision") == @jsonio.field(registration, "revision") &&
    @jsonio.field(input, "reportRevision") ==
    @jsonio.field(registration, "reportRevision") &&
    desk_future(@jsonio.field(registration, "expiresAt")) &&
    desk_response_allowed(@jsonio.field(input, "response"), registration, retry) else {
    @failure.fail("Desk response no longer matches the registered report")
  }

  if before !=
    desk_report_context(
      parent, generation, task, call, read_sessions, read_states,
    ) ||
    registration != desk_success(call, "desk-get", Some(key)) {
    @failure.fail("Desk registration or assignment changed before send")
  }

  if !retry {
    operations.push(input)
  }

  @store.save_json(
    state_path,
    { "operations": Json::array(operations) },
    exclusive=false,
  )
  guard input is Object(fields) else { @failure.fail("invalid Desk response") }
  let host_input = fields.copy()
  host_input.remove("reportRevision")
  let output = call(["autonomy", "desk-send"], Some(Json::object(host_input))) catch {
    _ =>
      @failure.fail(
        "Desk delivery unknown; inspect the original event without resending",
      )
  }
  guard output is { "exit": Number(0, ..), "body": body, .. } &&
    @jsonio.field(body, "outcome")
    is String("done" | "not_sent" | "pending" | "unknown") else {
    @failure.fail(
      "Desk delivery unknown; inspect the original event without resending",
    )
  }
  let receipt = desk_receipt(call, {
    "parentThreadId": Json::string(parent),
    "generation": Json::string(generation),
    "eventId": event,
  })
  guard @jsonio.field(receipt, "outcome") != Json::string("not_recorded") else {
    @failure.fail(
      "Desk delivery unknown; inspect the original event without resending",
    )
  }
  receipt
}

///|
async fn desk_receipt(
  call : Query,
  key : Json,
) -> Json raise @failure.TaskFailed {
  let body = desk_success(call, "desk-status", Some(key))
  guard @jsonio.field(body, "parentThreadId") ==
    @jsonio.field(key, "parentThreadId") &&
    @jsonio.field(body, "generation") == @jsonio.field(key, "generation") &&
    @jsonio.field(body, "eventId") == @jsonio.field(key, "eventId") &&
    @jsonio.field(body, "outcome")
    is String("done" | "pending" | "unknown" | "not_sent" | "not_recorded") else {
    @failure.fail("Desk delivery status unavailable or mismatched")
  }
  {
    "parentThreadId": @jsonio.field(key, "parentThreadId"),
    "generation": @jsonio.field(key, "generation"),
    "eventId": @jsonio.field(key, "eventId"),
    "outcome": @jsonio.field(body, "outcome"),
  }
}

///|
fn desk_future(value : Json) -> Bool {
  value is String(time) &&
  @timestamp.parse(time) is Some(deadline) &&
  @timestamp.parse(@store.now_iso()) is Some(now) &&
  deadline > now
}

///|
fn desk_id(value : Json) -> Bool {
  value is String(text) &&
  !text.is_empty() &&
  text.trim() == text &&
  text.length() <= 256
}

///|
fn desk_response_shape(response : Json) -> Bool {
  match response {
    { "kind": "consultation", "text": String(text), .. } =>
      report_fields(response, ["kind", "text"]) &&
      !text.trim().is_empty() &&
      text.trim().length() <= 64000
    { "kind": "answer", "questionId": id, "option": option, .. } =>
      report_fields(response, ["kind", "questionId", "option"]) &&
      desk_id(id) &&
      desk_id(option)
    _ => false
  }
}

///|
fn desk_distinct_operation(old : Json, input : Json) -> Bool {
  guard @jsonio.field(old, "parentThreadId") ==
    @jsonio.field(input, "parentThreadId") &&
    @jsonio.field(old, "generation") == @jsonio.field(input, "generation") &&
    @jsonio.field(old, "taskId") == @jsonio.field(input, "taskId") &&
    @jsonio.field(old, "eventId") != @jsonio.field(input, "eventId") &&
    @jsonio.field(old, "revision") != @jsonio.field(input, "revision") else {
    return false
  }

  match (@jsonio.field(old, "response"), @jsonio.field(input, "response")) {
    (
      { "kind": "answer", "questionId": String(a), .. },
      { "kind": "answer", "questionId": String(b), .. },
    ) => a != b
    (
      { "kind": "consultation", "text": String(a), .. },
      { "kind": "consultation", "text": String(b), .. },
    ) => a.trim() != b.trim()
    ({ "kind": "answer", .. }, { "kind": "consultation", .. })
    | ({ "kind": "consultation", .. }, { "kind": "answer", .. }) => true
    _ => false
  }
}

///|
fn desk_response_allowed(
  response : Json,
  registration : Json,
  retry : Bool,
) -> Bool {
  match response {
    { "kind": "consultation", .. } => true
    { "kind": "answer", "questionId": String(id), "option": String(option), .. } => {
      guard @jsonio.field(registration, "questions") is Array(questions) &&
        questions.filter(q => @jsonio.field(q, "id") == Json::string(id))
        is [question] &&
        @jsonio.field(question, "options") is Array(options) else {
        return false
      }
      options.contains(Json::string(option)) &&
      desk_future(@jsonio.field(question, "expiresAt")) &&
      (retry || @jsonio.field(question, "consumed") is False)
    }
    _ => false
  }
}
