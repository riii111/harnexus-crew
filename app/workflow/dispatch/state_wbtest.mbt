///|
const NOW = "2026-12-18T08:00:00+09:00"

///|
priv struct Ledger {
  root : String
  path : String
  request : String
  memo : String
  env : @environment.Env
}

///|
async fn with_ledger(value : Json, test_case : async (Ledger) -> Unit) -> Unit {
  let root = @testkit.scratch("dispatch")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let path = "\{root}/items/item.yaml"
  let env = @environment.Env::new({
    "HOME": root,
    "PATH": @env.get_env_var("PATH").unwrap(),
  })
  @store.prepare_directory("\{root}/items")
  @store.write_atomic(path, value.stringify())
  test_case({
    root,
    path,
    env,
    request: "\{root}/requests/item.json",
    memo: "\{root}/decisions/item.md",
  })
}

///|
async fn Ledger::run(
  self : Ledger,
  op : String,
  facts : Json,
) -> Json raise @failure.TaskFailed {
  state(
    self.path,
    { "operation": Json(op), "now": Json(NOW), "facts": facts },
    self.env,
  )
}

///|
async fn Ledger::reject(self : Ledger, op : String, facts : Json) -> Unit {
  let before = @store.read_regular_text(self.path)
  let request = @store.read_text_if_exists(self.request)

  let failed = try {
    ignore(self.run(op, facts))
    false
  } catch {
    _ => true
  }

  assert_true(failed)
  assert_eq(@store.read_regular_text(self.path), before)
  assert_eq(@store.read_text_if_exists(self.request), request)
}

///|
async fn Ledger::read(self : Ledger) -> Json {
  parse(convert(self.env, @store.read_regular_text(self.path), yaml=false))
}

///|
fn running() -> Json {
  {
    "key": "manual:sample",
    "status": "running",
    "worker_thread": "t",
    "attempts": [],
  }
}

///|
fn launch_facts() -> Json {
  {
    "checks_passed": true,
    "autonomy_clear": true,
    "project_id": "project",
    "display_name": "Sample",
    "umbrella": "",
  }
}

///|
fn ready() -> Json {
  {
    "key": "manual:sample",
    "status": "ready",
    "attempts": [{ "result": "planned" }, { "result": "approved" }],
  }
}

///|
async test "reconciliation waits for discovery and preserves bytes on repeated observations" {
  with_ledger(running(), l => {
    l.reject("reconcile", { "issue": "open" })
    l.reject("reconcile", { "issue": "closed" })
    let facts : Json = {
      "issue": "open",
      "discovered_pr": "example",
      "pr": "open",
    }

    assert_eq(l.run("reconcile", facts), { "result": "changed" })
    assert_true(l.read() is { "status": "review_ready", "attempts": [_], .. })
    let before = @store.read_regular_text(l.path)

    assert_eq(l.run("reconcile", facts), { "result": "unchanged" })
    assert_eq(@store.read_regular_text(l.path), before)
    @store.write_atomic(l.path, running().stringify())
    ignore(
      l.run("reconcile", { "issue": "closed", "discovered_pr": "example" }),
    )

    assert_true(l.read() is { "status": "done", "pr": "example", .. })
  })
}

///|
async test "scheduled parent retains ownership after issue and PR observations" {
  with_ledger(running(), l => {
    let facts : Json = {
      "issue": "open",
      "discovered_pr": "",
      "pr": "none",
      "scheduled_parent_active": true,
      "turn": "question",
      "detail": "Question for the parent",
    }

    assert_eq(l.run("reconcile", facts), { "result": "unchanged" })
    fields(facts)["scheduled_parent_active"] = false

    assert_eq(l.run("reconcile", facts), { "result": "changed" })
    assert_true(l.read() is { "status": "needs_decision", .. })
    @store.write_atomic(l.path, running().stringify())
    fields(facts)["scheduled_parent_active"] = true
    fields(facts)["discovered_pr"] = "example"
    fields(facts)["pr"] = "open"

    assert_eq(l.run("reconcile", facts), { "result": "changed" })
    assert_true(l.read() is { "status": "review_ready", .. })
  })
}

