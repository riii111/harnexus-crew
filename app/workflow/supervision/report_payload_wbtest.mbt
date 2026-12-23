///|
fn test_report_progress() -> Json {
  {
    "progress": "finished",
    "artifacts": ["memo"],
    "validation": ["checked"],
    "blocker": "",
    "nextActor": "coordinator",
    "claimed": "done",
    "complete": true,
    "questions": [],
    "pullRequests": [],
    "heads": {},
  }
}

///|
fn test_report_parent() -> Json {
  {
    "title": "Research",
    "goal": "Compare options",
    "target": "research",
    "expectedPullRequests": [],
    "selfReport": test_report_progress(),
  }
}

///|
test "payload rejects caller supplied verification and mismatched ownership" {
  let repos = ["a/b"]
  assert_true(report_parent_payload(test_report_parent(), repos, true))
  assert_false(report_parent_payload(test_report_parent(), repos, false))
  guard test_report_progress() is Object(fields) else { abort("fixture") }
  let forged = fields.copy()
  forged["verified"] = true
  assert_false(report_progress_fields(Json::object(forged), repos))
  assert_false(report_progress_fields({ "complete": true }, repos))
  assert_false(
    report_target_allowed("merge", { "completionTarget": "draft_pr" }),
  )
  assert_false(
    report_target_allowed("draft_pr", {
      "completionTarget": "draft_pr",
      "documentRefs": ["/skill/references/research.md"],
    }),
  )
  assert_true(
    report_target_allowed("research", { "completionTarget": "draft_pr" }),
  )
}

///|
test "questions and progress satisfy the Desk input contract" {
  let valid : Json = [
    {
      "id": "q",
      "recipient": "person",
      "kind": "decision",
      "text": "Choose",
      "options": [{ "text": "A", "recommended": true }, { "text": "B" }],
    },
  ]
  assert_true(report_questions(valid))
  let invalid_questions : Array[Json] = [
    {
      "id": "q",
      "recipient": "worker",
      "kind": "decision",
      "text": "Choose",
      "options": [],
    },
    {
      "id": "q",
      "recipient": "person",
      "kind": "other",
      "text": "Choose",
      "options": [],
    },
    {
      "id": "q",
      "recipient": "person",
      "kind": "decision",
      "text": "Choose",
      "options": [{ "text": "A", "recommended": null }],
    },
  ]
  for question in invalid_questions {
    assert_false(report_questions([question]))
  }
  guard test_report_progress() is Object(fields) else { abort("fixture") }
  for key in ["progress", "claimed"] {
    let invalid = fields.copy()
    invalid[key] = "  "
    assert_false(report_progress_fields(Json::object(invalid), ["a/b"]))
  }
}

///|
test "parent scope tracks its own session records and ignores another parent" {
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "statePath": "/one/state.json",
        "pendingPath": "/one/pending.json",
      },
    ],
  }
  let first : Json = {
    "/one/state.json": { "worker": "w" },
    "/one/history.json": [],
    "/other/state.json": { "n": 1 },
  }
  let other : Json = {
    "/one/state.json": { "worker": "w" },
    "/one/history.json": [],
    "/other/state.json": { "n": 2 },
  }
  let changed : Json = {
    "/one/state.json": { "worker": "w" },
    "/one/history.json": [1],
    "/other/state.json": { "n": 1 },
  }
  assert_eq(
    report_scoped_snapshot(sessions, first, None),
    report_scoped_snapshot(sessions, other, None),
  )
  assert_true(
    report_scoped_snapshot(sessions, first, None) !=
    report_scoped_snapshot(sessions, changed, None),
  )
}

