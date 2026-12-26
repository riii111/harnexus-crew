///|
pub async fn bind_observer(
  generation : String,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let skipped : Json = { "bound": false }
  guard observer_approval(env) is Some((name, allowed)) else { return skipped }
  let parent = run_command(
    env,
    ["harnexus", "autonomy", "status"],
    None,
    which~,
  )
  guard parent
    is {
      "active": true,
      "generation": String(current),
      "threadId": String(thread),
      "repositories": Array(repos),
      ..
    } &&
    current == generation &&
    !thread.trim().is_empty() else {
    @failure.fail("cannot confirm the active parent and generation")
  }
  if repos.is_empty() || !repos.all(repo => allowed.contains(repo)) {
    return skipped
  }

  let source = Json::string("observer:\{name}")
  let request : Json = {
    "generation": Json::string(generation),
    "sourceThreadId": source,
  }
  let receipt = run_command(
    env,
    ["harnexus", "autonomy", "bind"],
    Some(request),
    which~,
  )
  let expected : Json = {
    "threadId": Json::string(thread),
    "generation": Json::string(generation),
    "sourceThreadId": source,
  }
  guard receipt == expected else {
    @failure.fail("observer binding was not confirmed")
  }
  { "bound": true }
}

///|
fn observer_approval(
  env : @environment.Env,
) -> (String, Array[Json])? raise @failure.TaskFailed {
  let config = env.config_home()
  guard config.has_prefix("/") else {
    @failure.fail("cannot resolve observer configuration directory")
  }
  guard @store.read_private_json_if_exists("\{config}/autonomy-observers.json")
    is Some(settings) else {
    return None
  }
  guard settings is Object(workspaces) else {
    @failure.fail("invalid observer configuration")
  }
  guard @env.current_dir() is Some(workspace) else {
    @failure.fail("cannot resolve working directory")
  }
  guard workspaces.get(workspace) is Some(approval) && approval != Json::null() else {
    return None
  }
  guard approval
    is { "observer": String(name), "repositories": Array(allowed), .. } &&
    valid_observer_name(name) &&
    !allowed.is_empty() &&
    allowed.all(r => r is String(repo) && !repo.trim().is_empty()) else {
    @failure.fail("invalid observer approval")
  }

  Some((name, allowed))
}

///|
fn valid_observer_name(name : String) -> Bool {
  !name.is_empty() &&
  name.length() <= 64 &&
  @text.is_ascii_alphanumeric(name[0].to_int()) &&
  name
  .iter()
  .all(c => {
    @text.is_ascii_alphanumeric(c.to_int()) || c == '.' || c == '_' || c == '-'
  })
}
