///|
pub async fn delegated_origin(
  env : @environment.Env,
  binary : String?,
  thread : String,
) -> Bool raise @failure.TaskFailed {
  if @environment.app_of(env) is T3 {
    return false
  }

  guard binary is Some(path) else {
    if @environment.resolve_caller_socket(env) is Some(socket) &&
      @store.path_exists(socket) {
      @failure.fail("harnexus CLI is required to check the caller's origin")
    }

    return false
  }
  let ran = @process.run_command(
    path,
    ["autonomy", "origin", thread],
    env.to_map(),
    timeout_ms=30000,
  ) catch {
    @boundary.CommandFailed(message~, ..) =>
      @failure.fail("cannot check the caller's autonomy origin: \{message}")
  }
  let answer = @jsonio.parse(@text.js_trim(ran.stdout)) catch {
    _ => Json::null()
  }
  guard ran.status == 0 &&
    @jsonio.field(answer, "threadId") == Json::string(thread) else {
    @failure.fail("cannot verify the caller's autonomy origin")
  }

  match @jsonio.field(answer, "delegated") {
    True => true
    False => false
    _ => @failure.fail("cannot verify the caller's autonomy origin")
  }
}
