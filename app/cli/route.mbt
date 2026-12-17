///|
async fn run_command(command : @args.Command, env : @environment.Env) -> Json {
  let which = @which.in_env(env)

  match command {
    Environment => @status.environment_command(env)
    State(
      { request: None, parent: Some(parent), generation: Some(generation), .. }
    ) => @status.autonomy_state_command(env, parent, generation)
    State({ request: None, .. }) => @status.state_command(env)
    State({ request: Some(request), compact, .. }) => {
      let state = @session.show_request_state(request, env, which~)
      if compact && state is Object(fields) {
        fields.remove("prompt")
      }

      state
    }
    Launch(args) => @session.launch(args, env, which~)
    Review(args) =>
      @session.review(args, env, which~, cloud=args => @cloud.review(args, env))
    Resolve(args) => @session.resolve(args, env, which~)
    Name(args) => @session.name(args, env, which~)
    Watch(args) => @watch.watch(args, env, which~)
    Check => {
      @session.check_model_settings(env)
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
