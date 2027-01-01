///|
test "research requires the assigned worker result and the parent's matching assessment" {
  let result : Json = { "conclusion": "A", "evidence": ["comparison"] }
  let parent : Json = {
    "goal": "Choose",
    "target": "research",
    "researchAssessment": {
      "goal": "Choose",
      "result": result,
      "verdict": "confirmed",
      "reason": "matches goal",
    },
  }
  let progress : Json = { "complete": true, "researchResult": result }

  assert_true(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", []),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, []),
      "verified",
    )
    is True,
  )
  let negative : Json = {
    "goal": "Choose",
    "target": "research",
    "researchAssessment": {
      "goal": "Choose",
      "result": result,
      "verdict": "unconfirmed",
      "reason": "comparison incomplete",
    },
  }
  let assessment = report_goal_assessment(negative, progress, "worker", [])

  assert_true(
    assessment
    is {
      "verified": False,
      "reason": "親が調査結果を未確認と評価しました",
      "evidence": {
        "assessment": { "reason": "comparison incomplete", .. },
        ..
      },
      ..
    },
  )
  let missing = report_goal_assessment(
    { "goal": "Choose", "target": "research" },
    progress,
    "worker",
    [],
  )

  assert_true(
    missing
    is { "verified": False, "reason": "親の評価がありません", .. },
  )
  let changed : Json = {
    "complete": true,
    "researchResult": { "conclusion": "B", "evidence": ["comparison"] },
  }

  assert_true(
    report_goal_assessment(parent, changed, "worker", [])
    is {
      "verified": False,
      "reason": "親の評価と現在の目標または調査結果が一致しません",
      ..
    },
  )
  let other_goal : Json = {
    "goal": "Other",
    "target": "research",
    "researchAssessment": @jsonio.field(parent, "researchAssessment"),
  }

  assert_false(
    @jsonio.field(
      report_goal_assessment(other_goal, progress, "worker", []),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment({ "target": "research" }, progress, "worker", []),
      "verified",
    )
    is True,
  )
}

///|
async test "saved research exposes the result and preserves parent assessment ownership" {
  let result : Json = { "conclusion": "A", "evidence": ["comparison"] }
  guard test_report_progress() is Object(base) else { abort("fixture") }
  let worker = base.copy()
  worker["researchResult"] = result
  let progress = Json::object(worker.copy())
  let parent : Json = {
    "title": "Research",
    "goal": "Choose",
    "target": "research",
    "expectedPullRequests": [],
    "researchAssessment": {
      "goal": "Choose",
      "result": result,
      "verdict": "confirmed",
      "reason": "compared",
    },
  }

  assert_true(report_progress_fields(progress, ["a/b"]))
  worker["researchAssessment"] = @jsonio.field(parent, "researchAssessment")

  assert_false(report_progress_fields(Json::object(worker), ["a/b"]))
  let record : Json = {
    "taskId": "T",
    "workerThreadId": "w",
    "revision": 2,
    "updatedAt": "2026-12-23T01:00:00Z",
    "parentPayload": parent,
    "workerPayload": progress,
  }
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pendingPath": "pending",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
  let raw : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "implementation" },
    },
  }
  let report = work_reports_in(
    Some("p"),
    Some("g"),
    Some("T"),
    (_, _) => report_registration(),
    (_, _) => sessions,
    () => raw,
    _ => @failure.fail("unexpected review"),
    load_reports=(_, _) => Some([record]),
  )

  assert_true(
    report
    is {
      "tasks": [
        { "researchResult": actual, "completion": { "verified": True, .. }, .. },
      ],
      ..
    } &&
    actual == result,
  )
}

