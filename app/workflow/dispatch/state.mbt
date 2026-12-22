///|
async fn convert(
  env : @environment.Env,
  source : String,
  yaml~ : Bool,
) -> String raise @failure.TaskFailed {
  guard @which.in_env(env)("yq") is Some(yq) else {
    @failure.fail("yq is required for dispatch-state")
  }

  let args = if yaml {
    ["-p=json", "-o=yaml", "."]
  } else {
    ["-p=yaml", "-o=json", "."]
  }

  let output = @process.run_process(
    yq,
    args[:],
    source,
    cwd=".",
    env=env.to_map(),
    timeout_ms=30000,
    kill_grace_ms=1000,
  ) catch {
    _ => @failure.fail("cannot run yq")
  }
  guard output.status == 0 && output.ended is Exit else {
    @failure.fail("yq conversion failed: \{output.stderr}")
  }
  output.stdout
}

///|
fn decision_memo(
  root : String,
  stem : String,
  name : String,
) -> String raise @failure.TaskFailed {
  let memo = "\{root}/decisions/\{stem}.md"
  let legacy = "\{root}/decisions/\{name}.md"
  if @store.is_file(legacy) {
    guard !@store.is_file(memo) else {
      @failure.fail("ambiguous decision memo")
    }
    return legacy
  }

  if @store.is_file(memo) {
    memo
  } else {
    ""
  }
}

///|
pub async fn state(
  path : String,
  request : Json,
  env : @environment.Env,
) -> Json raise @failure.TaskFailed {
  guard @env.current_dir() is Some(cwd) else {
    @failure.fail("cannot resolve working directory")
  }
  let path = @path.resolve(cwd~, [path])
  let name = @path.basename(path)
  let stem = match name.rev_split_once(".") {
    Some((s, ext)) if !s.is_empty() && !ext.is_empty() => s.to_owned()
    _ => name
  }

  let root = @path.dirname(@path.dirname(path))
  let request_path = "\{root}/requests/\{stem}.json"
  let op = required(request, "operation")
  let facts = @jsonio.field(request, "facts")
  let response = Map([])

  try {
    let original = @store.read_regular_bytes(path)
    let source = @utf8.decode(original) catch {
      _ => @failure.fail("invalid UTF-8 in item")
    }
    let value = parse(convert(env, source, yaml=false))
    let before = value.stringify()
    let item = Item::new(value, required(request, "now"))
    response["result"] = item.apply(op, facts, request_path, response)
    let updated = value.stringify()
    if updated == before {
      if op == "reconcile" && response["result"] == "changed" {
        response["result"] = "unchanged"
      }

      return Json::object(response)
    }

    let output = convert(env, updated, yaml=true)
    guard parse(convert(env, output, yaml=false)) == value else {
      @failure.fail("item conversion changed values")
    }
    guard @store.read_regular_bytes(path) == original else {
      @failure.fail("item changed while processing")
    }

    if op == "prepare_launch" {
      let memo = decision_memo(root, stem, name)
      let data = item.request(facts, memo, env.home() + "/.codex/skills")
      @store.prepare_directory(@path.dirname(request_path))
      @store.write_atomic(request_path, data.stringify())
      response["request"] = Json(request_path)
    }

    @store.write_atomic(path, output, preserve_mode=true)
    Json::object(response)
  } catch {
    @store.FileFailed(..) as e => @failure.fail(e.user_message())
    @failure.TaskFailed(message) => @failure.fail(message)
    _ => @failure.fail("dispatch-state failed")
  }
}