///|
async test "parent-only report retains its update time and remains unverified" {
  let record : Json = {
    "taskId": "R",
    "workerThreadId": null,
    "revision": 1,
    "updatedAt": "2026-12-23T01:00:00Z",
    "parentPayload": test_report_parent(),
    "workerPayload": null,
  }
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  }
  let get = async fn(saved : Json) -> Json raise @failure.TaskFailed {
    work_reports_in(
      Some("p"),
      Some("g"),
      Some("R"),
      None,
      (_, _) => report_parents(),
      (_, _) => sessions,
      () => Json::empty_object(),
      _ => @failure.fail("unexpected review"),
      load_reports=(_, _) => Some([saved]),
    )
  }
  let first = get(record)
  assert_eq(first, get(record))
  guard record is Object(fields) else { abort("fixture") }
  let retried = fields.copy()
  retried["revision"] = 2
  assert_eq(first, get(Json::object(retried)))
  retried["updatedAt"] = "2026-12-23T02:00:00Z"
  assert_true(first != get(Json::object(retried)))
  assert_true(
    first
    is {
      "tasks": [
        {
          "goal": "Compare options",
          "updatedAt": "2026-12-23T01:00:00Z",
          "completion": { "target": "research", "verified": False, .. },
          ..
        },
      ],
      ..
    },
  )
}

///|
async test "task detail ignores unrelated record and launch changes" {
  let record : Json = {
    "taskId": "R",
    "workerThreadId": null,
    "revision": 1,
    "updatedAt": "2026-12-23T01:00:00Z",
    "parentPayload": test_report_parent(),
    "workerPayload": null,
  }
  let mut reads = 0
  let mut lists = 0
  let result = work_reports_in(
    Some("p"),
    Some("g"),
    Some("R"),
    None,
    (_, _) => report_parents(),
    (_, _) => {
      reads += 1
      {
        "parentThreadId": "p",
        "autonomyGeneration": "g",
        "sessions": if reads == 1 {
          []
        } else {
          [{ "kind": "launch", "taskId": "other", "threadId": "new" }]
        },
      }
    },
    () => Json::empty_object(),
    _ => @failure.fail("unexpected review"),
    load_reports=(_, _) => {
      lists += 1
      Some([
        record,
        { "taskId": "other", "revision": Json::number(lists.to_double()) },
      ])
    },
  )
  assert_true(
    result is { "tasks": [{ "identity": { "taskId": "R", .. }, .. }], .. },
  )
}

///|
async test "a parent-only report cannot be displayed after a worker launch appears" {
  let record : Json = {
    "taskId": "T",
    "workerThreadId": null,
    "revision": 1,
    "updatedAt": "2026-12-23T01:00:00Z",
    "parentPayload": test_report_parent(),
    "workerPayload": null,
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
  let result = Some(
    work_reports_in(
      Some("p"),
      Some("g"),
      Some("T"),
      None,
      (_, _) => report_parents(),
      (_, _) => sessions,
      () => report_records(),
      _ => @failure.fail("unexpected review"),
      load_reports=(_, _) => Some([record]),
    ),
  ) catch {
    _ => None
  }
  assert_true(result is None)
}

///|
test "draft verification requires every declared PR and current passing evidence" {
  let url = "https://github.com/a/b/pull/1"
  let head = "0123456789abcdef0123456789abcdef01234567"
  let parent : Json = {
    "target": "draft_pr",
    "expectedPullRequests": [Json::string(url)],
  }
  let progress : Json = {
    "complete": true,
    "pullRequests": [Json::string(url)],
    "validation": ["tests"],
    "claimed": "done",
    "heads": Json::object(Map::from_array([(url, Json::string(head))])),
  }
  let item : Json = {
    "url": Json::string(url),
    "observation": {
      "pr": {
        "head": Json::string(head),
        "state": "OPEN",
        "draft": true,
        "unresolvedThreads": 0,
        "checks": { "required": 1, "passed": 1, "pending": 0, "failed": 0 },
      },
    },
    "review": {
      "status": "answered",
      "verdict": "lgtm",
      "head": Json::string(head),
    },
  }
  assert_true(report_verified(parent, progress, [item]))
  assert_false(report_verified(parent, progress, []))
  assert_false(
    report_verified(
      parent,
      { "complete": false, "pullRequests": [Json::string(url)] },
      [item],
    ),
  )
  assert_false(
    report_verified(
      {
        "target": "draft_pr",
        "expectedPullRequests": [
          Json::string(url),
          "https://github.com/a/b/pull/2",
        ],
      },
      progress,
      [item],
    ),
  )
  guard item is Object(fields) else { abort("fixture") }
  let changed = fields.copy()
  changed["review"] = {
    "status": "answered",
    "verdict": "lgtm",
    "head": "wrong",
  }
  assert_false(report_verified(parent, progress, [Json::object(changed)]))
}
