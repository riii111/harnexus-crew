///|
/// Starts the worker of a task in a thread of its own, once: running it again for the same task and request finds the worker it started.
pub async fn launch(
  args : @workflow.LaunchInput,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  launch_in(Context::of_env(env, which~), args)
}

///|
async fn launch_in(
  ctx : Context,
  args : @workflow.LaunchInput,
) -> Json raise @failure.TaskFailed {
  check_autonomy_host(ctx.env, args.autonomy_generation)

  @workflow.refuse_in_cloud(ctx.env, "launch")

  let request = @request.LaunchRequest::from_json(
    @store.read_regular_json(args.request),
    ctx.probe,
  )
  let data = request.to_json()

  let event_id = launch_event_id(request.session_key())

  let ports = match args.autonomy_generation {
    Some(generation) => gate_ports(ctx.ports, generation, event_id)
    None => ctx.ports
  }

  let session = open_launch_session(ctx.env, ports, request)
  if session.state is Some(state) {
    if !same_task(value_of(state, "request"), data) {
      @failure.fail(
        "\{request.task_id} already has worker \{@jsonio.as_text(value_of(state, "threadId"))} launched with a different request",
      )
    }

    if args.autonomy_generation is Some(generation) {
      let caller = @request.read_caller_id(ctx.env)

      if state.get("autonomyGeneration") != Some(Json::string(generation)) ||
        state.get("parentThreadId") != Some(Json::string(caller)) {
        @failure.fail(
          "existing worker belongs to another launch; no autonomous worker was started",
        )
      }
    }

    return Json::object({
      "existing": value_of(state, "threadId"),
      "state": Json::string(session.state_path),
    })
  }

  let environment : Map[String, Json] = { "type": Json::string("worktree") }
  let target : Map[String, Json] = {
    "type": Json::string("project"),
    "projectId": Json::string(request.project_id),
    "environment": Json::object(environment),
  }

  if request.starting_branch is Text(branch) && branch != "" {
    environment["startingState"] = Json::object({
      "type": Json::string("branch"),
      "branchName": Json::string(branch),
    })
  }

  let fields = request.build_worker_fields(ctx.probe)
  let prompt = (ctx.prompt)(Worker, fields)

  let sent : Map[String, Json] = {
    "prompt": Json::string(prompt),
    "target": Json::object(target),
    "title": Json::string(thread_title("Impl", data)),
  }
  apply_model_settings(ctx, sent, WorkerModel, args.model, args.thinking)

  let caller = @request.read_caller_id(ctx.env)
  let records = [("request", data), ("workspace", Json::object(target))]

  if args.autonomy_generation is Some(generation) {
    records.append(autonomy_metadata(caller, generation, event_id))
    // A late worker must keep its original return route, not adopt a fresh grant.
    sent["prompt"] = Json::string(prompt + worker_guidance(caller, generation))
  } else {
    let app = match @environment.app_of(ctx.env) {
      T3 => "T3 Code"
      Codex => "Codex App"
    }

    sent["prompt"] = Json::string(
      prompt +
      "\n\n起動元のチャット（\{app}）: \{caller}\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\n",
    )
  }

  session.send(caller, "create_thread", sent, records)
}

///|
fn open_launch_session(
  env : @environment.Env,
  ports : Ports,
  request : @request.LaunchRequest,
) -> Session raise @failure.TaskFailed {
  let directory = @store.state_directory(
    env.state_root(),
    "launch",
    request.session_key(),
  )
  Session::open(
    directory,
    ports,
    confirmed=(thread, pending, sent, _) => {
      let state : Map[String, Json] = {
        "threadId": Json::string(thread),
        "request": value_of(pending, "request"),
        "sent": sent,
      }

      keep_autonomy(pending, state)
      state
    },
    summarize=(state, _) => {
      "kind": Json::string("launch"),
      // The session is kept per task, so its request names the task before anything was sent.
      "taskId": Json::string(request.task_id),
      "workerThreadId": @jsonio.field(state_json(state), "threadId"),
    },
  )
}

///|
fn same_task(recorded : Json, data : Json) -> Bool {
  // To avoid starting another worker after a rename, exclude the display name from identity checks.
  recorded is Object(_) && without_name(recorded) == without_name(data)
}

///|
fn without_name(request : Json) -> Json {
  match request {
    Object(members) => {
      let kept : Map[String, Json] = Map([])

      for key, item in members {
        if key != "displayName" {
          kept[key] = item
        }
      }

      Json::object(kept)
    }
    other => other
  }
}
