///|
pub enum Command {
  Launch(@workflow.LaunchInput)
  Review(@workflow.ReviewInput)
  ReviewRecord(@workflow.ReviewRecordInput)
  ReviewStatus(String, Bool, String, String, String?)
  Reports(String?, String?, String?, Bool)
  DraftMeasurements(String, String)
  ReportWrite(String)
  ReportPatch(String, Bool)
  State(@workflow.StateInput)
  Resolve(@workflow.ResolveInput)
  Name(@workflow.NameInput)
  Watch(@workflow.WatchInput)
  Monitor(@workflow.MonitorInput)
  BindObserver(String)
  Rework(String)
  CloudWorker(@records.CloudAction, String, String)
  DispatchState(String)
  DispatchPurpose
  DispatchCheck
  Environment
  Check
}

///|
pub enum Parsed {
  /// `-h` or `--help` was given, and nothing else was wrong.
  Help
  Run(Command)
}

///|
/// The commands in the order the usage lists them.
pub fn command_names() -> Array[String] {
  [
    "launch", "review", "review-record", "review-status", "reports", "draft-measurements",
    "report-write", "report-patch", "state", "resolve", "name", "watch", "monitor",
    "bind-observer", "dispatch-state", "dispatch-purpose", "dispatch-check", "environment",
    "check", "record-rework", "codex-cloud-worker",
  ]
}

///|
/// `command` must be one of `command_names`.
pub fn parse_command(
  command : String,
  rest : ArrayView[String],
) -> Parsed raise UsageError {
  if command == "codex-cloud-worker" {
    return parse_worker(rest)
  }

  let specs = specs_of(command)
  specs["help"] = Flag
  let options = parse_options(
    rest,
    specs,
    allow_action=command == "monitor" || command == "dispatch-state",
  )

  if options.flag("help") {
    return Help
  }

  Run(build_command(command, options))
}

///|
/// Takes no `--help`; the id is None when it was not given.
pub fn parse_adapter_serve(
  rest : ArrayView[String],
) -> String? raise UsageError {
  parse_options(rest, { "id": Text }).text("id")
}

///|
fn specs_of(command : String) -> Map[String, OptionKind] {
  match command {
    "launch" =>
      {
        "request": Text,
        "model": Text,
        "thinking": Text,
        "autonomy-generation": Text,
        "retry-refused": Flag,
      }
    "review" =>
      {
        "request": Text,
        "ask": Text,
        "model": Text,
        "thinking": Text,
        "update-base": Flag,
        "recover": Text,
        "autonomy-generation": Text,
        "retry-refused": Flag,
        "replace-return": Text,
      }
    "review-status" =>
      {
        "task": Text,
        "task-id": Text,
        "worker": Text,
        "head": Text,
        "pr": Text,
      }
    "reports" =>
      {
        "parent": Text,
        "generation": Text,
        "task-id": Text,
        "draft-candidates": Flag,
      }
    "report-write" => { "input": Text }
    "draft-measurements" => { "parent": Text, "generation": Text }
    "report-patch" => { "input": Text, "retry": Flag }
    "review-record" =>
      {
        "request": Text,
        "event": Text,
        "review-event": Text,
        "finding": Text,
        "base": Text,
        "head": Text,
        "decision": Text,
        "resolution": Text,
      }
    "state" =>
      {
        "request": Text,
        "parent": Text,
        "generation": Text,
        "compact": Flag,
        "issue": Text,
      }
    "resolve" =>
      { "request": Text, "sent": Flag, "not-sent": Flag, "thread-id": Text }
    "record-rework" => { "input": Text }
    "name" => { "pr": Text }
    "bind-observer" => { "generation": Text }
    "monitor" =>
      {
        "manifest": Text,
        "state": Text,
        "actor": Text,
        "compact": Flag,
        "all": Flag,
        "worker": Text,
        "input": Text,
      }
    "watch" => { "status": Flag, "link": Text }
    _ => Map([])
  }
}

