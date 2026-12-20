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
async fn with_review_projects(
  name : String,
  body : async (@environment.Env, Array[String]) -> Unit,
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
        let host = @apptestkit.env_of([
          ("HOME", home),
          ("HARNEXUS_CALL_SOCKET", path),
        ])
        body(host, lines)
      },
    )
  })
}

///|
async fn resolve_review_project(host : @environment.Env) -> String {
  find_codex_review_project(host, "w1") catch {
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
