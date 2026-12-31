///|
const PR_URL : String = "https://github.com/a/b/pull/1"

///|
let manifest : Json = {
  "parent": "p",
  "generation": "g",
  "observer": "o",
  "tasks": {
    "team": {
      "worker": "w",
      "acknowledged": false,
      "prs": [],
      "prsKnown": true,
    },
  },
  "automaticReviewReturn": true,
  "historyReconciled": "verified",
  "resolvedEvents": [],
}

///|
let initial : Json = { "parent": "p", "generation": "g" }

///|
async test "review return distinguishes an active worker from missing or finished progress" {
  for
    (worker_status, expected_action, expected_reason) in [
      ("inProgress", "wait", "worker_in_progress"),
      ("completed", "wait", "worker_turn_completed"),
      ("interrupted", "check_worker", "interrupted"),
      ("unavailable", "restore_observation", "worker_unobservable"),
      ("token_missing", "restore_observation", "worker_unobservable"),
    ] {
    let run : Query = (argv, payload) => {
      if argv is ["harnexus", "observer", "progress", "o"] &&
        payload is Some({ "childThreadId": "w", .. }) {
        if worker_status == "unavailable" {
          @failure.fail("unavailable")
        }
        {
          "outcome": "done",
          "observedAt": 1000000,
          "childThreadId": "w",
          "turnId": "worker-turn",
          "status": Json::string(
            if worker_status == "token_missing" {
              "inProgress"
            } else {
              worker_status
            },
          ),
          "progressToken": if worker_status == "token_missing" {
            null
          } else {
            "token"
          },
        }
      } else {
        healthy(argv, payload)
      }
    }
    let result = overview(
      manifest,
      initial,
      run,
      () => 1000.0,
      None,
      true,
      compact=true,
    )
    let item = @jsonio.field(
      @jsonio.field(result, "reviewProgress"),
      "review:team:r",
    )
    assert_eq(
      @jsonio.field(@jsonio.field(item, "next"), "action"),
      Json::string(expected_action),
    )
    assert_eq(
      @jsonio.field(@jsonio.field(item, "next"), "reason"),
      Json::string(expected_reason),
    )
  }
}

///|
async test "an uncertain review return requires reconciliation even while the worker is active" {
  for status in ["unknown", "unverifiable", "not_sent", "no_record"] {
    let run : Query = (argv, payload) => {
      if argv is ["harnexus", "observer", "progress", "o"] &&
        payload is Some({ "childThreadId": "w", .. }) {
        {
          "outcome": "done",
          "observedAt": 1000000,
          "childThreadId": "w",
          "turnId": "worker-turn",
          "status": "inProgress",
          "progressToken": "token",
        }
      } else {
        healthy(argv, payload, return_status=status)
      }
    }
    let result = overview(
      manifest,
      initial,
      run,
      () => 1000.0,
      None,
      true,
      compact=true,
    )
    let item = @jsonio.field(
      @jsonio.field(result, "reviewProgress"),
      "review:team:r",
    )
    assert_true(
      @jsonio.field(item, "next") is { "action": "verify_return", .. },
      msg=status,
    )
  }
}

///|
async test "confirmed manual returns and unconfirmed processed returns remain distinct" {
  for
    (status, accepted, expected) in [
      ("processed", false, "verify_return"),
      ("no_record", true, "wait"),
    ] {
    let manual_manifest : Json = {
      "parent": "p",
      "generation": "g",
      "observer": "o",
      "tasks": {
        "team": {
          "worker": "w",
          "acknowledged": false,
          "prs": [],
          "prsKnown": true,
          "acceptedReviews": if accepted {
            [
              {
                "base": "b",
                "head": "h",
                "reviewer": "r",
                "returnEventId": "review",
              },
            ]
          } else {
            []
          },
        },
      },
      "automaticReviewReturn": false,
      "historyReconciled": "verified",
      "resolvedEvents": [],
    }
    let run : Query = (argv, payload) => {
      healthy(argv, payload, return_status=status)
    }
    let result = overview(
      manual_manifest,
      initial,
      run,
      () => 1000.0,
      None,
      true,
      compact=true,
    )
    let item = @jsonio.field(
      @jsonio.field(result, "reviewProgress"),
      "review:team:r",
    )
    assert_true(
      @jsonio.field(item, "next") is { "action": String(action), .. } &&
      action == expected,
    )
  }
}

