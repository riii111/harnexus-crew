///|
fn report_write_input(
  payload : Json,
  worker : Json,
  revision~ : Int32 = 0,
) -> Json {
  {
    "parentThreadId": "p",
    "generation": "g",
    "taskId": "T",
    "eventId": "event-1",
    "expectedRevision": @json.to_json(revision),
    "workerThreadId": worker,
    "payload": payload,
  }
}

///|
fn assigned_parent() -> Json {
  {
    "title": "Task",
    "goal": "Build it",
    "target": "draft_pr",
    "expectedPullRequests": [],
  }
}

///|
test "a host write response must identify exactly the next integer revision" {
  let at = "2026-12-23T01:00:00Z"

  assert_true(
    report_valid_write_answer(
      { "revision": 1, "updatedAt": Json::string(at) },
      0,
    ),
  )
  assert_true(
    report_valid_write_answer(
      { "revision": 2, "updatedAt": Json::string(at) },
      1,
    ),
  )
  assert_false(
    report_valid_write_answer(
      { "revision": 2, "updatedAt": Json::string(at) },
      0,
    ),
  )
  assert_false(
    report_valid_write_answer(
      { "revision": 0.5, "updatedAt": Json::string(at) },
      0,
    ),
  )
  let fractional = @jsonio.parse(
    "{\"revision\":1.0,\"updatedAt\":\"2026-12-23T01:00:00Z\"}",
    preserve_number_repr=true,
  )

  assert_false(report_valid_write_answer(fractional, 0))
}

///|
async test "write keeps parent goal separate and rejects unassigned callers" {
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
  let records : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": {
        "taskId": "T",
        "completionTarget": "draft_pr",
        "documentRefs": [],
      },
    },
  }
  let mut writes = 0

  let run : Query = (argv, _) => {
    match argv {
      ["harnexus", "autonomy", "list"] => report_parents()
      ["harnexus", "autonomy", "report-list"] => { "records": [] }
      ["harnexus", "autonomy", "report-write"] => {
        writes += 1
        { "revision": 1, "updatedAt": "2026-12-23T01:00:00Z" }
      }
      _ => @failure.fail("unexpected command")
    }
  }

  let saved = report_write_in(
    report_write_input(assigned_parent(), "w"),
    "p",
    run,
    (_, _) => sessions,
    () => records,
  )

  assert_true(saved is { "revision": Number(1, ..), .. })
  assert_eq(writes, 1)
  let rejected = Some(
    report_write_in(
      report_write_input(test_report_progress(), "w"),
      "other",
      run,
      (_, _) => sessions,
      () => records,
    ),
  ) catch {
    _ => None
  }

  assert_true(rejected is None)
  let premature = Some(
    report_write_in(
      report_write_input(test_report_progress(), "w"),
      "w",
      run,
      (_, _) => sessions,
      () => records,
    ),
  ) catch {
    _ => None
  }

  assert_true(premature is None)
  assert_eq(writes, 1)
}

///|
async test "worker cannot replace target and a parent cannot change a registered goal" {
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
  let states : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "draft_pr" },
    },
  }

  let run : Query = (argv, _) => {
    match argv {
      ["harnexus", "autonomy", "list"] => report_parents()
      ["harnexus", "autonomy", "report-list"] =>
        {
          "records": [
            {
              "taskId": "T",
              "workerThreadId": "w",
              "parentPayload": assigned_parent(),
            },
          ],
        }
      _ => @failure.fail("write should not occur")
    }
  }

  let forged = Some(
    report_write_in(
      report_write_input(assigned_parent(), "w"),
      "w",
      run,
      (_, _) => sessions,
      () => states,
    ),
  ) catch {
    _ => None
  }

  assert_true(forged is None)
  let changed : Json = {
    "title": "Task",
    "goal": "Another goal",
    "target": "draft_pr",
    "expectedPullRequests": [],
  }
  let invalid = Some(
    report_write_in(
      report_write_input(changed, "w"),
      "p",
      run,
      (_, _) => sessions,
      () => states,
    ),
  ) catch {
    _ => None
  }

  assert_true(invalid is None)
}

