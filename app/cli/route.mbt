///|
async fn run_command(command : @args.Command, env : @environment.Env) -> Json {
  let which = @which.in_env(env)

  match command {
    Environment => @status.environment_command(env)
    State(Autonomy(parent~, generation~)) =>
      @status.autonomy_state_command(env, parent, generation, which~)
    State(All) => @status.state_command(env)
    State(Request(request, compact~)) =>
      @delegation.show_request_state(request, env, which~, compact~)
    Launch(args) => @delegation.launch(args, env, which~)
    Review(args) =>
      @delegation.review(args, env, which~, cloud=args => {
        @cloud.review(args, env)
      })
    ReviewRecord(args) => @delegation.record_review_finding(args, env, which~)
    Resolve(args) => @delegation.resolve(args, env, which~)
    Name(args) => @delegation.name(args, env, which~)
    Monitor(args) => @supervision.monitor(args, env, which~)
    Watch(args) => @watch.watch(args, env, which~)
    Check => {
      @delegation.check_model_settings(env)
      @prompt.check_templates(env)
    }
    Cloud(args) => @cloud.open_chat(args, env)
  }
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