///|
test "implementation requires the parent target, worker commit and observed required CI on the same PR head" {
  let url = "https://github.com/a/b/pull/1"
  let sha = "0123456789abcdef0123456789abcdef01234567"
  let parent : Json = {
    "target": "implementation",
    "implementationTarget": {
      "repository": "a/b",
      "head": Json::string(sha),
      "pr": Json::string(url),
    },
  }
  let progress : Json = {
    "complete": true,
    "implementation": { "repository": "A/B", "head": Json::string(sha) },
    "pullRequests": [Json::string(url)],
    "heads": Json::object(Map::from_array([(url, Json::string(sha))])),
  }
  let item : Json = {
    "url": Json::string(url),
    "fixedChecks": {
      "schemaVersion": 1,
      "data": {
        "head": Json::string(sha),
        "status": "passed",
        "requiredStatus": "confirmed",
        "checks": [{ "state": "SUCCESS" }],
      },
    },
    "observation": {
      "pr": {
        "head": Json::string(sha),
        "checks": { "required": 1, "passed": 1, "pending": 0, "failed": 0 },
      },
    },
  }

  assert_true(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", [item]),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", []),
      "verified",
    )
    is True,
  )

  for checks in [[], [{ "state": "SKIPPED" }], [{ "state": "FAILURE" }]] {
    let bad : Json = {
      "url": Json::string(url),
      "observation": { "pr": { "head": Json::string(sha) } },
      "fixedChecks": {
        "schemaVersion": 1,
        "data": {
          "head": Json::string(sha),
          "status": "passed",
          "requiredStatus": "confirmed",
          "checks": checks,
        },
      },
    }
    assert_false(
      @jsonio.field(
        report_goal_assessment(parent, progress, "worker", [bad]),
        "verified",
      )
      is True,
    )
  }

  guard item is Object(item_fields) else { abort("fixture") }
  let wrong_observation = item_fields.copy()
  wrong_observation["observation"] = {
    "pr": { "head": "1111111111111111111111111111111111111111" },
  }

  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", [
        Json::object(wrong_observation),
      ]),
      "verified",
    )
    is True,
  )
  let wrong_checks = item_fields.copy()
  wrong_checks["fixedChecks"] = {
    "schemaVersion": 1,
    "data": {
      "head": "1111111111111111111111111111111111111111",
      "status": "passed",
      "requiredStatus": "confirmed",
      "checks": [{ "state": "SUCCESS" }],
    },
  }

  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", [
        Json::object(wrong_checks),
      ]),
      "verified",
    )
    is True,
  )
  guard progress is Object(progress_fields) else { abort("fixture") }
  let different = progress_fields.copy()
  different["implementation"] = {
    "repository": "a/b",
    "head": "1111111111111111111111111111111111111111",
  }
  let mismatch = report_goal_assessment(
    parent,
    Json::object(different),
    "worker",
    [item],
  )

  assert_true(
    mismatch
    is {
      "verified": False,
      "reason": "親の指定と担当が報告したリポジトリまたはコミットが一致しません",
      "evidence": {
        "reported": { "head": "1111111111111111111111111111111111111111", .. },
        ..
      },
      ..
    },
  )
  let without_pr : Json = {
    "target": "implementation",
    "implementationTarget": { "repository": "a/b", "head": Json::string(sha) },
  }

  assert_true(
    report_goal_assessment(without_pr, progress, "worker", [])
    is {
      "verified": False,
      "reason": "指定コミットに結び付く検証結果がありません",
      ..
    },
  )
  assert_false(
    report_implementation(
      {
        "repository": "outside/repo",
        "head": Json::string(sha),
        "pr": Json::string(url),
      },
      ["a/b"],
      true,
    ),
  )
}

