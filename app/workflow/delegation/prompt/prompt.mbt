///|
pub(all) enum TemplateKind {
  Worker
  Reviewer
  AutonomousReviewer
}

///|
fn TemplateKind::name(self : TemplateKind) -> String {
  match self {
    Worker => "worker"
    Reviewer | AutonomousReviewer => "reviewer"
  }
}

///|
/// The prompt a new chat receives: the configured template of `kind`, with its links resolved and `fields` filled in.
pub fn render_task_prompt(
  env : @environment.Env,
  kind : TemplateKind,
  fields : Map[String, String],
) -> String raise @failure.TaskFailed {
  let config_path = template_config_path(env)
  if !@store.path_exists(config_path) {
    @failure.fail(
      "\{config_path} does not exist; set templates.\{kind.name()} there to the \{kind.name()} prompt template",
    )
  }

  let config = read_config(config_path)

  let configured = match kind {
    Worker => config.worker
    Reviewer | AutonomousReviewer => config.reviewer
  }

  match configured {
    Some(path) => render_as(kind, path, fields)
    None =>
      @failure.fail("templates.\{kind.name()} is not set in \{config_path}")
  }
}

///|
/// The replies a reviewer template must be filled for: a worker in the Codex App of either AI, and a Claude Code cloud session.
let replies : Array[String] = ["Codex", "Claude", "Cloud"]

///|
/// Renders every configured template as launch and review would, so an update can tell before it is switched to that it cannot fill them.
/// A template that is not configured is only named.
pub fn check_templates(
  env : @environment.Env,
) -> Json raise @failure.TaskFailed {
  let config_path = template_config_path(env)
  if !@store.path_exists(config_path) {
    return checked(None, None, Json::null())
  }

  let config = read_config(config_path)
  if config.worker is Some(path) {
    ignore(render_as(Worker, path, @request.sample_worker_fields()))
  }

  let mut cursor = Json::null()

  if config.reviewer is Some(path) {
    for reply in replies {
      ignore(render_as(Reviewer, path, @request.sample_reviewer_fields(reply)))
    }

    cursor = check_reply_readiness(path, "Cursor")
  }

  checked(config.worker, config.reviewer, cursor)
}

///|
fn render_as(
  kind : TemplateKind,
  path : String,
  fields : Map[String, String],
) -> String raise @failure.TaskFailed {
  try {
    let template = normalize_links(read_text(path))
    let folder = @path.dirname(@store.resolve_real_path_or_self(path))

    @template.format(template, fields, resolve=name => {
      resolve_link(kind, folder, name, fields)
    })
  } catch {
    @failure.TaskFailed(message) =>
      @failure.fail("the \{kind.name()} template \{path}: \{message}")
  }
}

///|
fn read_config(
  config_path : String,
) -> TemplateConfig raise @failure.TaskFailed {
  let json = @jsonio.parse(read_text(config_path)) catch {
    _ => @failure.fail("\{config_path} is not valid JSON")
  }
  TemplateConfig::from_json(config_path, json)
}

///|
fn read_text(path : String) -> String raise @failure.TaskFailed {
  @store.read_regular_text(path) catch {
    failed => @failure.fail(failed.user_message())
  }
}

///|
fn check_reply_readiness(path : String, reply : String) -> Json {
  try {
    ignore(render_as(Reviewer, path, @request.sample_reviewer_fields(reply)))
    Json::object({ "ready": true })
  } catch {
    @failure.TaskFailed(reason) =>
      Json::object({ "ready": false, "reason": Json::string(reason) })
  }
}

///|
fn checked(worker : String?, reviewer : String?, cursor : Json) -> Json {
  Json::object({
    "templates": Json::object({
      "worker": name_or_null(worker),
      "reviewer": name_or_null(reviewer),
    }),
    "cursor": cursor,
  })
}

///|
fn name_or_null(path : String?) -> Json {
  match path {
    Some(path) => Json::string(path)
    None => Json::null()
  }
}
