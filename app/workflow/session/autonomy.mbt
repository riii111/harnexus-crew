///|
fn check_autonomy_host(
  env : @environment.Env,
  generation : String?,
) -> Unit raise @failure.TaskFailed {
  guard generation is Some(generation) else { return }
  ignore(@request.check_chat_id(generation, "autonomy generation"))

  if @environment.parse_declared_environment(env)
    is Some({ environment: Cloud, .. }) {
    @failure.fail(
      "autonomous delegation requires the harnexus host; Cloud is unsupported, do not use an ungated operation",
    )
  }

  if @environment.app_of(env) is T3 {
    @failure.fail(
      "autonomous delegation requires the harnexus host; T3 Code is unsupported",
    )
  }
}

///|
fn launch_event_id(session_key : String) -> String {
  "crew-launch-\{@store.sha256_hex(session_key)}"
}

///|
fn autonomy_metadata(
  parent : String,
  generation : String,
  event_id : String,
) -> Array[(String, Json)] {
  [
    ("parentThreadId", Json::string(parent)),
    ("autonomyGeneration", Json::string(generation)),
    ("autonomyEventId", Json::string(event_id)),
  ]
}

///|
fn return_envelope(parent : String, generation : String) -> String {
  Json::object({
    "threadId": Json::string(parent),
    "generation": Json::string(generation),
  }).stringify()
}

///|
/// Leave Session's create/send bookkeeping intact. Only the transport crosses
/// the generation fence, and a rejection never falls back to the manual route.
fn gate_ports(
  ports : Ports,
  generation : String,
  event_id : String,
  parent? : String,
) -> Ports {
  {
    ..ports,
    call: (caller, tool, args) => {
      let payload : Map[String, Json] = {
        "generation": Json::string(generation),
        "eventId": Json::string(event_id),
      }

      if parent is Some(id) {
        payload["parentThreadId"] = Json::string(id)
      }

      if tool == "create_thread" {
        payload["arguments"] = Json::object(args)
        (ports.call)(caller, "autonomy_delegate", payload)
      } else {
        for key, value in args {
          payload[key] = value
        }

        (ports.call)(caller, "autonomy_continue", payload)
      }
    },
  }
}

///|
/// Select a launch by its original project/task; never substitute the caller
/// thread for the worker, or trust an unverified Worker ID in a review request.
fn worker_generation(
  ctx : Context,
  request : @request.ReviewRequest,
  parent : String,
  worker : String,
) -> String? raise @failure.TaskFailed {
  guard request.project_id is Some(project) else { return None }
  let directory = @store.state_directory(
    ctx.env.state_root(),
    "launch",
    "\{project}\n\{request.task_id}",
  )
  let records = @store.read_records(directory)
  guard records.pending is None &&
    records.state is Some(Object(state)) &&
    state.get("parentThreadId") == Some(Json::string(parent)) &&
    state.get("threadId") == Some(Json::string(worker)) &&
    state.get("autonomyGeneration") is Some(String(generation)) else {
    return None
  }

  Some(generation)
}

///|
fn launched_worker_for_parent(
  ctx : Context,
  request : @request.ReviewRequest,
  parent : String,
) -> String? raise @failure.TaskFailed {
  guard request.project_id is Some(project) else { return None }
  let directory = @store.state_directory(
    ctx.env.state_root(),
    "launch",
    "\{project}\n\{request.task_id}",
  )
  let records = @store.read_records(directory)
  guard records.pending is None &&
    records.state is Some(Object(state)) &&
    state.get("parentThreadId") == Some(Json::string(parent)) &&
    state.get("autonomyGeneration") is Some(String(_)) &&
    state.get("threadId") is Some(String(worker)) &&
    worker != parent else {
    return None
  }

  Some(worker)
}

///|
fn registered_worker_parent(
  ctx : Context,
  request : @request.ReviewRequest,
  worker : String,
  generation : String,
) -> String? raise @failure.TaskFailed {
  guard request.project_id is Some(project) else { return None }
  let directory = @store.state_directory(
    ctx.env.state_root(),
    "launch",
    "\{project}\n\{request.task_id}",
  )
  let records = @store.read_records(directory)
  guard records.pending is None &&
    records.state is Some(Object(state)) &&
    state.get("threadId") == Some(Json::string(worker)) &&
    state.get("autonomyGeneration") == Some(Json::string(generation)) &&
    state.get("parentThreadId") is Some(String(parent)) &&
    parent != worker else {
    return None
  }
  Some(parent)
}

