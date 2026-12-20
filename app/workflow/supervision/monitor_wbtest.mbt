///|
let manifest : Json = {
  "parent": "p",
  "generation": "g",
  "observer": "o",
  "tasks": {},
  "historyReconciled": "verified",
  "resolvedEvents": [],
}

///|
let initial : Json = { "parent": "p", "generation": "g" }

///|
fn healthy(
  argv : Array[String],
  _payload : Json?,
) -> Json raise @failure.TaskFailed {
  match argv {
    ["harnexus", "observer", "parents", "o"] =>
      {
        "outcome": "done",
        "parents": [{ "threadId": "p", "generation": "g", "repositories": [] }],
      }
    ["harnexus-crew", "state", "--parent", "p", "--generation", "g"] =>
      { "parentThreadId": "p", "autonomyGeneration": "g", "sessions": [] }
    ["harnexus-crew", "watch", "--status"] => { "prs": [] }
    ["harnexus", "autonomy", "history", "p"] => []
    _ => @failure.fail("unexpected command")
  }
}

///|
async test "list keeps the initial snapshot unchanged and shows the missing stall baseline" {
  let before = initial.stringify()
  let result = overview(
    manifest,
    initial,
    (args, payload) => healthy(args, payload),
    () => 1000.0,
    None,
    false,
  )

  assert_true(
    result
    is {
      "gaps": [{ "scope": "stall", "reason": "first_observation", .. }],
      "rows": [],
      ..
    },
  )
  assert_eq(initial.stringify(), before)
}

///|
async test "authorization changes after reservation prevent delivery and allow the same event to retry" {
  let saves = []
  let sent = []
  let mut revoked = true

  let run : Query = (argv, payload) => {
    match argv {
      ["harnexus", "autonomy", "history", "p"] =>
        @failure.fail("history offline")
      ["harnexus", "observer", "parents", "o"] if revoked && !saves.is_empty() =>
        {
          "outcome": "done",
          "parents": [
            { "threadId": "p", "generation": "g", "repositories": ["other"] },
          ],
        }
      ["harnexus", "observer", "event", "o"] => {
        sent.push(payload)
        { "outcome": "done" }
      }
      _ => healthy(argv, payload)
    }
  }

  let result = cycle(manifest, initial, run, () => 1000.0, value => {
    saves.push(value)
  }) catch {
    e => Json::string(e.message())
  }

  assert_eq(result, Json::string("authorized repositories changed"))
  assert_true(sent.is_empty())
  assert_eq(saves.length(), 2)
  guard saves[0]
    is {
      "delivery": {
        "pending": [{ "outcome": "sending", "event": reserved, .. }],
        ..
      },
      ..
    } else {
    fail("no reservation")
  }

  assert_true(
    saves[1]
    is { "delivery": { "pending": [{ "outcome": "not_sent", .. }], .. }, .. },
  )
  revoked = false

  let retried = cycle(manifest, saves[1], run, () => 1001.0, value => {
    saves.push(value)
  })

  assert_eq(sent, [Some(reserved)])
  assert_true(
    retried
    is {
      "coverage": "incomplete",
      "delivery": [],
      "findings": [["history", "unavailable"]],
      ..
    },
  )
}

///|
async test "a stale generation fails before observation or saving" {
  let stale : Json = { "parent": "p", "generation": "old" }
  let mut touched = false
  let result = cycle(
    manifest,
    stale,
    (argv, payload) => {
      touched = true
      healthy(argv, payload)
    },
    () => 1000.0,
    _ => touched = true,
  ) catch {
    e => Json::string(e.message())
  }

  assert_eq(
    result,
    Json::string("state belongs to another parent or generation"),
  )
  assert_false(touched)
}