///|
async test "report collection queries checks for the parent fixed commit and fails closed" {
  let url = "https://github.com/a/b/pull/1"
  let sha = "0123456789abcdef0123456789abcdef01234567"
  let heads = Json::object(Map::from_array([(url, Json::string(sha))]))
  guard test_report_progress() is Object(base) else { abort("fixture") }
  let progress = base.copy()
  progress["implementation"] = {
    "repository": "a/b",
    "head": Json::string(sha),
  }
  progress["pullRequests"] = [Json::string(url)]
  progress["heads"] = heads
  let parent : Json = {
    "title": "Task",
    "goal": "Implement",
    "target": "implementation",
    "expectedPullRequests": [],
    "implementationTarget": {
      "repository": "a/b",
      "head": Json::string(sha),
      "pr": Json::string(url),
    },
  }
  let record : Json = {
    "taskId": "T",
    "workerThreadId": "w",
    "revision": 2,
    "updatedAt": "2026-12-23T01:00:00Z",
    "parentPayload": parent,
    "workerPayload": Json::object(progress),
  }
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pendingPath": "pending",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
  let raw : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "implementation" },
    },
  }

  for available in [true, false] {
    let mut fixed_queries = 0
    let report = work_reports_in(
      Some("p"),
      Some("g"),
      Some("T"),
      (argv, _) => {
        match argv {
          ["harnexus", "autonomy", "status", "p"] => report_registration()
          ["gh-loupe", "pr", "overview", _] =>
            {
              "schemaVersion": 1,
              "data": {
                "pullRequest": {
                  "url": Json::string(url),
                  "state": "OPEN",
                  "headRefOid": Json::string(sha),
                  "mergeStateStatus": "CLEAN",
                  "isDraft": true,
                },
                "checks": {
                  "required": 1,
                  "passed": 1,
                  "pending": 0,
                  "failed": 0,
                  "all": { "total": 1, "passed": 1, "pending": 0, "failed": 0 },
                },
                "reviewThreads": { "unresolved": 0 },
              },
            }
          ["gh-loupe", "pr", "reviews", _] =>
            { "schemaVersion": 1, "data": { "reviews": [] } }
          [
            "gh-loupe",
            "pr",
            "checks",
            actual,
            "--required",
            "--wait",
            "--head",
            head,
            "--wait-timeout",
            "5",
          ] if actual == url && head == sha => {
            fixed_queries += 1

            if !available {
              @failure.fail("unavailable")
            }

            {
              "schemaVersion": 1,
              "data": {
                "head": Json::string(sha),
                "status": "passed",
                "requiredStatus": "confirmed",
                "checks": [{ "state": "SUCCESS" }],
              },
            }
          }
          _ => @failure.fail("unexpected query")
        }
      },
      (_, _) => sessions,
      () => raw,
      _ => @failure.fail("unexpected review"),
      load_reports=(_, _) => Some([record]),
    )
    assert_eq(fixed_queries, 1)
    guard report is { "tasks": [item], .. } else { abort("missing task") }
    assert_eq(
      @jsonio.field(@jsonio.field(item, "completion"), "verified"),
      Json::boolean(available),
    )
  }
}

///|
test "merge requires the complete parent and worker PR sets at the observed merged heads" {
  let url = "https://github.com/a/b/pull/1"
  let sha = "0123456789abcdef0123456789abcdef01234567"
  let heads = Json::object(Map::from_array([(url, Json::string(sha))]))
  let parent : Json = {
    "target": "merge",
    "expectedPullRequests": [Json::string(url)],
    "expectedHeads": heads,
  }
  let progress : Json = {
    "complete": true,
    "blocker": "",
    "questions": [],
    "nextActor": "none",
    "pullRequests": [Json::string(url)],
    "heads": heads,
  }
  let item : Json = {
    "url": Json::string(url),
    "observation": { "pr": { "state": "MERGED", "head": Json::string(sha) } },
  }

  assert_true(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, [item]),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, []),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, [item, item]),
      "verified",
    )
    is True,
  )
  let open : Json = {
    "url": Json::string(url),
    "observation": { "pr": { "state": "OPEN", "head": Json::string(sha) } },
  }

  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, [open]),
      "verified",
    )
    is True,
  )
  let changed : Json = {
    "url": Json::string(url),
    "observation": {
      "pr": {
        "state": "MERGED",
        "head": "1111111111111111111111111111111111111111",
      },
    },
  }

  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, [changed]),
      "verified",
    )
    is True,
  )
  assert_false(
    report_heads_match(
      Json::object(
        Map::from_array([
          (url, Json::string(sha)),
          ("https://github.com/A/B/pull/1", Json::string(sha)),
        ]),
      ),
      [Json::string(url), "https://github.com/a/b/pull/2"],
    ),
  )
}

