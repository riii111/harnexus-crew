///|
pub enum Command {
  Launch(@workflow.LaunchInput)
  Review(@workflow.ReviewInput)
  ReviewRecord(@workflow.ReviewRecordInput)
  State(@workflow.StateInput)
  Resolve(@workflow.ResolveInput)
  Name(@workflow.NameInput)
  Watch(@workflow.WatchInput)
  Monitor(@workflow.MonitorInput)
  Environment
  Check
  Cloud(@workflow.CloudInput)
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
    "launch", "review", "review-record", "state", "resolve", "name", "watch", "monitor",
    "environment", "check", "cloud",
  ]
}

///|
/// `command` must be one of `command_names`.
pub fn parse_command(
  command : String,
  rest : ArrayView[String],
) -> Parsed raise UsageError {
  let specs = specs_of(command)
  specs.push({ name: "help", kind: Flag, })
  let options = parse_options(rest, specs, allow_action=command == "monitor")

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
  parse_options(rest, [{ name: "id", kind: Text, }]).text("id")
}

///|
fn specs_of(command : String) -> Array[OptionSpec] {
  let text = fn(name : String) -> OptionSpec { { name, kind: Text, } }
  let flag = fn(name : String) -> OptionSpec { { name, kind: Flag, } }

  match command {
    "launch" =>
      [
        text("request"),
        text("model"),
        text("thinking"),
        text("autonomy-generation"),
        flag("retry-refused"),
      ]
    "review" =>
      [
        text("request"),
        text("ask"),
        text("model"),
        text("thinking"),
        flag("update-base"),
        text("recover"),
        text("autonomy-generation"),
        flag("retry-refused"),
      ]
    "review-record" =>
      [
        text("request"),
        text("event"),
        text("finding"),
        text("base"),
        text("head"),
        text("decision"),
        text("resolution"),
      ]
    "state" =>
      [text("request"), text("parent"), text("generation"), flag("compact")]
    "resolve" =>
      [text("request"), flag("sent"), flag("not-sent"), text("thread-id")]
    "name" => [text("pr")]
    "monitor" => [text("manifest"), text("state"), text("actor"), flag("all")]
    "watch" =>
      [
        flag("dry-run"),
        { name: "pr", kind: TextList, },
        text("release"),
        flag("status"),
        flag("sender"),
        text("link"),
      ]
    "cloud" =>
      [
        text("link"),
        text("prompt-file"),
        text("project"),
        text("title"),
        text("model"),
        text("thinking"),
      ]
    _ => []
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
    "review-record" =>
      ReviewRecord({
        request: require_text(options, "request"),
        event: require_text(options, "event"),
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
    "name" => Name({ pr: require_text(options, "pr"), })
    "monitor" => Monitor(parse_monitor_input(options))
    "watch" => Watch(parse_watch_input(options))
    "cloud" => Cloud(parse_cloud_input(options))
    "environment" => Environment
    _ => Check
  }
}

///|
fn parse_monitor_input(
  options : ParsedOptions,
) -> @workflow.MonitorInput raise UsageError {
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
    Some("list") => List(actor, options.flag("all") || actor == Some("none"))
    Some("run") => Run
    _ => raise UsageError("expected init, list or run")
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
      options.flag("retry-refused")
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
  let args : @workflow.WatchInput = {
    dry_run: options.flag("dry-run"),
    prs: options.list("pr"),
    release: options.text("release"),
    status: options.flag("status"),
    sender: options.flag("sender"),
    link: options.text("link"),
  }

  if !args.prs.is_empty() && !args.dry_run {
    raise UsageError("--pr is only for --dry-run")
  }

  let modes = [
    args.release is Some(_),
    args.dry_run,
    args.status,
    args.sender,
    args.link is Some(_),
  ]

  if modes.filter(fn(on) { on }).length() > 1 {
    raise UsageError(
      "use only one of --dry-run, --release, --status, --sender and --link",
    )
  }

  args
}

///|
fn parse_cloud_input(
  options : ParsedOptions,
) -> @workflow.CloudInput raise UsageError {
  let link = options.text("link")
  let prompt_file = options.text("prompt-file")

  if (link is None) == (prompt_file is None) {
    raise UsageError("exactly one of --link and --prompt-file is required")
  }

  {
    link,
    prompt_file,
    project: options.text("project"),
    title: options.text("title"),
    model: options.text("model"),
    thinking: options.text("thinking"),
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
