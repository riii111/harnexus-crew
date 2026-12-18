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
async test "the parent's view ties each review to the return of its own request" {
  let root = "\{@testkit.temp_base()}/crew-status-\{@store.new_uuid()}"
  let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
  let asked : Array[String] = []
  let receipts : Array[Json] = []

  for task in ["one", "two"] {
    let worker = "worker-\{task}"
    let return_event = @workflow.review_return_event_id(
      parent="parent",
      generation="generation",
      task~,
      worker~,
      round=1,
      base="base",
      head="head",
    )
    let launch = @store.state_directory(
      env.state_root(),
      "launch",
      "project\n\{task}",
    )
    @store.save_json(
      "\{launch}/state.json",
      {
        "parentThreadId": "parent",
        "autonomyGeneration": "generation",
        "threadId": Json::string(worker),
        "request": { "taskId": Json::string(task) },
      },
      exclusive=false,
    ) catch {
      _ => abort("save failed")
    }
    let review = @store.state_directory(env.state_root(), "review", task)
    @store.save_json(
      "\{review}/state.json",
      {
        "reviewer": Json::string("reviewer-\{task}"),
        "parentThreadId": "parent",
        "autonomyGeneration": "generation",
        "autonomyEventId": Json::string("crew-review-\{task}"),
        "autonomyReturnEventId": Json::string(return_event),
        "autonomyReturnRound": 1,
        "candidate": {
          "taskId": Json::string(task),
          "projectId": "project",
          "workerChatId": Json::string(worker),
          "base": "base",
          "head": "head",
        },
      },
      exclusive=false,
    ) catch {
      _ => abort("save failed")
    }
    receipts.push({
      "generation": "generation",
      "eventId": Json::string("crew-review-\{task}"),
      "caller": Json::string(worker),
      "kind": "delegate",
      "outcome": "done",
    })

    if task == "one" {
      receipts.push({
        "generation": "generation",
        "eventId": Json::string(return_event),
        "caller": "reviewer-one",
        "kind": "event",
        "outcome": "done",
      })
    }
  }

  let shown = autonomy_state_in(env, "parent", "generation", parent => {
    asked.push(parent)
    Some(Json::array(receipts))
  }) catch {
    _ => abort("state failed")
  }

  guard shown is Object({ "sessions": Array(sessions), .. }) else {
    abort("missing sessions")
  }
  let statuses : Map[String, Json] = Map([])

  for session in sessions {
    guard session is Object(fields) else { abort("invalid session") }

    match fields.get("returnDelivery") {
      Some(Object({ "status": status, .. })) =>
        statuses[fields.get("taskId").unwrap().stringify()] = status
      Some(_) => abort("invalid return delivery")
      None => assert_eq(fields.get("kind"), Some("launch"))
    }
  }

  assert_eq(statuses, { "\"one\"": "processed", "\"two\"": "no_record" })
  assert_eq(asked, ["parent"])
  @testkit.remove_tree(root)
}