///|
test "finished worker handoff verifies only a clear merge at the declared head" {
  let url = "https://github.com/a/b/pull/1"
  let sha = "0123456789abcdef0123456789abcdef01234567"
  let heads = Json::object(Map::from_array([(url, Json::string(sha))]))
  let parent : Json = {
    "target": "merge",
    "expectedPullRequests": [Json::string(url)],
    "expectedHeads": heads,
  }
  let progress : Json = {
    "complete": false,
    "workerFinished": true,
    "blocker": "",
    "questions": [],
    "nextActor": "coordinator",
    "pullRequests": [Json::string(url)],
    "heads": heads,
  }
  let merged : Json = {
    "url": Json::string(url),
    "observation": { "pr": { "state": "MERGED", "head": Json::string(sha) } },
  }
  assert_true(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", [merged]),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, null, [merged]),
      "verified",
    )
    is True,
  )
  assert_false(
    @jsonio.field(
      report_goal_assessment(parent, progress, "worker", []),
      "verified",
    )
    is True,
  )
  for
    (key, value) in [
      ("workerFinished", Json::null()),
      ("blocker", Json::string("on hold")),
      ("nextActor", Json::string("worker")),
      ("nextActor", Json::string("person")),
      ("questions", Json::array([Json::string("pending")])),
      ("heads", Json::object(Map([]))),
    ] {
    guard progress is Object(fields) else { abort("fixture") }
    let changed = fields.copy()
    changed[key] = value
    assert_false(
      @jsonio.field(
        report_goal_assessment(parent, Json::object(changed), "worker", [merged]),
        "verified",
      )
      is True,
    )
  }
}

///|
async test "report presents a finished handoff only after the observed merge" {
  let url = "https://github.com/a/b/pull/1"
  let sha = "0123456789abcdef0123456789abcdef01234567"
  let heads = Json::object(Map::from_array([(url, Json::string(sha))]))
  guard test_report_progress() is Object(base) else { abort("fixture") }
  let progress = base.copy()
  progress["complete"] = false
  progress["workerFinished"] = true
  progress["pullRequests"] = [Json::string(url)]
  progress["heads"] = heads
  let record : Json = {
    "taskId": "T",
    "workerThreadId": "w",
    "revision": 2,
    "updatedAt": "2026-12-23T01:00:00Z",
    "parentPayload": {
      "title": "Task",
      "goal": "Merge",
      "target": "merge",
      "expectedPullRequests": [Json::string(url)],
      "expectedHeads": heads,
    },
    "workerPayload": Json::object(progress),
  }
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pendingPath": "pending",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
  let raw : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "merge" },
    },
  }
  for state in ["OPEN", "MERGED"] {
    let report = work_reports_in(
      Some("p"),
      Some("g"),
      Some("T"),
      (argv, _) => {
        match argv {
          ["harnexus", "autonomy", "status", "p"] => report_registration()
          ["gh-loupe", "pr", "overview", _] =>
            {
              "schemaVersion": 1,
              "data": {
                "pullRequest": {
                  "url": Json::string(url),
                  "state": Json::string(state),
                  "headRefOid": Json::string(sha),
                  "mergeStateStatus": "CLEAN",
                  "isDraft": false,
                },
                "checks": {
                  "required": 1,
                  "passed": 1,
                  "pending": 0,
                  "failed": 0,
                  "all": { "total": 1, "passed": 1, "pending": 0, "failed": 0 },
                },
                "reviewThreads": { "unresolved": 0 },
              },
            }
          ["gh-loupe", "pr", "reviews", _] =>
            { "schemaVersion": 1, "data": { "reviews": [] } }
          _ => @failure.fail("unexpected query")
        }
      },
      (_, _) => sessions,
      () => raw,
      _ => @failure.fail("unexpected review"),
      load_reports=(_, _) => Some([record]),
    )
    guard report is { "tasks": [item], .. } else { abort("missing task") }
    assert_eq(
      @jsonio.field(@jsonio.field(item, "completion"), "verified"),
      Json::boolean(state == "MERGED"),
    )
    assert_eq(
      @jsonio.field(item, "nextActor"),
      Json::string(if state == "MERGED" { "none" } else { "coordinator" }),
    )
  }
}
