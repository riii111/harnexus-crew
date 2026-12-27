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
}

///|
async fn require_send_protocol(ctx : Context) -> Unit raise @failure.TaskFailed {
  match (ctx.review_protocol)("review-capabilities", None) {
    Some({ "reviewProtocol": 1, "sendProtocol": 1, .. }) => ()
    _ => @failure.fail("autonomy send capability unavailable; do not fall back")
  }
}

///|
fn launch_event_id(session_key : String) -> String {
  "crew-launch-\{@store.sha256_hex(session_key)}"
}

///|
fn binding_value(value : Json) -> Json {
  match value {
    True | False => value
    _ => Json::null()
  }
}

///|
fn refuse_manual_after_autonomous_history(
  session : Session,
  task_id? : String,
) -> Unit raise @failure.TaskFailed {
  match @store.read_json_or_null(session.history_path) {
    Null => ()
    Array(entries) =>
      for entry in entries {
        guard entry is Object(record) else {
          @failure.fail("invalid refusal history; inspect it before starting")
        }

        if record.contains("autonomyGeneration") ||
          record.contains("autonomyEventId") {
          if task_id is Some(task) {
            let candidate_task = @jsonio.field(
              value_of(record, "candidate"),
              "taskId",
            )
            guard candidate_task is String(recorded) else {
              @failure.fail(
                "invalid refusal history; inspect it before starting",
              )
            }

            if recorded != task {
              continue
            }
          }

          @failure.fail(
            "autonomous refusal history requires its original generation; do not use a manual operation",
          )
        }
      }
    _ => @failure.fail("invalid refusal history; inspect it before starting")
  }
}

///|
fn retry_event_id(
  session : Session,
  initial : String,
  generation : String,
  parent : String,
  identity : Json,
  retry : Bool,
) -> String raise @failure.TaskFailed {
  session.check_idle()
  let history = @store.read_json_or_null(session.history_path)
  let entries = match history {
    Null => []
    Array(entries) => entries
    _ => @failure.fail("invalid refusal history; inspect it before retrying")
  }

  let mut attempt = 0

  for entry in entries {
    guard entry is Object(record) else {
      @failure.fail("invalid refusal history; inspect it before retrying")
    }

    let recorded_identity = if record.contains("request") {
      without_name(value_of(record, "request"))
    } else {
      value_of(record, "candidate")
    }

    if recorded_identity != identity {
      if value_of(record, "autonomyEventId") is String(id) &&
        (id == initial || id.has_prefix("\{initial}-retry-")) {
        @failure.fail(
          "refusal belongs to a different request; inspect it before retrying",
        )
      }

      continue
    }

    if value_of(record, "parentThreadId") != Json::string(parent) ||
      value_of(record, "autonomyGeneration") != Json::string(generation) {
      @failure.fail(
        "refusal belongs to another parent or generation; inspect it before retrying",
      )
    }

    let expected = if attempt == 0 {
      initial
    } else {
      "\{initial}-retry-\{attempt}"
    }

    if value_of(record, "autonomyEventId") != Json::string(expected) ||
      value_of(record, "status") != Json::string("refused") ||
      value_of(record, "tool") != Json::string("create_thread") ||
      @jsonio.field(value_of(record, "answer"), "outcome") !=
      Json::string("first_turn_refused") {
      @failure.fail(
        "refusal history does not prove the first turn was refused; inspect it before retrying",
      )
    }

    attempt += 1
  }

  if attempt == 0 {
    if retry {
      @failure.fail("no confirmed first-turn refusal to retry")
    }

    return initial
  }

  if !retry {
    @failure.fail(
      "refusal archived; confirm the first turn did not run and fix the cause, then explicitly use --retry-refused",
    )
  }

  "\{initial}-retry-\{attempt}"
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
fn worker_guidance(
  parent : String,
  generation : String,
) -> String raise @failure.TaskFailed {
  @template.format(worker_return_guidance, {
    "envelope": return_envelope(parent),
    "generation": generation,
  })
}

///|
fn reviewer_guidance(
  worker : String,
  parent : String,
  generation : String,
  return_event : String,
) -> String raise @failure.TaskFailed {
  @template.format(reviewer_return_guidance, {
    "envelope": Json::object({
      "threadId": Json::string(worker),
      "reviewId": Json::string(return_event),
    }).stringify(),
    "parent": Json::string(parent).stringify(),
    "generation": Json::string(generation).stringify(),
  })
}

///|
fn next_review_request(
  session : Session,
) -> (Int32, Json, Json) raise @failure.TaskFailed {
  let mut previous = state_json(session.state)
  let mut latest = recorded_return_round(previous)

  // To let an unsent request keep its return ID while a retried refusal gets a new one, only confirmed and refused requests count as rounds.
  if @store.read_json_or_null(session.history_path) is Array(entries) {
    for entry in entries {
      let round = recorded_return_round(entry)
      if round > latest {
        latest = round
        previous = entry
      }
    }
  }

  let now = Json::number(@env.now().to_double())
  let first = match latest {
    0 => now
    1 => @jsonio.field(previous, "requestedAt")
    _ => @jsonio.field(previous, "firstRequestedAt")
  }
  (latest + 1, now, first)
}

///|
fn return_envelope(thread : String) -> String {
  Json::object({ "threadId": Json::string(thread) }).stringify()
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

      if tool == "create_thread" {
        if parent is Some(id) {
          payload["parentThreadId"] = Json::string(id)
        }

        payload["arguments"] = Json::object(args)
        (ports.call)(caller, "autonomy_delegate", payload)
      } else {
        for key, value in args {
          payload[key] = value
        }

        (ports.call)(caller, "autonomy_send", payload)
      }
    },
  }
}