///|
async test "review in progress is not treated as an uncertain delivery" {
  for status in ["no_record", "not_applicable", "unverifiable"] {
    let run : Query = (argv, payload) => {
      if argv is ["harnexus", "observer", "progress", "o"] &&
        payload is Some({ "childThreadId": "r", .. }) {
        {
          "outcome": "done",
          "observedAt": 1000000,
          "childThreadId": "r",
          "turnId": "review-turn",
          "status": "inProgress",
          "progressToken": "token",
        }
      } else {
        healthy(
          argv,
          payload,
          return_status=status,
          return_reason="verdict_unavailable",
        )
      }
    }
    let result = overview(
      manifest,
      initial,
      run,
      () => 1000.0,
      None,
      true,
      compact=true,
    )
    let item = @jsonio.field(
      @jsonio.field(result, "reviewProgress"),
      "review:team:r",
    )
    assert_true(
      @jsonio.field(item, "next")
      is { "actor": "reviewer", "action": "wait", .. },
    )
  }
}

///|
async test "unchanged worker progress becomes a stall rather than an indefinite wait" {
  let mut now = 1000.0
  let run : Query = (argv, payload) => {
    if argv is ["harnexus", "observer", "progress", "o"] &&
      payload is Some({ "childThreadId": child, .. }) {
      {
        "outcome": "done",
        "observedAt": Json::number(now * 1000),
        "childThreadId": child,
        "turnId": "turn",
        "status": if child == Json::string("w") {
          "inProgress"
        } else {
          "completed"
        },
        "progressToken": "token",
      }
    } else {
      healthy(argv, payload)
    }
  }
  let mut state = initial
  ignore(cycle(manifest, state, run, () => now, value => state = value))
  now = 4601.0
  let result = overview(
    manifest,
    state,
    run,
    () => now,
    None,
    true,
    compact=true,
  )
  let item = @jsonio.field(
    @jsonio.field(result, "reviewProgress"),
    "review:team:r",
  )
  assert_true(
    @jsonio.field(item, "next")
    is { "action": "check_worker", "reason": "stalled", .. },
  )
}

///|
async test "an unfinished review with unchanged progress becomes a stall" {
  let mut now = 1000.0
  let run : Query = (argv, payload) => {
    if argv is ["harnexus", "observer", "progress", "o"] &&
      payload is Some({ "childThreadId": child, .. }) {
      {
        "outcome": "done",
        "observedAt": Json::number(now * 1000),
        "childThreadId": child,
        "turnId": "turn",
        "status": if child == Json::string("r") {
          "inProgress"
        } else {
          "completed"
        },
        "progressToken": "token",
      }
    } else {
      healthy(argv, payload, return_status="no_record")
    }
  }
  let mut state = initial
  ignore(cycle(manifest, state, run, () => now, value => state = value))
  now = 4601.0
  let result = overview(
    manifest,
    state,
    run,
    () => now,
    None,
    true,
    compact=true,
  )
  let item = @jsonio.field(
    @jsonio.field(result, "reviewProgress"),
    "review:team:r",
  )
  assert_true(
    @jsonio.field(item, "next")
    is { "action": "check_reviewer", "reason": "stalled", .. },
  )
}

