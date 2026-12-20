///|
async test "autonomy state filters parent and generation and excludes prompts" {
  let root = "\{@testkit.temp_base()}/crew-status-\{@store.new_uuid()}"
  let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
  let directory = @store.state_directory(env.state_root(), "launch", "a")
  let state = Json::object({
    "parentThreadId": Json::string("parent"),
    "autonomyGeneration": Json::string("generation"),
    "autonomyBound": Json::boolean(false),
    "threadId": Json::string("child"),
    "request": Json::object({ "taskId": Json::string("task") }),
    "sent": Json::object({ "prompt": Json::string("private prompt") }),
  })
  @store.save_json("\{directory}/state.json", state, exclusive=false) catch {
    _ => abort("save failed")
  }
  let shown = autonomy_state_in(env, "parent", "generation", _ => None) catch {
    _ => abort("state failed")
  }
  let text = shown.stringify()

  assert_true(text.contains("child"))
  assert_true(text.contains("unbound"))
  assert_false(text.contains("private prompt"))
  let other = autonomy_state_in(env, "parent", "other", _ => None) catch {
    _ => abort("state failed")
  }

  assert_false(other.stringify().contains("child"))
  let refused_dir = @store.state_directory(env.state_root(), "review", "b")
  let refused = Json::object({
    "parentThreadId": Json::string("parent"),
    "autonomyGeneration": Json::string("generation"),
    "status": Json::string("refused"),
    "threadId": Json::string("refused-reviewer"),
    "reason": Json::string("directory_unknown"),
    "candidate": Json::object({ "taskId": Json::string("review-task") }),
  })
  @store.save_json(
    "\{refused_dir}/history.json",
    Json::array([refused]),
    exclusive=false,
  ) catch {
    _ => abort("save failed")
  }
  let archived = autonomy_state_in(env, "parent", "generation", _ => None) catch {
    _ => abort("state failed")
  }

  assert_true(archived.stringify().contains("refusal_archived"))
  assert_true(archived.stringify().contains("refused_request"))
  assert_true(archived.stringify().contains("directory_unknown"))
  assert_true(
    archived.stringify().contains("does not permit an automatic retry"),
  )
  let review_dir = @store.state_directory(env.state_root(), "review", "c")
  let review = Json::object({
    "parentThreadId": Json::string("parent"),
    "autonomyGeneration": Json::string("generation"),
    "autonomyBound": Json::boolean(false),
    "reviewer": Json::string("unbound-reviewer"),
  })
  @store.save_json("\{review_dir}/state.json", review, exclusive=false) catch {
    _ => abort("save failed")
  }
  let with_review = autonomy_state_in(env, "parent", "generation", _ => None) catch {
    _ => abort("state failed")
  }

  assert_true(with_review.stringify().contains("unbound-reviewer"))
  assert_true(with_review.stringify().contains("The creation was unbound"))
  @testkit.remove_tree(root)
}

///|
async test "a pending successful creation exposes binding while prohibiting resend" {
  let root = "\{@testkit.temp_base()}/crew-status-\{@store.new_uuid()}"
  let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
  let directory = @store.state_directory(env.state_root(), "review", "pending")
  let pending = Json::object({
    "parentThreadId": Json::string("parent"),
    "autonomyGeneration": Json::string("generation"),
    "tool": Json::string("create_thread"),
    "status": Json::string("unknown"),
    "answer": Json::object({
      "outcome": Json::string("done"),
      "bound": Json::boolean(false),
    }),
  })
  @store.save_json("\{directory}/pending.json", pending, exclusive=false) catch {
    _ => abort("save failed")
  }
  let shown = autonomy_state_in(env, "parent", "generation", _ => None) catch {
    _ => abort("state failed")
  }
  guard shown is Object(fields) &&
    fields.get("sessions") is Some(Array(sessions)) &&
    sessions.length() == 1 &&
    sessions[0] is Object(session) else {
    abort("missing session")
  }

  assert_eq(session.get("autonomyBound"), Some(Json::boolean(false)))
  assert_eq(session.get("pending"), Some(Json::string("unknown")))
  assert_true(
    session.get("next").unwrap().stringify().contains("Do not resend"),
  )
  @testkit.remove_tree(root)
}

///|
async test "legacy creation binding remains visible to the parent" {
  for bound in [Json::boolean(true), Json::boolean(false)] {
    let root = "\{@testkit.temp_base()}/crew-status-\{@store.new_uuid()}"
    let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
    let directory = @store.state_directory(env.state_root(), "launch", "legacy")
    let state = Json::object({
      "parentThreadId": Json::string("parent"),
      "autonomyGeneration": Json::string("generation"),
      "threadId": Json::string("child"),
      "sent": Json::object({
        "tool": Json::string("create_thread"),
        "answer": Json::object({
          "outcome": Json::string("done"),
          "bound": bound,
        }),
      }),
    })
    @store.save_json("\{directory}/state.json", state, exclusive=false) catch {
      _ => abort("save failed")
    }
    let shown = autonomy_state_in(env, "parent", "generation", _ => None) catch {
      _ => abort("state failed")
    }
    guard shown is Object(fields) &&
      fields.get("sessions") is Some(Array(sessions)) &&
      sessions.length() == 1 &&
      sessions[0] is Object(session) else {
      abort("missing session")
    }
    assert_eq(session.get("autonomyBound"), Some(bound))
    @testkit.remove_tree(root)
  }
}

///|
async test "a pending refusal from another generation warns without replacing confirmed state" {
  let root = "\{@testkit.temp_base()}/crew-status-\{@store.new_uuid()}"
  let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
  let directory = @store.state_directory(env.state_root(), "launch", "conflict")
  let state : Json = {
    "parentThreadId": "parent",
    "autonomyGeneration": "current",
    "threadId": "confirmed",
    "autonomyBound": true,
  }
  let pending : Json = {
    "parentThreadId": "parent",
    "autonomyGeneration": "old",
    "threadId": "refused-child",
    "status": "refused",
  }
  @store.save_json("\{directory}/state.json", state, exclusive=false) catch {
    _ => abort("save failed")
  }
  @store.save_json("\{directory}/pending.json", pending, exclusive=false) catch {
    _ => abort("save failed")
  }
  for
    (generation, thread, bound) in [
      ("current", "confirmed", Json::boolean(true)),
      ("old", "refused-child", Json::null()),
    ] {
    let shown = autonomy_state_in(env, "parent", generation, _ => None) catch {
      _ => abort("state failed")
    }
    guard shown is Object({ "sessions": Array([Object(session)]), .. }) else {
      abort("expected one session")
    }
    assert_eq(session.get("threadId"), Some(Json::string(thread)))
    assert_eq(session.get("autonomyBound"), Some(bound))
    assert_true(
      session.get("next").unwrap().stringify().contains("Records disagree"),
    )
  }
  @testkit.remove_tree(root)
}
