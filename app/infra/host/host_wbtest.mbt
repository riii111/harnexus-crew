///|
test "the Codex App host's thread variable is CODEX_THREAD_ID" {
  inspect(codex_app_host().thread_variable, content="CODEX_THREAD_ID")
}

///|
test "the Codex App host keeps worktrees under the worktrees folder of CODEX_HOME" {
  inspect(codex_app_host().worktrees, content="/cx/worktrees")
}

///|
test "the Codex App host can rename threads" {
  inspect(codex_app_host().renames_threads, content="true")
}

///|
test "the Codex App host accepts a thinking level" {
  assert_true(codex_app_host().supports_thinking)
}

///|
test "the Codex App host replies in the template named after the worker's AI" {
  let host = codex_app_host()

  inspect((host.reply_to)("Claude"), content="Claude")

  inspect((host.reply_to)("Codex"), content="Codex")
}

///|
test "the T3 Code host's thread variable is T3CODE_THREAD_ID" {
  inspect(t3_code_host().thread_variable, content="T3CODE_THREAD_ID")
}

///|
test "the T3 Code host keeps worktrees under the worktrees folder of T3CODE_HOME" {
  inspect(t3_code_host().worktrees, content="/data/t3/worktrees")
}

///|
test "the T3 Code host keeps worktrees under .t3 in the home folder when T3CODE_HOME is unset" {
  let host = host_of(env_with_home([("T3CODE_THREAD_ID", "t")]), which=no_which)

  inspect(host.worktrees, content="/h/.t3/worktrees")
}

///|
test "the T3 Code host cannot rename threads" {
  inspect(t3_code_host().renames_threads, content="false")
}

///|
test "the T3 Code host does not accept a thinking level" {
  assert_false(t3_code_host().supports_thinking)
}

///|
test "the T3 Code host replies in the T3 template whichever AI the worker is" {
  let host = t3_code_host()

  inspect((host.reply_to)("Claude"), content="T3")

  inspect((host.reply_to)("Codex"), content="T3")
}

///|
async test "a call from the Codex App host goes to the app's bridge, which reports the switched-off call socket as not sent" {
  let host = host_of(
    env_with_home([("HARNEXUS_CALL_SOCKET", "off")]),
    which=no_which,
  )

  inspect(
    json_text((host.call)("w1", "name_thread", {}).to_json()),
    content="{\"outcome\":\"not_sent\",\"error\":\"the call socket is off (HARNEXUS_CALL_SOCKET=off)\"}",
  )
}

///|
async test "a call from the T3 Code host goes to the t3 CLI, which does not offer name_thread" {
  let host = host_of(
    env_with_home([("HARNEXUS_CALL_SOCKET", "off"), ("T3CODE_THREAD_ID", "t")]),
    which=no_which,
  )

  inspect(
    json_text((host.call)("w1", "name_thread", {}).to_json()),
    content="{\"outcome\":\"unsupported\",\"error\":\"T3 Code does not offer name_thread\"}",
  )
}

///|
async test "a Codex App reviewer runs in the project whose id is text and whose folder is the review home" {
  with_review_projects("review-project", (host, _) => {
    assert_eq(resolve_review_project(host), "p1")
  })
}

///|
async test "a Codex App reviewer's project is found by asking the app for its projects as the worker's thread" {
  with_review_projects("review-request", (host, lines) => {
    assert_eq(resolve_review_project(host), "p1")

    assert_eq(lines, [
      "{\"version\":1,\"threadId\":\"w1\",\"tool\":\"list_projects\",\"arguments\":{}}",
    ])
  })
}

///|
fn codex_app_host() -> Host {
  host_of(env_with_home([("CODEX_HOME", "/cx")]), which=no_which)
}

///|
fn t3_code_host() -> Host {
  host_of(
    env_with_home([("T3CODE_THREAD_ID", "t"), ("T3CODE_HOME", "/data/t3")]),
    which=no_which,
  )
}

///|
async fn with_review_projects(
  name : String,
  body : async (Host, Array[String]) -> Unit,
) -> Unit {
  with_home(name, home => {
    let projects = "[{\"projectId\":\"p0\",\"path\":\"/elsewhere\"},{\"projectId\":3,\"path\":\"\{home}/review-home\"},{\"projectId\":\"p1\",\"path\":\"\{home}/review-home\"},{\"projectId\":\"p2\",\"path\":\"\{home}/review-home\"}]"

    @apptestkit.with_bridge(
      name,
      _ => {
        Some(
          "{\"version\":1,\"outcome\":\"done\",\"result\":{\"projects\":\{projects}}}",
        )
      },
      (path, lines) => {
        let host = host_of(
          @apptestkit.env_of([("HOME", home), ("HARNEXUS_CALL_SOCKET", path)]),
          which=no_which,
        )
        body(host, lines)
      },
    )
  })
}

///|
async fn resolve_review_project(host : Host) -> String {
  (host.review_project)("w1") catch {
    @failure.TaskFailed(message) => "failed: \{message}"
  }
}

///|
/// Runs `body` with a home whose review-home folder exists.
async fn with_home(name : String, body : async (String) -> Unit) -> Unit {
  let home = @testkit.scratch(name)
  let review_home = "\{home}/review-home"
  @store.prepare_directory(review_home) catch {
    failed => abort(failed.user_message())
  }

  errdefer @async.protect_from_cancel(() => @testkit.remove_tree(home))
  body(home)
  @testkit.remove_tree(home)
}

///|
fn env_with_home(pairs : Array[(String, String)]) -> @environment.Env {
  @apptestkit.env_of([("HOME", "/h"), ..pairs])
}

///|
fn no_which(_ : String) -> String? {
  None
}
