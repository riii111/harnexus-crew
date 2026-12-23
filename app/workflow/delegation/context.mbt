///|
priv struct Context {
  env : @environment.Env
  ports : Ports
  recover_child : async (Map[String, Json]) -> @bridge.CallAnswer noraise
  origin : async (String) -> Bool raise @failure.TaskFailed
  history : async (String) -> Json? noraise
  review_protocol : async (String, Json?) -> Json? noraise
  /// The project a reviewer is started in.
  review_project : async (String) -> String raise @failure.TaskFailed
  probe : @request.FileProbe
  git : @git.Git
  prompt : (@prompt.TemplateKind, Map[String, String]) -> String raise @failure.TaskFailed
  pr_wake : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed
}

///|
fn Context::of_env(
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Context {
  {
    env,
    ports: {
      call: (caller, tool, args) => @bridge.call_app(env, caller, tool, args),
      save: (path, data, exclusive) => @store.save_json(path, data, exclusive~),
    },
    recover_child: fields => {
      @bridge.recover_child(env, which("harnexus"), fields)
    },
    origin: thread => @bridge.delegated_origin(env, which("harnexus"), thread),
    history: parent => {
      @bridge.read_autonomy_history(env, which("harnexus"), parent)
    },
    review_protocol: (op, payload) => {
      @bridge.review_protocol_command(env, which("harnexus"), op, payload)
    },
    review_project: caller => @host.find_codex_review_project(env, caller),
    probe: @request.FileProbe::of_machine(),
    git: @git.Git::of_env(env),
    prompt: (kind, fields) => @prompt.render_task_prompt(env, kind, fields),
    pr_wake: args => @prwake.call(env, args),
  }
}