///|
async test "worker update reaches the host and rejects an unknown host outcome" {
  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
  let states : Json = {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "draft_pr" },
    },
  }
  let mut host_ok = true
  let mut sent : Json = null

  let run : Query = (argv, payload) => {
    match argv {
      ["harnexus", "autonomy", "list"] => report_parents()
      ["harnexus", "autonomy", "report-list"] =>
        {
          "records": [
            {
              "taskId": "T",
              "workerThreadId": "w",
              "parentPayload": assigned_parent(),
            },
          ],
        }
      ["harnexus", "autonomy", "report-write"] => {
        sent = payload.unwrap_or(Json::null())

        if host_ok {
          { "revision": 2, "updatedAt": "2026-12-23T01:00:00Z" }
        } else {
          { "outcome": "unknown" }
        }
      }
      _ => @failure.fail("unexpected command")
    }
  }

  let input = report_write_input(test_report_progress(), "w", revision=1)
  ignore(report_write_in(input, "w", run, (_, _) => sessions, () => states))

  assert_eq(sent, input)
  host_ok = false
  let uncertain = Some(
    report_write_in(input, "w", run, (_, _) => sessions, () => states),
  ) catch {
    _ => None
  }

  assert_true(uncertain is None)
}

///|
async test "a changing launch snapshot stops before host write" {
  let first : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  }
  let second : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [{ "kind": "launch", "taskId": "T" }],
  }
  let mut count = 0
  let mut writes = 0

  let run : Query = (argv, _) => {
    match argv {
      ["harnexus", "autonomy", "list"] => report_parents()
      ["harnexus", "autonomy", "report-list"] => { "records": [] }
      _ => {
        writes += 1
        @failure.fail("write should not occur")
      }
    }
  }

  let result = Some(
    report_write_in(
      report_write_input(test_report_parent(), null),
      "p",
      run,
      (_, _) => {
        count += 1

        if count == 1 {
          first
        } else {
          second
        }
      },
      () => Json::empty_object(),
    ),
  ) catch {
    _ => None
  }

  assert_true(result is None)
  assert_eq(count, 2)
  assert_eq(writes, 0)
}

///|
async test "a post-write assignment race is reported as saved without retry" {
  let first : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  }
  let changed : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [{ "kind": "launch", "taskId": "T", "threadId": "other" }],
  }
  let mut reads = 0
  let mut writes = 0

  let run : Query = (argv, _) => {
    match argv {
      ["harnexus", "autonomy", "list"] => report_parents()
      ["harnexus", "autonomy", "report-list"] => { "records": [] }
      ["harnexus", "autonomy", "report-write"] => {
        writes += 1
        { "revision": 1, "updatedAt": "2026-12-23T01:00:00Z" }
      }
      _ => @failure.fail("unexpected command")
    }
  }

  let result = report_write_result_in(
    report_write_input(test_report_parent(), null),
    "p",
    run,
    (_, _, _) => {
      reads += 1
      (if reads < 3 { first } else { changed }, Json::empty_object())
    },
  )

  assert_true(result is SavedInconsistent)
  assert_eq(writes, 1)
}

///|
async test "unrelated launch changes do not prevent a report write" {
  let first : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  }
  let other : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [{ "kind": "launch", "taskId": "other", "threadId": "w" }],
  }
  let mut reads = 0

  let run : Query = (argv, _) => {
    match argv {
      ["harnexus", "autonomy", "list"] => report_parents()
      ["harnexus", "autonomy", "report-list"] => { "records": [] }
      ["harnexus", "autonomy", "report-write"] =>
        { "revision": 1, "updatedAt": "2026-12-23T01:00:00Z" }
      _ => @failure.fail("unexpected command")
    }
  }

  let result = report_write_in(
    report_write_input(test_report_parent(), null),
    "p",
    run,
    (_, _) => {
      reads += 1

      if reads == 1 {
        first
      } else {
        other
      }
    },
    () => Json::empty_object(),
  )

  assert_true(result is { "revision": Number(1, ..), .. })
}

///|
test "the task snapshot detects reassignment and ignores another task" {
  let first : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [{ "kind": "launch", "taskId": "T", "threadId": "w1" }],
  }
  let reassigned : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [{ "kind": "launch", "taskId": "T", "threadId": "w2" }],
  }
  let other : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      { "kind": "launch", "taskId": "T", "threadId": "w1" },
      { "kind": "launch", "taskId": "unrelated", "threadId": "w3" },
    ],
  }
  let raw = Json::empty_object()

  assert_true(
    report_session_snapshot(first, raw, "T") !=
    report_session_snapshot(reassigned, raw, "T"),
  )
  assert_eq(
    report_session_snapshot(first, raw, "T"),
    report_session_snapshot(other, raw, "T"),
  )
}

///|
async fn report_write_in(
  input : Json,
  caller : String,
  run : Query,
  read_sessions : async (String, String) -> Json raise @failure.TaskFailed,
  read_states : () -> Json raise @failure.TaskFailed,
) -> Json raise @failure.TaskFailed {
  report_write_value(
    report_write_result_in(input, caller, run, (p, g, _) => {
      (read_sessions(p, g), read_states())
    }),
  )
}