///|
fn healthy(
  argv : Array[String],
  payload : Json?,
  merge~ : String = "CLEAN",
  return_status~ : String = "processed",
  return_reason~ : String = "",
) -> Json raise @failure.TaskFailed {
  match argv {
    ["harnexus", "observer", "parents", "o"] =>
      {
        "outcome": "done",
        "parents": [
          { "threadId": "p", "generation": "g", "repositories": ["a/b"] },
        ],
      }
    ["harnexus-crew", "state", "--parent", "p", "--generation", "g"] =>
      {
        "parentThreadId": "p",
        "autonomyGeneration": "g",
        "sessions": [
          {
            "kind": "launch",
            "taskId": "team",
            "threadId": "w",
            "pending": null,
            "autonomyBound": true,
          },
          {
            "kind": "review",
            "taskId": "team",
            "workerThreadId": "w",
            "threadId": "r",
            "pending": null,
            "autonomyBound": true,
            "base": "b",
            "head": "h",
            "prUrl": Json::string(PR_URL),
            "impact": {
              "topics": {
                "protection": { "applies": false },
                "rollout": { "applies": false },
                "spillover": { "applies": false },
                "prerequisite": { "applies": false },
              },
            },
            "returnDelivery": {
              "status": Json::string(return_status),
              "eventId": "review",
              "reason": Json::string(return_reason),
            },
          },
        ],
      }
    ["harnexus-crew", "watch", "--status"] =>
      {
        "prs": [
          {
            "worker": "w",
            "pr": Json::string(PR_URL),
            "status": "watching",
            "checkedAt": "1970-01-01T00:16:40Z",
            "pending": 0,
            "followUp": 0,
            "handingOver": false,
          },
        ],
      }
    ["harnexus", "observer", "progress", "o"] if payload
      is Some({ "childThreadId": child, .. }) =>
      {
        "outcome": "done",
        "observedAt": 1000000,
        "childThreadId": child,
        "turnId": "t",
        "status": "completed",
      }
    ["gh-loupe", "pr", "overview", url] if url == PR_URL =>
      {
        "schemaVersion": 1,
        "data": {
          "pullRequest": {
            "url": Json::string(url),
            "state": "OPEN",
            "headRefOid": "h",
            "mergeStateStatus": Json::string(merge),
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
    ["gh-loupe", "pr", "reviews", url] if url == PR_URL =>
      { "schemaVersion": 1, "data": { "reviews": [] } }
    ["harnexus", "autonomy", "history", "p"] => []
    _ => @failure.fail("unexpected command")
  }
}

///|
async test "list reports the missing stall baseline and shows idle rows only with all" {
  let run : Query = (argv, payload) => healthy(argv, payload)
  let clock = () => 1000.0
  let result = overview(manifest, initial, run, clock, None, false)

  assert_true(
    result
    is {
      "gaps": [
        { "scope": "stall", "reason": "first_observation", .. },
        { "scope": "independent_review", "reason": "request_unconfirmed", .. },
      ],
      "coverage": "incomplete",
      "rows": [{ "step": "completion", "status": "confirmation_needed", .. }],
      ..
    },
  )
  let mut state = initial
  let summary = cycle(manifest, state, run, clock, value => state = value)

  assert_true(
    summary
    is {
      "coverage": "observed",
      "reviews": { "review:team:r": { "basis": "automatic", .. }, .. },
      ..
    },
  )
  let all = overview(manifest, state, run, clock, None, true)

  assert_eq(@jsonio.field(all, "coverage"), "incomplete")
  assert_true(
    array_field(all, "rows").any(row => {
      row
      is {
        "task": "team",
        "step": "ci",
        "actor": "none",
        "status": "passed",
        ..
      }
    }),
  )
}

///|
async test "recovery from a PR or history outage does not repeat a reported finding" {
  for
    (source, key, reason) in [
      ("pr", "pr:team:\{PR_URL}", "pr_conflict:\{PR_URL}:h"),
      ("history", "receipt:observer:o:event:e", "delivery_unknown"),
    ] {
    let mut offline = false
    let mut sent = 0

    let run : Query = (argv, payload) => {
      match argv {
        ["harnexus", "observer", "event", "o"] => {
          sent += 1
          { "outcome": "done" }
        }
        ["gh-loupe", "pr", "overview", _] if source == "pr" => {
          if offline {
            @failure.fail("PR offline")
          }

          healthy(argv, payload, merge="DIRTY")
        }
        ["harnexus", "autonomy", "history", "p"] if source == "history" => {
          if offline {
            @failure.fail("history offline")
          }

          [
            {
              "generation": "g",
              "caller": "observer:o",
              "kind": "event",
              "eventId": "e",
              "outcome": "unknown",
            },
          ]
        }
        _ => healthy(argv, payload)
      }
    }

    let mut state = initial
    let expected : Json = [[Json::string(key), Json::string(reason)]]
    let save : (Json) -> Unit raise @failure.TaskFailed = value => state = value
    let first = cycle(manifest, state, run, () => 1000.0, save)
    assert_eq(@jsonio.field(first, "findings"), expected)
    assert_eq(sent, 1)

    offline = true
    let listed = overview(manifest, state, run, () => 1001.0, None, true)
    assert_eq(@jsonio.field(listed, "coverage"), "incomplete", msg=source)
    assert_eq(sent, 1, msg=source)
    let gap = cycle(manifest, state, run, () => 1001.0, save)
    assert_eq(@jsonio.field(gap, "coverage"), "incomplete")
    assert_eq(sent, 2, msg=source)

    offline = false
    let recovered = cycle(manifest, state, run, () => 1002.0, save)
    assert_eq(@jsonio.field(recovered, "findings"), expected)
    assert_eq(sent, 2, msg=source)
  }
}

///|
async test "a failed send stays unknown and is not retried on the next cycle" {
  let mut state = initial
  let mut attempts = 0

  let run : Query = (argv, payload) => {
    match argv {
      ["harnexus", "observer", "event", "o"] => {
        attempts += 1
        @failure.fail("send failed")
      }
      _ => healthy(argv, payload, merge="DIRTY")
    }
  }

  for now in [1000.0, 1001.0] {
    let result = cycle(manifest, state, run, () => now, value => state = value)
    assert_true(
      result is { "coverage": "incomplete", "delivery": ["unknown"], .. },
    )
    assert_eq(attempts, 1)
  }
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
