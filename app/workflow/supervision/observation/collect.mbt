///|
type Query = async (Array[String], Json?) -> Json raise @failure.TaskFailed

///|
priv struct Source {
  run : Query
  clock : () -> Double
  repositories : Array[String]
  observer : String
  parent : String
  generation : String
}

///|
pub async fn require_parent(
  run : Query,
  observer : String,
  parent : String,
  generation : String,
) -> Json raise @failure.TaskFailed {
  let answer = run(["harnexus", "observer", "parents", observer], None)
  guard answer is { "outcome": "done", "parents": Array(parents), .. } else {
    @failure.fail("observer parents unavailable")
  }

  for item in parents {
    if field(item, "threadId") == Json::string(parent) &&
      field(item, "generation") == Json::string(generation) {
      guard item is { "repositories": Array(repos), .. } &&
        repos.all(r => r is String(name) && !name.is_empty()) else {
        @failure.fail("authorized repositories unavailable")
      }
      return item
    }
  }

  @failure.fail("parent or generation is not authorized")
}

///|
async fn observe_prs(
  source : Source,
  task : String,
  spec : Json,
  watches : Array[Json],
  targets : Map[String, Json],
) -> Unit raise @failure.TaskFailed {
  guard spec is { "worker": worker, "prs": Array(prs), .. } else {
    @failure.fail("invalid scope")
  }
  let by_url : Map[String, Json] = Map([])

  for pr in prs {
    if pr is String(url) {
      by_url[url] = {
        "pr": pr,
        "status": "watching",
        "reason": "not registered",
      }
    }
  }

  for watch in watches {
    guard watch is Object(_) else { @failure.fail("invalid PR watch entry") }

    if field(watch, "worker") == worker {
      guard watch is { "pr": String(url), .. } else {
        @failure.fail("invalid watched PR")
      }
      by_url[url] = watch
    }
  }

  let urls = by_url.keys().collect()
  urls.sort()

  for url in urls {
    let target = @pull_request.pr_observation(
      source.run,
      by_url[url],
      source.repositories,
      (source.clock)(),
    )
    guard target is Object(fields) else {
      @failure.fail("invalid PR observation")
    }
    fields["observedAt"] = @json.to_json((source.clock)())
    targets["pr:\{task}:\{url}"] = target
  }
}

///|
/// Parse command responses with preserve_number_repr=true to distinguish integer timestamps and rounds.
pub async fn collect(
  run : Query,
  observer~ : String,
  parent~ : String,
  generation~ : String,
  tasks~ : Json,
  automatic~ : Bool = false,
  clock~ : () -> Double,
) -> Json raise @failure.TaskFailed {
  let registration = require_parent(run, observer, parent, generation)
  let repos = field(registration, "repositories")
  guard repos is Array(items) else {
    @failure.fail("authorized repositories unavailable")
  }
  let source = Source::{
    run,
    observer,
    parent,
    generation,
    clock,
    repositories: items.map(@jsonio.as_text),
  }
  let state = run(
    ["harnexus-crew", "state", "--parent", parent, "--generation", generation],
    None,
  )
  guard state is Object(_) else { @failure.fail("crew state unavailable") }
  guard field(state, "parentThreadId") == Json::string(parent) &&
    field(state, "autonomyGeneration") == Json::string(generation) else {
    @failure.fail("crew state identity mismatch")
  }
  guard state is { "sessions": Array(sessions), .. } else {
    @failure.fail("crew sessions unavailable")
  }
  guard run(["harnexus-crew", "watch", "--status"], None)
    is { "prs": Array(watches), .. } else {
    @failure.fail("PR watch state unavailable")
  }
  guard tasks is Object(specs) else { @failure.fail("invalid tasks") }
  let groups : Map[String, Array[Json]] = Map([])

  for task in specs.keys() {
    groups[task] = []
  }

  for s in sessions {
    guard s is { "taskId": String(task), .. } && !task.is_empty() else {
      @failure.fail("invalid crew session identity")
    }

    if !groups.contains(task) {
      groups[task] = []
    }

    groups[task].push(s)
  }

  let targets : Map[String, Json] = Map([])

  for task, group in groups {
    let spec = field(tasks, task)
    if scope_error(group, spec) is Some(reason) {
      targets["scope:\{task}"] = { "issues": [Json::string(reason)] }
    } else if field(spec, "acknowledged") is False {
      observe_prs(source, task, spec, watches, targets)
    }
  }

  for s in sessions {
    let task = @jsonio.as_text(field(s, "taskId"))

    if !targets.contains("scope:\{task}") &&
      observe_session(source, s, specs[task], automatic) is Some(target) {
      targets[session_key(s)] = target
    }
  }

  if field(require_parent(run, observer, parent, generation), "repositories") !=
    repos {
    @failure.fail("authorized repositories changed")
  }

  Json::object(targets)
}
