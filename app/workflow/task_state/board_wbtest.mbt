///|
test "a scope gap leaves its sibling's simultaneous failed and pending checks visible" {
  let tasks : Json = { "team": {}, "team:42": {} }
  let targets : Json = {
    "launch:team:42:w": {
      "turn": "inProgress",
      "issues": ["crew_pending", "binding_unconfirmed"],
    },
    "pr:team:42:https://github.com/a/b/pull/1": {
      "pr": {
        "head": "h",
        "checks": { "required": 3, "pending": 2, "failed": 1 },
      },
    },
  }
  let result = board(
    tasks,
    Some(targets),
    [
      ("scope:team", "worker_mismatch"),
      ("launch:team:42:w", "crew_pending"),
      ("launch:team:42:w", "binding_unconfirmed"),
      (
        "pr:team:42:https://github.com/a/b/pull/1", "ci_failed:https://github.com/a/b/pull/1:h",
      ),
    ],
    [],
  )
  let rows = array(@jsonio.field(result, "rows"))

  assert_true(
    @jsonio.field(result, "tasks") ==
    { "team": "unknown", "team:42": "working" },
  )
  assert_true(
    array(@jsonio.field(result, "gaps"))[0] ==
    { "scope": "targets", "task": "team", "reason": "worker_mismatch" },
  )
  assert_eq(rows.length(), 4)
  assert_true(@jsonio.field(rows[0], "task") == "team")
  assert_true(
    @jsonio.field(rows[1], "status") == "mixed" &&
    @jsonio.field(rows[1], "count") == 2,
  )
  assert_true(
    @jsonio.field(rows[2], "actor") == "ci" &&
    @jsonio.field(rows[2], "count") == 2,
  )
  assert_true(
    @jsonio.field(rows[3], "actor") == "worker" &&
    @jsonio.field(rows[3], "count") == 1,
  )
}

///|
test "a carried reference has unknown count without losing a distinct current thread" {
  let finding = (
    "pr:a:https://github.com/a/b/pull/1", "review_unresolved:https://github.com/a/b/pull/1:thread:1",
  )
  let result = board({ "a": {} }, None, [finding, finding], [
    (
      "pr:a:https://github.com/a/b/pull/1", "review_unresolved:https://github.com/a/b/pull/1:thread:2",
    ),
  ])
  let row = array(@jsonio.field(result, "rows"))[0]
  let parts = array(@jsonio.field(row, "breakdown"))

  assert_true(@jsonio.field(row, "count") is Null)
  assert_true(@jsonio.field(parts[0], "count") == 1)
  assert_true(
    @jsonio.field(parts[1], "count") is Null &&
    @jsonio.field(parts[1], "carried") is True,
  )
  assert_true(
    @jsonio.field(parts[1], "refs") ==
    [{ "pr": "https://github.com/a/b/pull/1", "thread": "thread:2" }],
  )
}

///|
fn request(pr : Json, round : Int32) -> Json {
  {
    "turn": "completed",
    "version": { "head": "old", "base": "base" },
    "review": { "return": "processed", "basis": "automatic" },
    "request": {
      "pr": pr,
      "round": round,
      "unreadableDocuments": ["missing"],
      "topics": { "rollout": { "status": "applies" } },
      "conditions": [
        {
          "id": "check",
          "when": "before_merge",
          "owner": "owner",
          "accepted": false,
        },
      ],
    },
  }
}

///|
test "another PR holding the old head cannot satisfy the named request" {
  for
    (pr, other, current) in [
      (
        Json::string("https://github.com/a/b/pull/1"),
        "old",
        Json::boolean(false),
      ),
      (Json::string("https://github.com/a/b/pull/1"), "", Json::boolean(false)),
      (Json::null(), "old", Json::boolean(true)),
      (Json::null(), "", Json::null()),
    ] {
    let targets : Json = {
      "review:t:r": request(pr, 2),
      "pr:t:https://github.com/a/b/pull/1": {
        "pr": { "head": "new", "reviews": [] },
      },
      "pr:t:https://github.com/a/b/pull/2": {
        "pr": { "head": other, "reviews": [] },
      },
    }
    let result = board({ "t": {} }, Some(targets), [], [])
    let rows = array(@jsonio.field(result, "rows"))
    let part = array(@jsonio.field(rows[1], "breakdown"))[0]
    let evidence = array(@jsonio.field(result, "evidence"))
    let review = array(@jsonio.field(evidence[0], "independentReviews"))[0]
    let gaps = array(@jsonio.field(result, "gaps"))
    assert_true(
      @jsonio.field(array(@jsonio.field(part, "refs"))[0], "current") == current,
    )
    assert_true(
      @jsonio.field(review, "round") == 2 &&
      @jsonio.field(review, "matchesHead") is False,
    )
    assert_true(
      @jsonio.field(review, "returnConfirmed") is True &&
      @jsonio.field(review, "verdict") == "not_recorded",
    )
    let on_other = array(@jsonio.field(evidence[1], "independentReviews"))
    let changed = gaps.any(g => g is { "reason": "version_changed", .. })

    if pr is Null {
      assert_false(on_other.is_empty())
      assert_false(changed)
    } else {
      assert_true(on_other.is_empty())
      assert_true(changed)
    }
  }
}

