///|
async fn run_command(command : @args.Command, env : @environment.Env) -> Json {
  if @environment.app_of(env) is T3 && !(command is (Environment | Check)) {
    @failure.fail("T3 Code is unsupported. Run Crew from the Codex App")
  }

  let which = @which.in_env(env)

  match command {
    CloudWorker(action, repo, task) =>
      @records.cloud_worker(env, action, repo, task)
    Rework(path) => {
      let input = @utf8.decode(@stdio.stdin.read_all()) catch {
        _ => @failure.fail("cannot read observation")
      }
      Json::string(@records.record_rework(path, input))
    }
    DispatchState(path) => @dispatch.state(path, @dispatch.input(), env)
    DispatchPurpose => @dispatch.select(@dispatch.input())
    DispatchCheck => @dispatch.assignments(@dispatch.input())
    Environment => @status.environment_command(env)
    State(Autonomy(parent~, generation~)) =>
      @status.autonomy_state_command(env, parent, generation, which~)
    State(Issue(issue)) => @status.issue_state(env, issue)
    State(All) => @status.state_command(env)
    State(Request(request, compact~)) =>
      @delegation.show_request_state(request, env, which~, compact~)
    Launch(args) => {
      let result = @delegation.launch(args, env, which~)

      complete_launch_report(result, input => {
        @supervision.report_write_for_launch(input, env, which~)
      })
    }
    Review(args) => {
      let result = @delegation.review(args, env, which~, cloud=args => {
        @cloud.review(args, env)
      })
      @supervision.observe_draft_worker(env, which~)
      result
    }
    ReviewStatus(task, raw_id, worker, head, pr) =>
      @supervision.review_status(
        { task, raw_id, worker, head, pr, },
        env,
        which~,
      )
    Reports(parent, generation, task, candidates) =>
      @supervision.work_reports(
        parent,
        generation,
        task,
        env,
        which~,
        candidates~,
      )
    DraftMeasurements(parent, generation) =>
      @supervision.draft_measurements(parent, generation, env)
    ReportWrite(path) => @supervision.report_write(path, env, which~)
    ReportPatch(input, retry) =>
      @supervision.report_patch(input, retry, env, which~)
    ReviewRecord(args) => @delegation.record_review_finding(args, env, which~)
    Resolve(args) => @delegation.resolve(args, env, which~)
    Name(args) => {
      let result = @delegation.name(args, env, which~)
      if @jsonio.field(result, "watched") is String(_) {
        @supervision.observe_draft_worker(env, which~)
      }
      result
    }
    Monitor(args) => @supervision.monitor(args, env, which~)
    BindObserver(generation) =>
      @supervision.bind_observer(generation, env, which~)
    Watch(args) => {
      let result = @watch.watch(args, env, which~)
      if args is Link(_) && @jsonio.field(result, "watched") is String(_) {
        @supervision.observe_draft_worker(env, which~)
      }
      result
    }
    Check => {
      @delegation.check_model_settings(env)
      @prompt.check_templates(env)
    }
  }
}

///|
async fn complete_launch_report(
  result : Json,
  write : async (Json) -> Json raise @failure.TaskFailed,
) -> Json noraise {
  if result is Object(fields) &&
    fields.get("reportRegistrationInput") is Some(input) {
    fields.remove("reportRegistrationInput")
    fields["reportRegistration"] = write(input) catch {
      @failure.TaskFailed(message) =>
        {
          "status": "unconfirmed",
          "reason": Json::string(message),
          "input": input,
        }
    }
  }

  result
}

///|
async fn adapter_run(
  argv : ArrayView[String],
  read_env : () -> @environment.Env raise,
) -> @run.CommandRun {
  @adapter.run(argv, () => {
    let env = read_env()
    @workflow.require_home(env)
    env
  })
}
