///|
test "a scope gap leaves its sibling's simultaneous failed and pending checks visible" {
  let tasks : Json = { "team": {}, "team:42": {} }
  let targets : Json = {
    "launch:team:42:w": {
      "turn": "inProgress",
      "issues": ["crew_pending", "binding_unconfirmed"],
    },
    "pr:team:42:url": {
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
      ("pr:team:42:url", "ci_failed:url:h"),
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
  let finding = ("pr:a:url", "review_unresolved:url:thread:1")
  let result = board({ "a": {} }, None, [finding, finding], [
    ("pr:a:url", "review_unresolved:url:thread:2"),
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
    @jsonio.field(parts[1], "refs") == [{ "pr": "url", "thread": "thread:2" }],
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
      (Json::string("a"), "old", Json::boolean(false)),
      (Json::string("a"), "", Json::boolean(false)),
      (Json::null(), "old", Json::boolean(true)),
      (Json::null(), "", Json::null()),
    ] {
    let targets : Json = {
      "review:t:r": request(pr, 2),
      "pr:t:a": { "pr": { "head": "new", "reviews": [] } },
      "pr:t:b": { "pr": { "head": other, "reviews": [] } },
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
    assert_true(
      array(@jsonio.field(evidence[1], "independentReviews")).is_empty() ==
      (pr == "a"),
    )
    assert_true(
      (@jsonio.field(gaps[0], "reason") == "version_changed") == (pr == "a"),
    )
  }
}

///|
test "reviews stay with the session and round that returned them" {
  let targets : Json = {
    "review:t:z": request("a", 2),
    "review:t:a": request("b", 1),
    "pr:t:a": {},
    "pr:t:b": {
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
    gaps[0] ==
    {
      "scope": "independent_review",
      "task": "t",
      "reviewed": "old",
      "pr": "a",
      "reason": "version_unknown",
    },
  )
  assert_true(@jsonio.field(gaps[1], "scope") == "review_material")
  assert_true(@jsonio.field(gaps[2], "reason") == "dismissed")
  assert_true(
    @jsonio.field(gaps[3], "topics") ==
    ["prerequisite", "protection", "spillover"],
  )
}

///|
test "finished tasks retain follow-up until separately accepted" {
  let targets : Json = {
    "review:t:r": {
      "version": { "head": "h" },
      "request": {
        "pr": "url",
        "conditions": [
          { "when": "after_merge", "owner": "worker", "accepted": false },
          { "when": "after_merge", "owner": "owner", "accepted": true },
        ],
      },
    },
  }
  let result = board({ "t": { "acknowledged": true } }, Some(targets), [], [])
  let rows = array(@jsonio.field(result, "rows"))

  assert_true(@jsonio.field(result, "tasks") == { "t": "finished" })
  assert_true(@jsonio.field(rows[0], "step") == "completion")
  assert_true(
    @jsonio.field(rows[1], "status") == "accepted" &&
    @jsonio.field(rows[1], "actor") == "none",
  )
  assert_true(
    @jsonio.field(rows[2], "step") == "follow_up" &&
    @jsonio.field(rows[2], "actor") == "worker",
  )
  assert_true(@jsonio.field(result, "gaps") == [])
}
