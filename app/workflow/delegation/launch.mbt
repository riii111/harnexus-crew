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
  if args.retry_refused && args.autonomy_generation is None {
    @failure.fail("--retry-refused requires --autonomy-generation")
  }

  @workflow.refuse_in_cloud(ctx.env, "launch")
  let request = @request.LaunchRequest::from_json(
    @store.read_regular_json(args.request),
    ctx.probe,
  )

  if request.report is Some(_) && args.autonomy_generation is None {
    @failure.fail("report registration requires an autonomous launch")
  }

  if request.draft_candidate is Some(_) && args.autonomy_generation is None {
    @failure.fail("draftCandidate requires an autonomous launch")
  }

  if args.autonomy_generation is None {
    open_launch_session(ctx.env, ctx.ports, request).check_idle()
  }

  let directory = launch_directory(ctx.env, request)

  @store.with_lock(directory, "autonomy", () => {
    launch_locked(ctx, args, request)
  })
}

///|
async fn launch_locked(
  ctx : Context,
  args : @workflow.LaunchInput,
  request : @request.LaunchRequest,
) -> Json raise @failure.TaskFailed {
  check_autonomy_host(ctx.env, args.autonomy_generation)

  @workflow.refuse_in_cloud(ctx.env, "launch")

  let data = request.to_json()

  let session = open_launch_session(ctx.env, ctx.ports, request)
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

    let existing : Map[String, Json] = {
      "existing": value_of(state, "threadId"),
      "state": Json::string(session.state_path),
    }

    if state.get("autonomyGeneration") is Some(String(_)) {
      existing["autonomyBound"] = recorded_creation_binding(Json::object(state))
    }

    if request.report is Some(_) {
      existing["reportRegistration"] = "not_attempted"
    }

    return Json::object(existing)
  }

  if args.autonomy_generation is None {
    refuse_manual_after_autonomous_history(session)
  } else {
    require_send_protocol(ctx)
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

  let report_prompt = match request.report {
    Some(report) => {
      let handoff = if args.autonomy_generation is Some(_) &&
        @jsonio.field(report, "target") == Json::string("merge") {
        "親のマージだけを残して担当の作業が終わる場合の報告は、https://github.com/riii111/harnexus-crew/blob/main/docs/work-reports.md の workerFinished を参照する。\n"
      } else {
        ""
      }
      "\n親が明示した作業報告の目標: \{report.stringify()}\n" +
      handoff
    }
    None => ""
  }

  let prompt = (ctx.prompt)(Worker, fields) +
    "\n独立レビュー指摘の採否・解決を判断したら harnexus-crew review-record --help の方法でサンドボックス外から記録する。\n" +
    report_prompt

  let sent : Map[String, Json] = {
    "prompt": Json::string(prompt),
    "target": Json::object(target),
    "title": Json::string(thread_title("Impl", data)),
  }
  apply_model_settings(ctx, sent, WorkerModel, args.model, args.thinking)

  let caller = @request.read_caller_id(ctx.env)

  let records = [("request", data), ("workspace", Json::object(target))]

  if args.autonomy_generation is Some(_) &&
    request.report
    is Some({ "target": "draft_pr" | "merge", "expectedPullRequests": [], .. }) {
    records.push(("draftMeasurementVersion", Json::number(2)))
    records.push(
      ("draftMeasurementStartedAt", Json::number(@env.now().to_double())),
    )
  }

  if request.draft_candidate is Some(_) {
    records.push(
      ("draftCandidateRequestedAt", Json::number(@env.now().to_double())),
    )
  }

  let session = if args.autonomy_generation is Some(generation) {
    let event_id = retry_event_id(
      session,
      launch_event_id(request.session_key()),
      generation,
      caller,
      without_name(data),
      args.retry_refused,
    )
    records.append(autonomy_metadata(caller, generation, event_id))
    // A late worker must keep its original return route, not adopt a fresh grant.
    sent["prompt"] = Json::string(prompt + worker_guidance(caller, generation))
    { ..session, ports: gate_ports(ctx.ports, generation, event_id), }
  } else {
    sent["prompt"] = Json::string(
      prompt +
      "\n\n起動元のチャット（Codex App）: \{caller}\nこのタスクの範囲で、この起動元への相談と完了報告を許可する。\n",
    )
    session
  }

  let result = session.send(caller, "create_thread", sent, records)

  if request.report is Some(report) &&
    args.autonomy_generation is Some(generation) &&
    result is Object(fields) {
    if @jsonio.field(result, "autonomyBound") is True &&
      @jsonio.field(result, "threadId") is String(worker) {
      fields["reportRegistrationInput"] = {
        "parentThreadId": Json::string(caller),
        "generation": Json::string(generation),
        "taskId": Json::string(request.task_id),
        "eventId": Json::string(
          "crew-report-\{@store.sha256_hex(request.session_key())}",
        ),
        "expectedRevision": 0,
        "workerThreadId": Json::string(worker),
        "payload": report,
      }
    } else {
      fields["reportRegistration"] = "not_attempted_unbound"
    }
  }

  result
}

///|
fn launch_directory(
  env : @environment.Env,
  request : @request.LaunchRequest,
) -> String {
  @store.state_directory(env.state_root(), "launch", request.session_key())
}

///|
fn open_launch_session(
  env : @environment.Env,
  ports : Ports,
  request : @request.LaunchRequest,
) -> Session raise @failure.TaskFailed {
  let directory = launch_directory(env, request)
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

      if pending.get("draftCandidateRequestedAt") is Some(at) {
        state["draftCandidateRequestedAt"] = at
      }

      if pending.get("draftMeasurementVersion") is Some(version) {
        state["draftMeasurementVersion"] = version
      }
      if pending.get("draftMeasurementStartedAt") is Some(started) {
        state["draftMeasurementStartedAt"] = started
      }

      if pending.get("autonomyGeneration") is Some(String(_)) {
        state["autonomyBound"] = binding_value(
          first_set([
            value_of(pending, "autonomyBound"),
            @jsonio.field(@jsonio.field(sent, "answer"), "bound"),
          ]),
        )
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