///|
async test "pending launches and closed PRs require a decision until resumed" {
  let item = running()
  fields(item)["worker_thread"] = ""

  with_ledger(item, l => {
    ignore(
      l.run("reconcile", {
        "issue": "open",
        "pr": "none",
        "discovered_pr": "",
        "launch_state": "pending",
      }),
    )

    assert_true(
      l.read()
      is {
        "status": "needs_decision",
        "attempts": [
          { "note": "running→needs_decision: 起動結果不明", .. },
        ],
        ..
      },
    )
    @store.write_atomic(
      l.path,
      "status: needs_decision\npr: example\nworker_thread: t\n",
    )
    let facts : Json = { "issue": "open", "pr": "closed", "resumed": "no" }

    assert_eq(l.run("reconcile", facts), { "result": "unchanged" })
    fields(facts)["resumed"] = "yes"

    assert_eq(l.run("reconcile", facts), { "result": "changed" })
    assert_true(l.read() is { "status": "running", .. })
  })
}

///|
async test "handoff requires approval and records the PR before the memo" {
  let item : Json = {
    "key": "manual:sample",
    "status": "review_ready",
    "pr": "https://github.com/org/app/pull/4",
    "attempts": [
      { "result": "planned", "note": "launch 指定 引き継ぎ" },
      { "result": "approved" },
    ],
  }
  let facts = launch_facts()
  fields(facts)["handoff"] = true
  fields(facts)["starting_branch"] = "feature"

  with_ledger(item, l => {
    @store.prepare_directory(@path.dirname(l.memo))
    @store.write_atomic(l.memo, "sample")
    ignore(l.run("prepare_launch", facts))

    assert_eq(parse(@store.read_regular_text(l.request)), {
      "taskId": "manual/sample",
      "projectId": "project",
      "displayName": "Sample",
      "completionTarget": "draft_pr",
      "startingBranch": "feature",
      "documentRefs": ["https://github.com/org/app/pull/4", Json(l.memo)],
    })
    assert_true(
      l.read()
      is { "attempts": [_, _, { "result": "launch_requested", .. }], .. },
    )
    l.reject("prepare_launch", facts)
    array(fields(item)["attempts"]).push({
      "result": "status",
      "note": "ready→needs_decision: 判断",
    })
    @store.write_atomic(l.path, item.stringify())
    l.reject("prepare_launch", facts)
  })
}

///|
async test "a research stack keeps issue, umbrella, implementation PR and skill references in order" {
  let item : Json = {
    "key": "gh:org/issues#3",
    "status": "ready",
    "kind": "research",
    "implementation_repo": "org/app",
    "attempts": [
      { "result": "planned", "note": "launch 積み先=#12" },
      { "result": "approved" },
    ],
  }

  with_ledger(item, l => {
    @store.prepare_directory(@path.dirname(l.memo))
    @store.write_atomic(l.memo, "sample")
    @store.prepare_directory(@path.dirname(l.request))
    @store.write_atomic(l.request, "previous")
    let facts = launch_facts()
    fields(facts)["umbrella"] = "org/issues#1"
    fields(facts)["report"] = {
      "title": "Compare",
      "goal": "Choose an approach",
      "target": "research",
      "expectedPullRequests": [],
    }
    l.reject("prepare_launch", facts)
    fields(facts)["starting_branch"] = "topic"

    assert_eq(l.run("prepare_launch", facts), {
      "result": "prepared",
      "request": Json(l.request),
    })
    let skills = l.root + "/.codex/skills"

    assert_eq(parse(@store.read_regular_text(l.request)), {
      "taskId": "org/issues#3",
      "projectId": "project",
      "displayName": "Sample",
      "completionTarget": "implementation",
      "startingBranch": "topic",
      "stackPullRequest": "https://github.com/org/app/pull/12",
      "report": {
        "title": "Compare",
        "goal": "Choose an approach",
        "target": "research",
        "expectedPullRequests": [],
      },
      "documentRefs": [
        "https://github.com/org/issues/issues/3",
        "https://github.com/org/issues/issues/1",
        "https://github.com/org/app/pull/12",
        Json(l.memo),
        Json(skills + "/task-worker/references/research.md"),
      ],
    })
  })
}

