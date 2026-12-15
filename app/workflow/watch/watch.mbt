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
  if !origin(caller) {
    return pr_wake(["link", link])
  }

  link_own_pr(link, caller, pr_wake~)
}

///|
/// An autonomous worker is watched for its own PR, so review comments reach the chat doing the work.
/// It never takes over a PR another chat is watched for, and the watch's record is checked after the link.
async fn link_own_pr(
  link : String,
  worker : String,
  pr_wake~ : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed,
) -> Map[String, Json] raise @failure.TaskFailed {
  guard pr_key(link) is Some(pr) else {
    @failure.fail("\{link} is not watched: \{NOT_LINKABLE}")
  }

  let before = pr_wake(["status", "--json"])
  if watched_for(before, pr, free=["stopped", "ended"]) is Some(other) &&
    other != worker {
    return {
      "watched": Json::null(),
      "skipped": Json::string("watched_by_another_chat"),
      "watchedBy": Json::string(other),
      "warning": Json::string(
        "\{link} is already watched for chat \{other}, so it was left as it is",
      ),
    }
  }

  let linked = pr_wake(["link", link])
  let after = pr_wake(["status", "--json"])
  // A stopped watch linked to a new chat is resumed by the engine later, so only an ended one fails the check.
  guard watched_for(after, pr, free=["ended"]) is Some(holder) &&
    holder == worker else {
    @failure.fail(
      "\{link} is not watched for \{worker}: the PR watch records no such link after linking",
    )
  }

  linked
}

///|
/// The chat a PR is linked to, as `pr-wake watch status --json` lists it, unless its watch is in one of the `free` states.
fn watched_for(
  status : Map[String, Json],
  pr : String,
  free~ : Array[String],
) -> String? {
  guard status.get("prs") is Some(Array(entries)) else { return None }

  for entry in entries {
    if entry is Object(fields) &&
      fields.get("pr") is Some(String(url)) &&
      pr_key(url) == Some(pr) &&
      fields.get("worker") is Some(String(worker)) &&
      !(fields.get("status") is Some(String(state)) && free.contains(state)) {
      return Some(worker)
    }
  }

  None
}

///|
async fn call_prwake(
  env : @environment.Env,
  args : Array[String],
) -> Json raise @failure.TaskFailed {
  Json::object(@prwake.call(env, args))
}
