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
    records.append(autonomy_metadata(caller, generation, event_id))
    // A late worker must keep its original return route, not adopt a fresh grant.
    let envelope = return_envelope(caller, generation)
    sent["prompt"] = Json::string(
      prompt +
      "\n\n自律委任の返却先（固定）: " +
      envelope +
      "\nopen 済みの outcome 台帳があれば先に証拠を記録する。親への相談・完了の連絡は通常の返信手順と重ねない。この固定した返却先に eventId（task・round・candidate・報告種別で固定し、送信前に記録する）と prompt（結論・根拠の参照）を加えた JSON を harnexus autonomy event の標準入力に渡す。自分の実スレッドからだけ送り、停止・世代違い・送達不明なら別 ID での再送も別経路での起動もしない。この自律案件では通常の起動・レビュー・PR監視の手順よりこの指示を優先し、追加の worker と通常経路の reviewer や PR監視を起動しない。レビューが必要になったら、自分のスレッドで通常の依頼 JSON に固定された世代を指定し harnexus-crew review --autonomy-generation を実行する。返ったレビューの送信元と base・head を state の固定値と照合し、現在の HEAD も固定 head と一致することを確認する。指摘を反映して同じ reviewer に再依頼する。停止・世代違い・送達不明なら別経路を使わず親へ状況を報告する。許可された到達点まで進める。" +
      "\n成功した最終成果のイベントには、harnexus autonomy --help に acknowledge がある場合だけ completedResult: true を加える。相談・途中報告・失敗は従来どおり送る。レビューの判定を照合して扱った後、completedResult: true が付いた受信イベントの外側の JSON から threadId、generation、sourceThreadId、eventId を取り、harnexus autonomy acknowledge の標準入力に一度だけ渡す。既読にできなくても成果処理は続ける。",
    )
  }

  if args.record_parent && args.autonomy_generation is None {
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

      for key in ["autonomyGeneration", "autonomyEventId"] {
        if pending.get(key) is Some(value) {
          state[key] = value
        }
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
