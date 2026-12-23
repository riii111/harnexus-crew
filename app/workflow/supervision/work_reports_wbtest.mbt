///|
fn report_parents() -> Json {
  [
    {
      "threadId": "p",
      "generation": "g",
      "active": true,
      "repositories": ["a/b", "a/c"],
    },
  ]
}

///|
fn report_sessions() -> Json {
  {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w1",
        "statePath": "one",
        "pendingPath": "one-pending",
      },
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w2",
        "statePath": "two",
        "pendingPath": "two-pending",
      },
    ],
  }
}

///|
fn report_records() -> Json {
  {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "draft_pr" },
    },
    "two": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "merge" },
    },
  }
}

///|
async fn report_fixture(
  parents : Json,
  sessions : Json,
  records : Json,
  task~ : String? = None,
) -> Json raise @failure.TaskFailed {
  work_reports_in(
    Some("p"),
    Some("g"),
    task,
    None,
    (argv, _) => {
      if argv == ["harnexus", "autonomy", "list"] {
        parents
      } else {
        @failure.fail("unexpected query")
      }
    },
    (_, _) => sessions,
    () => records,
    _ => @failure.fail("unexpected review"),
  )
}

///|
async test "multiple launches retain the one task identity and distinguish allowed scope from completion" {
  let report = report_fixture(
    report_parents(),
    report_sessions(),
    report_records(),
  )
  assert_true(
    report
    is {
      "tasks": [
        {
          "identity": {
            "parentThreadId": "p",
            "generation": "g",
            "taskId": "T",
            ..
          },
          "permittedTargets": ["draft_pr", "merge"],
          "completion": {
            "target": "unknown",
            "claimed": "不明",
            "verified": false,
            ..
          },
          "coverage": {
            "parentTasks": "unknown",
            "pullRequests": "incomplete",
            ..
          },
          ..
        },
      ],
      "legacyMappings": [],
      ..
    },
  )
}

///|
async test "missing task records are distinct from empty tasks and failed collection" {
  let empty : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  }
  let report = report_fixture(report_parents(), empty, Json::empty_object())
  assert_true(
    report is { "tasks": [], "coverage": { "parentTasks": "unknown", .. }, .. },
  )
  for
    (parents, sessions, records, task) in [
      (Json::null(), empty, Json::null(), None),
      (report_parents(), empty, Json::null(), Some("T")),
      (report_parents(), report_sessions(), Json::null(), None),
      (
        report_parents(),
        { "parentThreadId": "other", "autonomyGeneration": "g", "sessions": [] },
        Json::null(),
        None,
      ),
    ] {
    let result = Some(report_fixture(parents, sessions, records, task~)) catch {
      _ => None
    }
    assert_true(result is None)
  }
}

///|
async test "equivalent records are stable and a changed record changes the report" {
  let reversed : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w2",
        "statePath": "two",
        "pendingPath": "two-pending",
      },
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w1",
        "statePath": "one",
        "pendingPath": "one-pending",
      },
    ],
  }
  let first = report_fixture(
    report_parents(),
    report_sessions(),
    report_records(),
  )
  let again = report_fixture(report_parents(), reversed, report_records())
  assert_eq(first, again)
  assert_true(first is { "tasks": [{ "updatedAt": Null, .. }], .. })
  let changed : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "implementation" },
    },
    "two": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "merge" },
    },
  }
  assert_true(
    first != report_fixture(report_parents(), report_sessions(), changed),
  )
}

///|
async test "a generation change during collection fails closed" {
  let mut calls = 0
  let result = Some(
    work_reports_in(
      Some("p"),
      Some("g"),
      None,
      None,
      (_, _) => {
        calls += 1
        if calls == 1 {
          report_parents()
        } else {
          []
        }
      },
      (_, _) => {
        "parentThreadId": "p",
        "autonomyGeneration": "g",
        "sessions": [],
      },
      () => Json::empty_object(),
      _ => @failure.fail("unexpected review"),
    ),
  ) catch {
    _ => None
  }
  assert_true(result is None)
}

///|
async test "multiple repositories are observed and review evidence cannot replace a completion claim" {
  let head = "0123456789abcdef0123456789abcdef01234567"
  let urls = ["https://github.com/a/b/pull/1", "https://github.com/a/c/pull/2"]
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w1",
        "statePath": "one",
        "pendingPath": "one-pending",
      },
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w2",
        "statePath": "two",
        "pendingPath": "two-pending",
      },
      {
        "kind": "review",
        "taskId": "T",
        "workerThreadId": "w1",
        "prUrl": Json::string(urls[0]),
      },
      {
        "kind": "review",
        "taskId": "T",
        "workerThreadId": "w2",
        "prUrl": Json::string(urls[1]),
      },
    ],
  }
  let result = work_reports_in(
    Some("p"),
    Some("g"),
    Some("T"),
    None,
    (argv, _) => {
      match argv {
        ["harnexus", "autonomy", "list"] => report_parents()
        ["gh-loupe", "pr", "overview", url] =>
          {
            "schemaVersion": 1,
            "data": {
              "pullRequest": {
                "url": Json::string(url),
                "state": "OPEN",
                "headRefOid": Json::string(head),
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
        _ => @failure.fail("unexpected query")
      }
    },
    (_, _) => sessions,
    () => report_records(),
    input => {
      "status": "answered",
      "verdict": "lgtm",
      "head": Json::string(input.head),
    },
  )
  assert_true(
    result
    is {
      "tasks": [
        {
          "pullRequests": [_, _],
          "observations": [_, _],
          "completion": { "verified": false, .. },
          ..
        },
      ],
      ..
    },
  )
}

///|
async test "legacy selection keeps unverified mapping out of the migration input" {
  let root = @testkit.scratch("work-report-selection")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let path = root + "/selection.json"
  let selection : Json = {
    "reportThread": "old",
    "items": [
      {
        "item": "one",
        "identity": { "parentThreadId": "p", "generation": "g", "taskId": "T" },
      },
      { "item": "two" },
    ],
  }
  @store.write_atomic(path, selection.stringify())
  let result = work_reports_in(
    Some("p"),
    Some("g"),
    None,
    Some(path),
    (_, _) => report_parents(),
    (_, _) => report_sessions(),
    () => report_records(),
    _ => @failure.fail("unexpected review"),
  )
  assert_true(
    result
    is {
      "tasks": [_],
      "legacyMappings": [],
      "coverage": { "legacyUnmatched": [_, _], .. },
      ..
    },
  )
}