///|
async test "only the matching launch without a worker may be denied, and silent approval prompts a question" {
  for silent in [false, true] {
    let item = ready()

    if silent {
      fields(item)["attempts"] = [
        { "result": "approved" },
        { "result": "approval_revoked" },
        { "result": "planned" },
        { "result": "approved", "note": "返事なし" },
      ]
    }

    with_ledger(item, l => {
      @store.prepare_directory(@path.dirname(l.memo))
      @store.write_atomic(l.memo, "sample")
      let facts = launch_facts()
      fields(facts)["autonomy_clear"] = false
      l.reject("prepare_launch", facts)
      ignore(l.run("prepare_launch", launch_facts()))
      let denial : Json = { "requested_at": Json(NOW) }
      l.reject("launch_denied", { "requested_at": "2026-12-18T06:00:00+09:00" })
      let launched = l.read()
      fields(launched)["worker_thread"] = "active"
      @store.write_atomic(l.path, launched.stringify())
      l.reject("launch_denied", denial)
      fields(launched)["worker_thread"] = ""
      @store.write_atomic(l.path, launched.stringify())
      ignore(l.run("launch_denied", denial))
      let held = l.read()

      assert_true(
        held
        is {
          "status": "needs_decision",
          "next_action": String(s),
          "attempts": [
            ..,
            { "result": "launch_requested", .. },
            { "result": "failed", .. },
            { "result": "status", .. },
          ],
          ..
        } &&
        s != "",
      )
      assert_eq(held is { "question": String(q), .. } && q != "", silent)
      assert_eq(l.run("approval", {}), {
        "result": { "unused_plan": false, "approved": false },
      })
      ignore(
        l.run("reconcile", {
          "issue": "none",
          "discovered_pr": "",
          "pr": "none",
          "launch_state": "absent",
        }),
      )
      l.reject("launch_denied", denial)

      assert_eq(l.read(), held)
    })
  }
}

///|
async test "delegation closes the plan and approval once" {
  with_ledger(ready(), l => {
    let facts : Json = { "delegated": true }
    ignore(l.run("exclude", facts))
    let first = l.read()

    assert_true(
      first
      is {
        "attempts": [
          { "result": "planned", .. },
          { "result": "approved", .. },
          { "result": "plan_cancelled", .. },
          { "result": "approval_revoked", .. },
        ],
        ..
      },
    )
    ignore(l.run("exclude", facts))

    assert_eq(l.read(), first)
  })
}

///|
async test "cancelled plans or revoked approvals cannot prepare a launch until replanned" {
  for result in ["plan_cancelled", "approval_revoked"] {
    let item = ready()
    array(fields(item)["attempts"]).push({ "result": Json(result) })

    with_ledger(item, l => {
      @store.prepare_directory(@path.dirname(l.request))
      @store.write_atomic(l.request, "existing request")
      @store.prepare_directory(@path.dirname(l.memo))
      @store.write_atomic(l.memo, "sample")
      l.reject("prepare_launch", launch_facts())
      let current = l.read()
      array(fields(current)["attempts"]).push({ "result": "planned" })
      array(fields(current)["attempts"]).push({ "result": "approved" })
      @store.write_atomic(l.path, current.stringify())

      assert_eq(l.run("prepare_launch", launch_facts()), {
        "result": "prepared",
        "request": Json(l.request),
      })
    })
  }
}

///|
async test "handoff includes unresolved blockers once and distinguishes unknown state" {
  with_ledger(running(), l => {
    let before = @store.read_regular_text(l.path)
    let facts : Json = {
      "request": "explicit",
      "current": "blocked",
      "included_today": false,
      "actor": "本人",
      "action": "確認",
    }

    assert_eq(l.run("handoff", facts), {
      "result": {
        "include": true,
        "uncertain": false,
        "actor": "本人",
        "action": "確認",
      },
    })
    let updates : Array[(String, Json)] = [
      ("current", "resolved"),
      ("current", "active"),
      ("request", "cancelled"),
      ("request", "automatic"),
      ("included_today", true),
    ]

    for (key, value) in updates {
      let copy = fields(facts).copy()
      copy[key] = value
      assert_eq(l.run("handoff", Json::object(copy)), {
        "result": { "include": false },
      })
    }

    fields(facts)["current"] = "unknown"

    assert_eq(l.run("handoff", facts), {
      "result": {
        "include": true,
        "uncertain": true,
        "actor": "本人",
        "action": "確認",
      },
    })

    for key in ["action", "included_today"] {
      let copy = fields(facts).copy()
      copy.remove(key)
      l.reject("handoff", Json::object(copy))
    }

    assert_eq(@store.read_regular_text(l.path), before)
  })
}