///|
/// Reuse explicit resolve; only a verified autonomous creation needs a host
/// receipt repaired. A continuation is already bound and is reconciled locally.
async fn resolve_autonomous(
  ctx : Context,
  session : Session,
  sent : Bool,
  requested : String?,
) -> Json raise @failure.TaskFailed {
  guard session.pending is Some(pending) &&
    pending.get("autonomyGeneration") is Some(String(generation)) else {
    @failure.fail(
      "the pending autonomous operation changed; inspect state before resolving",
    )
  }

  match pending.get("autonomyEventId") {
    Some(String(id)) => ignore(@request.check_chat_id(id, "autonomy event ID"))
    Some(_) =>
      @failure.fail("invalid autonomy event ID in the pending operation")
    None => () // Legacy launches derive the receipt only when it was absent.
  }

  check_autonomy_host(ctx.env, Some(generation))
  let caller = @request.read_caller_id(ctx.env)

  let parent = match pending.get("parentThreadId") {
    Some(String(id)) => id
    _ => @failure.fail("the pending autonomous operation has no parent")
  }

  let worker = @jsonio.field(value_of(pending, "candidate"), "workerChatId")

  if caller != parent &&
    (
      worker != Json::string(caller) ||
      pending.get("autonomyRequesterThreadId") != Some(Json::string(caller))
    ) {
    @failure.fail(
      "only the original parent or the requesting worker may resolve an autonomous operation",
    )
  }

  if !sent ||
    pending.get("tool") != Some(Json::string("create_thread")) ||
    pending.get("status") == Some(Json::string("refused")) {
    return session.resolve(sent, requested)
  }

  let child = match (requested, pending.get("threadId")) {
    (Some(id), Some(String(known))) if id != known =>
      @failure.fail("confirmed thread ID differs from the recorded child")
    (Some(id), _) | (None, Some(String(id))) =>
      @request.check_chat_id(id, "threadId")
    _ =>
      @failure.fail(
        "thread ID is unknown; check the App, then resolve --sent --thread-id",
      )
  }

  if child == caller ||
    (
      pending.get("candidate") is Some(candidate) &&
      @jsonio.field(candidate, "workerChatId") == Json::string(child)
    ) {
    @failure.fail(
      "the confirmed child must differ from the parent and reviewed worker",
    )
  }

  let event_id = match pending.get("autonomyEventId") {
    Some(String(id)) => id
    // Before the receipt was stored locally, launch already used this stable key.
    _ if pending.get("request") is Some(Object(request)) &&
      request.get("projectId") is Some(String(project)) &&
      request.get("taskId") is Some(String(task)) =>
      launch_event_id("\{project}\n\{task}")
    _ =>
      @failure.fail("the pending autonomous operation has no creation event ID")
  }

  let recovery = {
    "generation": Json::string(generation),
    "eventId": Json::string(event_id),
    "threadId": Json::string(child),
    "verified": Json::boolean(true),
  }

  if caller != parent {
    recovery["parentThreadId"] = Json::string(parent)
  }

  let answer = (ctx.recover_child)(recovery)
  guard answer.outcome == "done" &&
    answer.fields.get("generation") == Some(Json::string(generation)) &&
    answer.fields.get("eventId") == Some(Json::string(event_id)) &&
    answer.fields.get("threadId") == Some(Json::string(child)) &&
    answer.fields.get("bound") is Some(True | False) else {
    @failure.fail(
      "host recovery not confirmed; kept pending: \{answer.to_json().stringify()}",
    )
  }

  if @store.read_json_or_null(session.pending_path) != Json::object(pending) ||
    @store.read_json_or_null(session.state_path) != session.loaded {
    @failure.fail(
      "the pending autonomous operation changed; inspect state before resolving",
    )
  }

  pending["autonomyEventId"] = Json::string(event_id)
  let result = session.resolve(true, Some(child))
  guard result is Object(fields) else { return result }
  fields["autonomyBound"] = value_of(answer.fields, "bound")
  Json::object(fields)
}