///|
priv struct AutonomousLaunch {
  parent : String
  worker : String
  generation : String
}

///|
fn autonomous_launch(
  ctx : Context,
  request : @request.ReviewRequest,
) -> AutonomousLaunch? raise @failure.TaskFailed {
  guard request.project_id is Some(project) else { return None }
  let directory = @store.state_directory(
    ctx.env.state_root(),
    "launch",
    "\{project}\n\{request.task_id}",
  )
  let records = @store.read_records(directory)
  guard records.pending is None &&
    records.state is Some(Object(state)) &&
    state.get("parentThreadId") is Some(String(parent)) &&
    state.get("threadId") is Some(String(worker)) &&
    state.get("autonomyGeneration") is Some(String(generation)) &&
    parent != worker else {
    return None
  }

  Some({ parent, worker, generation, })
}

///|
fn worker_launched_by(
  ctx : Context,
  request : @request.ReviewRequest,
  parent : String,
) -> String? raise @failure.TaskFailed {
  match autonomous_launch(ctx, request) {
    Some(launch) if launch.parent == parent => Some(launch.worker)
    _ => None
  }
}

///|
fn keep_autonomy(
  pending : Map[String, Json],
  state : Map[String, Json],
) -> Unit {
  for
    key in [
      "parentThreadId", "autonomyGeneration", "autonomyEventId", "autonomyReturnEventId",
      "autonomyReturnRound", "requestedAt", "firstRequestedAt", "reviewProtocol",
    ] {
    if pending.get(key) is Some(value) {
      state[key] = value
    }
  }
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

  let event_id = match pending.get("autonomyEventId") {
    Some(String(id)) => @request.check_chat_id(id, "autonomy event ID")
    _ =>
      @failure.fail("the pending autonomous operation has no creation event ID")
  }

  check_autonomy_host(ctx.env, Some(generation))
  let caller = @request.read_caller_id(ctx.env)

  let parent = match pending.get("parentThreadId") {
    Some(String(id)) => id
    _ => @failure.fail("the pending autonomous operation has no parent")
  }

  let worker = @jsonio.field(value_of(pending, "candidate"), "workerChatId")

  if caller != parent && worker != Json::string(caller) {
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

  if child == caller || worker == Json::string(child) {
    @failure.fail(
      "the confirmed child must differ from the parent and reviewed worker",
    )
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

  pending["autonomyBound"] = value_of(answer.fields, "bound")
  let result = session.resolve(true, Some(child))
  guard result is Object(fields) else { return result }
  fields["autonomyBound"] = value_of(answer.fields, "bound")
  Json::object(fields)
}