///|
fn build_command(
  command : String,
  options : ParsedOptions,
) -> Command raise UsageError {
  match command {
    "launch" =>
      Launch({
        autonomy_generation: options.text("autonomy-generation"),
        request: require_text(options, "request"),
        model: options.text("model"),
        thinking: options.text("thinking"),
        retry_refused: options.flag("retry-refused"),
      })
    "review" => Review(parse_review_input(options))
    "review-status" => {
      let (task, raw_id) = match
        (options.text("task"), options.text("task-id")) {
        (Some(key), None) => (key, false)
        (None, Some(id)) => (id, true)
        _ => raise UsageError("provide exactly one of --task and --task-id")
      }
      let worker = require_text(options, "worker")
      let head = require_text(options, "head")
      guard !task.trim().is_empty() &&
        (raw_id || task.has_prefix("gh:") || task.has_prefix("manual:")) &&
        !worker.trim().is_empty() &&
        head.length() == 40 &&
        head.iter().all(c => c.is_ascii_digit() || (c >= 'a' && c <= 'f')) else {
        raise UsageError(
          "expected a task key, worker and full lowercase head SHA",
        )
      }
      ReviewStatus(task, raw_id, worker, head, options.text("pr"))
    }
    "reports" => {
      let parent = options.text("parent")
      let generation = options.text("generation")
      let task = options.text("task-id")

      if (parent is None) != (generation is None) ||
        (task is Some(_) && parent is None) ||
        (options.flag("draft-candidates") && (task is None || parent is None)) {
        raise UsageError(
          "--parent and --generation are required together for a report",
        )
      }

      Reports(parent, generation, task, options.flag("draft-candidates"))
    }
    "report-write" => ReportWrite(require_text(options, "input"))
    "draft-measurements" =>
      DraftMeasurements(
        require_text(options, "parent"),
        require_text(options, "generation"),
      )
    "report-patch" =>
      ReportPatch(require_text(options, "input"), options.flag("retry"))
    "review-record" =>
      ReviewRecord({
        request: require_text(options, "request"),
        event: require_text(options, "event"),
        review_event: options.text("review-event"),
        finding: require_text(options, "finding"),
        base: require_text(options, "base"),
        head: require_text(options, "head"),
        decision: require_text(options, "decision"),
        resolution: require_text(options, "resolution"),
      })
    "state" => {
      let request = options.text("request")
      let parent = options.text("parent")
      let generation = options.text("generation")
      let compact = options.flag("compact")

      if options.text("issue") is Some(issue) {
        if request is Some(_) ||
          parent is Some(_) ||
          generation is Some(_) ||
          compact {
          raise UsageError("--issue must be used alone")
        }

        return State(Issue(issue))
      }

      match (request, parent, generation) {
        (Some(path), None, None) => State(Request(path, compact~))
        (None, None, None) | (None, Some(_), Some(_)) if compact =>
          raise UsageError("--compact requires --request")
        (None, None, None) => State(All)
        (None, Some(parent), Some(generation)) =>
          State(Autonomy(parent~, generation~))
        _ =>
          raise UsageError(
            "--parent and --generation must be used together, without --request",
          )
      }
    }
    "resolve" => Resolve(parse_resolve_input(options))
    "record-rework" => Rework(require_text(options, "input"))
    "name" => Name({ pr: require_text(options, "pr"), })
    "monitor" => Monitor(parse_monitor_input(options))
    "bind-observer" => {
      let generation = require_text(options, "generation")
      guard !generation.trim().is_empty() else {
        raise UsageError("--generation must not be blank")
      }
      BindObserver(generation)
    }
    "watch" => Watch(parse_watch_input(options))
    "dispatch-state" => {
      guard options.action is Some(path) &&
        path != "" &&
        options.argument is None else {
        raise UsageError("expected an item path")
      }
      DispatchState(path)
    }
    "dispatch-purpose" => DispatchPurpose
    "dispatch-check" => DispatchCheck
    "environment" => Environment
    _ => Check
  }
}