///|
test "reviews stay with the session and round that returned them" {
  let targets : Json = {
    "review:t:z": request("https://github.com/a/b/pull/1", 2),
    "review:t:a": request("https://github.com/a/b/pull/2", 1),
    "pr:t:https://github.com/a/b/pull/1": {},
    "pr:t:https://github.com/a/b/pull/2": {
      "pr": {
        "head": "old",
        "reviews": [{ "status": "dismissed", "author": "x", "commit": "old" }],
      },
    },
  }
  let result = board({ "t": {} }, Some(targets), [], [])
  let evidence = array(@jsonio.field(result, "evidence"))
  let a = array(@jsonio.field(evidence[0], "independentReviews"))[0]
  let b = array(@jsonio.field(evidence[1], "independentReviews"))[0]
  let gaps = array(@jsonio.field(result, "gaps"))

  assert_true(
    @jsonio.field(a, "session") == "review:t:z" &&
    @jsonio.field(a, "round") == 2 &&
    @jsonio.field(a, "matchesHead") is Null,
  )
  assert_true(
    @jsonio.field(b, "session") == "review:t:a" &&
    @jsonio.field(b, "round") == 1 &&
    @jsonio.field(b, "matchesHead") is True,
  )
  assert_true(
    gaps.contains({
      "scope": "independent_review",
      "task": "t",
      "reviewed": "old",
      "pr": "https://github.com/a/b/pull/1",
      "reason": "version_unknown",
    }),
  )
  assert_true(gaps.any(g => g is { "scope": "review_material", .. }))
  assert_true(gaps.any(g => g is { "reason": "dismissed", .. }))
  assert_true(
    gaps.any(g => {
      g is { "topics": ["prerequisite", "protection", "spillover"], .. }
    }),
  )
}

///|
test "finished tasks retain follow-up until separately accepted" {
  let targets : Json = {
    "review:t:r": {
      "version": { "head": "h" },
      "request": {
        "pr": "https://github.com/a/b/pull/1",
        "conditions": [
          { "when": "before_merge", "owner": "owner", "accepted": true },
          { "when": "after_merge", "owner": "worker", "accepted": false },
          { "when": "after_merge", "owner": "owner", "accepted": true },
        ],
      },
    },
  }
  let result = board({ "t": { "acknowledged": true } }, Some(targets), [], [])
  let rows = array(@jsonio.field(result, "rows"))

  assert_true(@jsonio.field(result, "tasks") == { "t": "finished" })
  assert_true(
    rows[0]
    is { "step": "merge_condition", "status": "accepted", "actor": "none", .. },
  )
  assert_true(@jsonio.field(rows[1], "step") == "completion")
  assert_true(
    @jsonio.field(rows[2], "status") == "accepted" &&
    @jsonio.field(rows[2], "actor") == "none",
  )
  assert_true(
    @jsonio.field(rows[3], "step") == "follow_up" &&
    @jsonio.field(rows[3], "actor") == "worker",
  )
  assert_true(@jsonio.field(result, "gaps") == [])
}

///|
test "a shorter registered task cannot inherit a carried PR or session" {
  let result = board({ "team": {} }, None, [], [
    (
      "pr:team:42:https://github.com/a/b/pull/1", "ci_failed:https://github.com/a/b/pull/1:head",
    ),
    ("launch:team:42:w", "interrupted"),
  ])
  let rows = array(@jsonio.field(result, "rows"))

  assert_eq(@jsonio.field(result, "tasks"), {
    "team": "unknown",
    "team:42": "unknown",
  })
  assert_eq(rows.length(), 2)
  assert_true(rows.all(row => @jsonio.field(row, "task") == "team:42"))
}

///|
test "a completed review without a return record still needs confirmation" {
  let review : Json = {
    "turn": "completed",
    "version": { "head": "h", "base": "b" },
    "review": { "basis": null, "return": "no_record" },
  }
  let result = board({ "t": {} }, Some({ "review:t:r": review }), [], [])
  let row = array(@jsonio.field(result, "rows"))[0]

  assert_eq(@jsonio.field(row, "step"), "review_return")
  assert_eq(@jsonio.field(row, "status"), "unconfirmed")
  assert_eq(@jsonio.field(row, "actor"), "orchestrator")
}

///|
test "findings route the next action to the right participant" {
  let pr = "pr:t:https://github.com/a/b/pull/1"
  for
    (key, reason, step, status, actor) in [
      ("launch:t:w", "failed", "implementation", "failed", "orchestrator"),
      (
        "launch:t:w", "unavailable", "implementation", "unobservable", "orchestrator",
      ),
      ("review:t:r", "stalled", "independent_review", "stalled", "orchestrator"),
      ("review:t:r", "failed", "independent_review", "failed", "orchestrator"),
      (
        "review:t:r", "interrupted", "independent_review", "interrupted", "orchestrator",
      ),
      (
        "review:t:r", "unavailable", "independent_review", "unobservable", "orchestrator",
      ),
      (pr, "pr_conflict", "conflict", "conflicting", "worker"),
      (pr, "ci_unknown", "ci", "required_unknown", "orchestrator"),
      (pr, "pr_merged", "completion", "report_unconfirmed", "orchestrator"),
      (pr, "pr_closed", "completion", "report_unconfirmed", "orchestrator"),
      (pr, "pr_unavailable", "pr", "unobservable", "orchestrator"),
    ] {
    let result = board({ "t": {} }, None, [(key, reason)], [])
    let row = array(@jsonio.field(result, "rows"))[0]
    assert_eq(
      ["step", "status", "actor"].map(field => text(@jsonio.field(row, field))),
      [step, status, actor],
    )
  }
}
