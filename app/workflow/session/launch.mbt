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
  if args.autonomy_generation is Some(_) &&
    @environment.parse_declared_environment(ctx.env)
    is Some({ environment: Cloud, .. }) {
    @failure.fail(
      "autonomous delegation requires the harnexus host; Cloud is unsupported, do not use an ungated launch",
    )
  }

  @workflow.refuse_in_cloud(ctx.env, "launch")

  let request = @request.LaunchRequest::from_json(
    @store.read_regular_json(args.request),
    ctx.probe,
  )
  let data = request.to_json()

  let ports = match args.autonomy_generation {
    Some(generation) => {
      ignore(@request.check_single_line(generation, "autonomy generation"))

      if @environment.app_of(ctx.env) is T3 {
        @failure.fail(
          "autonomous delegation requires the harnexus host; T3 Code is unsupported",
        )
      }

      let id = "crew-launch-\{@store.sha256_hex(request.session_key())}"
      {
        ..ctx.ports,
        call: (caller, _, fields) => {
          (ctx.ports.call)(caller, "autonomy_delegate", {
            "generation": Json::string(generation),
            "eventId": Json::string(id),
            "arguments": Json::object(fields),
          })
        },
      }
    }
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

    if args.record_parent && state.get("parentThreadId") is None {
      @failure.fail(
        "this task was already launched without a recorded parent; no new worker was started",
      )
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
    records.push(("autonomyGeneration", Json::string(generation)))
    // The envelope is fixed at launch: an old worker must never look up a fresh
    // generation and deliver stale evidence into a later grant.
    let envelope = Json::object({
      "threadId": Json::string(caller),
      "generation": Json::string(generation),
    })
    sent["prompt"] = Json::string(
      prompt +
      "\n\n自律委任の返却先（固定）: " +
      envelope.stringify() +
      "\nopen 済みの outcome 台帳があれば先に証拠を記録する。親への相談・完了の連絡は通常の返信手順と重ねない。この固定した返却先に eventId（task・round・candidate・報告種別で固定し、送信前に記録する）と prompt（結論・根拠の参照）を加えた JSON を harnexus autonomy event の標準入力に渡す。自分の実スレッドからだけ送り、停止・世代違い・送達不明なら別 ID での再送も別経路での起動もしない。この自律案件では task-worker の通常の起動手順よりこちらを優先し、追加の worker・reviewer・監視を起動しない。レビューが必要になったら candidate SHA を親に報告して待ち、親から届いたレビューを反映し、許可された到達点まで進める。",
    )
  }

  if args.record_parent || args.autonomy_generation is Some(_) {
    records.push(("parentThreadId", Json::string(caller)))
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

      if pending.get("parentThreadId") is Some(String(parent)) {
        state["parentThreadId"] = Json::string(parent)
      }

      if pending.get("autonomyGeneration") is Some(String(generation)) {
        state["autonomyGeneration"] = Json::string(generation)
      }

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