///|
fn parse_monitor_input(
  options : ParsedOptions,
) -> @workflow.MonitorInput raise UsageError {
  let compact = options.flag("compact")
  if compact && options.action != Some("list") {
    raise UsageError("--compact requires monitor list")
  }

  let actor = options.text("actor")
  match actor {
    None
    | Some(
      "orchestrator"
      | "worker"
      | "reviewer"
      | "ci"
      | "owner"
      | "unknown"
      | "none"
    ) => ()
    _ => raise UsageError("invalid monitor actor")
  }

  let action : @workflow.MonitorAction = match options.action {
    Some("init") => Init
    Some("list") =>
      List(actor, options.flag("all") || actor == Some("none"), compact~)
    Some("run") => Run
    Some("accept") => {
      guard options.argument is Some(task) && task != "" else {
        raise UsageError("accept requires TASK_ID")
      }
      Accept(task, require_text(options, "worker"))
    }
    Some("reserve-delivery") => ReserveDelivery(require_text(options, "input"))
    Some("record-delivery") => RecordDelivery(require_text(options, "input"))
    Some("list-deliveries") => ListDeliveries(options.text("input"))
    _ =>
      raise UsageError(
        "expected init, list, run, accept, reserve-delivery, record-delivery or list-deliveries",
      )
  }

  if !(action is Accept(_, _)) && options.text("worker") is Some(_) {
    raise UsageError("--worker requires accept")
  }

  if !(action is (ReserveDelivery(_) | RecordDelivery(_) | ListDeliveries(_))) &&
    options.text("input") is Some(_) {
    raise UsageError(
      "--input requires reserve-delivery, record-delivery or list-deliveries",
    )
  }

  {
    action,
    manifest: require_text(options, "manifest"),
    state: require_text(options, "state"),
  }
}

///|
fn parse_review_input(
  options : ParsedOptions,
) -> @workflow.ReviewInput raise UsageError {
  let ask = options.text("ask")

  // The reviewer keeps the model it was started with, so a question takes no model either.
  if ask is Some(_) &&
    (
      options.flag("update-base") ||
      options.text("recover") is Some(_) ||
      options.text("model") is Some(_) ||
      options.text("thinking") is Some(_) ||
      options.flag("retry-refused") ||
      options.text("replace-return") is Some(_)
    ) {
    raise UsageError(
      "--ask takes none of --update-base, --recover, --model, --thinking and --retry-refused",
    )
  }

  let request = require_text(options, "request")

  let discard_pending = match options.text("recover") {
    None => false
    Some("discard") => true
    Some(_) => raise UsageError("--recover must be one of discard")
  }

  {
    request,
    model: options.text("model"),
    thinking: options.text("thinking"),
    update_base: options.flag("update-base"),
    discard_pending,
    ask,
    autonomy_generation: options.text("autonomy-generation"),
    retry_refused: options.flag("retry-refused"),
    replace_return: options.text("replace-return"),
  }
}

///|
fn parse_resolve_input(
  options : ParsedOptions,
) -> @workflow.ResolveInput raise UsageError {
  let request = require_text(options, "request")

  if options.flag("sent") == options.flag("not-sent") {
    raise UsageError("exactly one of --sent and --not-sent is required")
  }

  { request, sent: options.flag("sent"), thread_id: options.text("thread-id"), }
}

///|
fn parse_watch_input(
  options : ParsedOptions,
) -> @workflow.WatchInput raise UsageError {
  match (options.flag("status"), options.text("link")) {
    (true, None) => Status
    (false, Some(pr)) => Link(pr)
    _ => raise UsageError("use exactly one of --status and --link")
  }
}

///|
fn require_text(
  options : ParsedOptions,
  name : String,
) -> String raise UsageError {
  match options.text(name) {
    Some(value) => value
    None => raise UsageError("--\{name} is required")
  }
}

///|
fn parse_worker(rest : ArrayView[String]) -> Parsed raise UsageError {
  if rest is ["-h" | "--help"] {
    return Help
  }

  guard rest is [action, repo, task, .. args] else {
    raise UsageError("expected operation, repository and task_id")
  }
  guard @records.valid_repo(repo) else {
    raise UsageError("repository must be owner/repo")
  }
  guard task != "" && task.trim() == task else {
    raise UsageError(
      "task_id must be nonempty and have no surrounding whitespace",
    )
  }

  let operation : @records.CloudAction = match (action, args) {
    ("get", []) => Get
    ("prepare", []) => Prepare
    ("cancel", []) => Cancel
    ("attach", [id]) => {
      guard @records.worker_id(id) is Some(uuid) else {
        raise UsageError("expected a worker UUID")
      }
      Attach(uuid)
    }
    _ => raise UsageError("invalid worker operation or arguments")
  }

  Run(CloudWorker(operation, repo, task))
}
