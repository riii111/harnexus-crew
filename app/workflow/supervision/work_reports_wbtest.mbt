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
fn report_registration() -> Json {
  guard report_parents() is [registration] else { abort("fixture") }
  registration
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
      if argv == ["harnexus", "autonomy", "status", "p"] {
        match parents {
          [registration] => registration
          _ => parents
        }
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
        {
          "parentThreadId": "p",
          "autonomyGeneration": "g",
          "sessions": [{ "kind": "launch", "taskId": null }],
        },
        Json::null(),
        None,
      ),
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
async test "an archived refusal remains visible alongside another launched task" {
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "A",
        "threadId": null,
        "pending": "refusal_archived",
        "statePath": "/refused/state.json",
        "pendingPath": "/refused/pending.json",
      },
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "pending": null,
        "statePath": "one",
        "pendingPath": "one-pending",
      },
    ],
  }
  let records : Json = {
    "/refused/history.json": [
      {
        "parentThreadId": "p",
        "autonomyGeneration": "g",
        "status": "refused",
        "request": { "taskId": "A", "completionTarget": "draft_pr" },
      },
    ],
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "draft_pr" },
    },
  }
  let report = report_fixture(report_parents(), sessions, records)

  assert_true(
    report
    is {
      "tasks": [
        {
          "identity": { "taskId": "A", .. },
          "blocker": "起動拒否の履歴あり。完了申告と根拠は未記録",
          "completion": { "verified": false, .. },
          ..
        },
        { "identity": { "taskId": "T", .. }, .. },
      ],
      ..
    },
  )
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
          report_registration()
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
async test "detail reads stopped and expired registrations only while status remains unchanged" {
  let active = report_registration()
  let stopped : Json = {
    "threadId": "p",
    "generation": "g",
    "active": false,
    "repositories": ["a/b", "a/c"],
    "expiresAt": null,
  }
  let expired : Json = {
    "threadId": "p",
    "generation": "g",
    "active": false,
    "repositories": ["a/b", "a/c"],
    "expiresAt": "2000-01-01T00:00:00Z",
  }
  let wrong_generation : Json = {
    "threadId": "p",
    "generation": "other",
    "active": false,
    "repositories": ["a/b", "a/c"],
  }
  let unknown : Json = { "threadId": "p", "generation": null, "active": false }
  for
    (first, last, succeeds) in [
      (active, active, true),
      (stopped, stopped, true),
      (expired, expired, true),
      (wrong_generation, wrong_generation, false),
      (unknown, unknown, false),
      (active, stopped, false),
      (stopped, wrong_generation, false),
    ] {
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
            first
          } else {
            last
          }
        },
        (_, _) => report_sessions(),
        () => report_records(),
        _ => @failure.fail("unexpected review"),
      ),
    ) catch {
      _ => None
    }

    assert_eq(result is Some(_), succeeds)

    if result is Some(report) {
      assert_true(
        report is { "tasks": [{ "identity": { "taskId": "T", .. }, .. }], .. },
      )
    }
  }
}

///|
async test "parent report ignores other parents but detects a changed launch record" {
  for change_target in [false, true] {
    let mut reads = 0
    let result = Some(
      work_reports_in(
        Some("p"),
        Some("g"),
        None,
        None,
        (_, _) => report_registration(),
        (_, _) => report_sessions(),
        () => {
          reads += 1
          guard report_records() is Object(fields) else { abort("fixture") }
          let copy = fields.copy()
          copy["/other/state.json"] = Json::number(reads.to_double())

          if change_target && reads > 1 {
            copy["one"] = {
              "parentThreadId": "p",
              "autonomyGeneration": "g",
              "request": { "taskId": "T", "completionTarget": "merge" },
            }
          }

          Json::object(copy)
        },
        _ => @failure.fail("unexpected review"),
      ),
    ) catch {
      _ => None
    }
    assert_eq(result is None, change_target)
  }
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
        ["harnexus", "autonomy", "status", "p"] => report_registration()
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
          "pullRequests": [
            {
              "url": String(first),
              "snapshot": { "head": String(first_head), "ci": "CI成功", .. },
              ..
            },
            {
              "url": String(second),
              "snapshot": { "head": String(second_head), "ci": "CI成功", .. },
              ..
            },
          ],
          "observations": [
            {
              "url": String(first_observed),
              "review": {
                "verdict": "lgtm",
                "head": String(first_review_head),
                ..
              },
              ..
            },
            {
              "url": String(second_observed),
              "review": {
                "verdict": "lgtm",
                "head": String(second_review_head),
                ..
              },
              ..
            },
          ],
          "completion": { "verified": false, .. },
          ..
        },
      ],
      ..
    } &&
    first == urls[0] &&
    second == urls[1] &&
    first_observed == first &&
    second_observed == second &&
    first_head == head &&
    second_head == head &&
    first_review_head == head &&
    second_review_head == head,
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
    (_, _) => report_registration(),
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

///|
async test "tasks sharing a PR use one observation including an unavailable result" {
  let url = "https://github.com/a/b/pull/1"
  let head = "0123456789abcdef0123456789abcdef01234567"
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "A",
        "threadId": "w1",
        "statePath": "one",
        "pendingPath": "one-pending",
      },
      {
        "kind": "launch",
        "taskId": "B",
        "threadId": "w2",
        "statePath": "two",
        "pendingPath": "two-pending",
      },
      {
        "kind": "review",
        "taskId": "A",
        "workerThreadId": "w1",
        "prUrl": Json::string(url),
      },
      {
        "kind": "review",
        "taskId": "B",
        "workerThreadId": "w2",
        "prUrl": Json::string(url),
      },
    ],
  }
  let records : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "A", "completionTarget": "draft_pr" },
    },
    "two": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "B", "completionTarget": "draft_pr" },
    },
  }

  for unavailable in [true, false] {
    let mut overviews = 0
    let result = work_reports_in(
      Some("p"),
      Some("g"),
      None,
      None,
      (argv, _) => {
        match argv {
          ["harnexus", "autonomy", "status", "p"] => report_registration()
          ["gh-loupe", "pr", "overview", actual] => {
            overviews += 1

            if unavailable || overviews > 2 {
              @failure.fail("unavailable")
            }

            {
              "schemaVersion": 1,
              "data": {
                "pullRequest": {
                  "url": Json::string(actual),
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
          }
          ["gh-loupe", "pr", "reviews", _] =>
            { "schemaVersion": 1, "data": { "reviews": [] } }
          _ => @failure.fail("unexpected query")
        }
      },
      (_, _) => sessions,
      () => records,
      input => {
        "status": "answered",
        "verdict": "lgtm",
        "worker": Json::string(input.worker),
      },
    )
    guard result is { "tasks": [first, second], .. } else {
      abort("missing tasks")
    }
    let first_pr = @jsonio.field(first, "pullRequests")
    let second_pr = @jsonio.field(second, "pullRequests")
    assert_eq(first_pr, second_pr)
    assert_eq(overviews, if unavailable { 1 } else { 2 })

    if !unavailable {
      assert_true(
        @jsonio.field(first, "observations")
        is [{ "review": { "worker": "w1", .. }, .. }],
      )
      assert_true(
        @jsonio.field(second, "observations")
        is [{ "review": { "worker": "w2", .. }, .. }],
      )
    }
  }
}
