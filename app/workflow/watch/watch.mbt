///|
/// Runs `watch` by passing each of its options to pr-wake as the subcommand it names.
/// Without an option, the long-running watch is handed to pr-wake's engine on this process's own stdio.
pub async fn watch(
  args : @workflow.WatchInput,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  @workflow.refuse_in_cloud(env, "watch")

  if args.release is Some(release) {
    return call_prwake(env, ["release", release])
  }

  if args.status {
    return call_prwake(env, ["status", "--json"])
  }

  if args.sender {
    return call_prwake(env, ["sender"])
  }

  if args.link is Some(link) {
    return Json::object(
      link_pr(
        env,
        link,
        origin=thread => {
          @bridge.delegated_origin(env, which("harnexus"), thread)
        },
        pr_wake=argv => @prwake.call(env, argv),
      ),
    )
  }

  if args.dry_run {
    let argv = ["dry-run"]

    for pr in args.prs {
      argv.push("--pr")
      argv.push(pr)
    }

    return call_prwake(env, argv)
  }

  @prwake.run_watch_engine(env, which~)
}

///|
pub async fn link_pr(
  env : @environment.Env,
  link : String,
  origin~ : async (String) -> Bool raise @failure.TaskFailed,
  pr_wake~ : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed,
) -> Map[String, Json] raise @failure.TaskFailed {
  if !is_github_pr(link) {
    @failure.fail("\{link} is not watched: \{NOT_LINKABLE}")
  }

  let variable = @environment.thread_variable(@environment.app_of(env))
  guard env.get_nonempty(variable) is Some(_) else {
    return pr_wake(["link", link])
  }
  let caller = @request.read_caller_id(env)
  if origin(caller) {
    return {
      "watched": Json::null(),
      "skipped": Json::string("autonomous"),
      "warning": Json::string(
        "direct monitoring skipped for autonomous worker; parent must check PR activity",
      ),
    }
  }

  pr_wake(["link", link])
}

///|
async fn call_prwake(
  env : @environment.Env,
  args : Array[String],
) -> Json raise @failure.TaskFailed {
  Json::object(@prwake.call(env, args))
}
