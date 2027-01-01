///|
let candidate_url = "https://github.com/a/b/pull/1"

///|
let candidate_sha = "1234567890123456789012345678901234567890"

///|
fn candidate_launch() -> Json {
  {
    "kind": "launch",
    "taskId": "T",
    "threadId": "w",
    "statePath": "p",
    "pending": null,
    "autonomyBound": true,
    "recordConflict": false,
  }
}

///|
fn candidate_review() -> Json {
  {
    "kind": "review",
    "taskId": "T",
    "workerThreadId": "w",
    "head": Json::string(candidate_sha),
    "pending": null,
    "autonomyBound": true,
    "recordConflict": false,
  }
}

///|
fn candidate_records() -> Json {
  {
    "p": {
      "draftCandidateRequestedAt": 1704067200000,
      "request": {
        "taskId": "T",
        "draftCandidate": {
          "repository": "a/b",
          "author": "alice",
          "headBranch": "feature",
          "baseBranch": "main",
        },
      },
    },
  }
}

///|
fn candidate_details() -> Json {
  {
    "url": Json::string(candidate_url),
    "state": "OPEN",
    "isDraft": true,
    "author": { "login": "alice" },
    "createdAt": "2024-01-01T00:00:02Z",
    "headRefName": "feature",
    "baseRefName": "main",
    "headRefOid": Json::string(candidate_sha),
    "headRepository": { "name": "b" },
    "headRepositoryOwner": { "login": "a" },
  }
}

///|
fn candidate_watches() -> Json {
  {
    "prs": [
      {
        "pr": Json::string(candidate_url),
        "worker": "w",
        "status": "watching",
        "handingOver": false,
      },
    ],
  }
}

///|
async fn candidate_run(
  details : Json,
  records~ : Json = candidate_records(),
  watches~ : Json = candidate_watches(),
  sessions~ : Array[Json] = [candidate_launch(), candidate_review()],
  selected~ : Json = [Json::string(candidate_url)],
) -> Json {
  draft_candidates(
    (_, _) => details,
    { "active": true, "repositories": ["a/b"] },
    "T",
    [candidate_launch()],
    sessions,
    records,
    watches,
    { "expectedPullRequests": selected },
  )
}

///|
async test "candidate requires parent permission, matching watch, GitHub facts and fixed head" {
  let found = candidate_run(candidate_details())
  assert_true(
    found
    is {
      "status": "unique",
      "comparison": "match",
      "candidates": [{ "status": "candidate", .. }],
      ..
    },
  )
  assert_true(
    candidate_run(candidate_details(), selected=[
      "https://github.com/a/b/pull/2",
    ])
    is { "comparison": "different", .. },
  )
  assert_true(
    candidate_run(candidate_details(), records={})
    is {
      "status": "unconfirmed",
      "reason": "permission_or_launch_time_unavailable",
      ..
    },
  )
  assert_true(
    candidate_run(candidate_details(), sessions=[candidate_launch()])
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "fixed_head_unavailable", .. }],
      ..
    },
  )
  assert_true(
    candidate_run(candidate_details(), watches={
      "prs": [
        {
          "pr": Json::string(candidate_url),
          "worker": "other",
          "status": "watching",
          "handingOver": false,
        },
      ],
    })
    is { "status": "none", .. },
  )
}

///|
async test "conditions, ambiguous watch and missing PR facts never produce a candidate" {
  guard candidate_details() is Object(original) else { abort("fixture") }
  for
    (key, value) in [
      ("state", Json::string("CLOSED")),
      ("isDraft", Json::boolean(false)),
      ("author", { "login": "other" }),
      ("createdAt", Json::string("2023-12-31T23:59:59Z")),
      ("headRefName", Json::string("wrong")),
      ("baseRefName", Json::string("wrong")),
      ("headRepositoryOwner", { "login": "fork" }),
    ] {
    let changed = original.copy()
    changed[key] = value
    assert_true(
      candidate_run(Json::object(changed))
      is { "status": "none", "candidates": [{ "status": "excluded", .. }], .. },
      msg=key,
    )
  }
  let same_second = original.copy()
  same_second["createdAt"] = "2024-01-01T00:00:00Z"
  assert_true(
    candidate_run(Json::object(same_second))
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "creation_time_precision", .. }],
      ..
    },
  )
  assert_true(
    candidate_run(Json::null())
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "pr_details_unavailable", .. }],
      ..
    },
  )
  let duplicate : Json = {
    "prs": [
      {
        "pr": Json::string(candidate_url),
        "worker": "w",
        "status": "watching",
        "handingOver": false,
      },
      {
        "pr": Json::string(candidate_url),
        "worker": "other",
        "status": "watching",
        "handingOver": false,
      },
    ],
  }
  assert_true(
    candidate_run(candidate_details(), watches=duplicate)
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "ambiguous_watch", .. }],
      ..
    },
  )
}

///|
async test "candidate reads PR facts once and rejects conflicting review identity" {
  let mut calls = 0
  let result = draft_candidates(
    (_, _) => {
      calls += 1
      candidate_details()
    },
    { "active": true, "repositories": ["a/b"] },
    "T",
    [candidate_launch()],
    [candidate_launch(), candidate_review()],
    candidate_records(),
    candidate_watches(),
    { "expectedPullRequests": [Json::string(candidate_url)] },
  )
  assert_true(result is { "status": "unique", .. })
  assert_eq(calls, 1)
  let other_pr : Json = {
    "kind": "review",
    "taskId": "T",
    "workerThreadId": "w",
    "head": Json::string(candidate_sha),
    "pending": null,
    "autonomyBound": true,
    "recordConflict": false,
    "prUrl": "https://github.com/a/b/pull/2",
  }
  assert_true(
    candidate_run(candidate_details(), sessions=[candidate_launch(), other_pr])
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "fixed_head_unavailable", .. }],
      ..
    },
  )
  let other_worker : Json = {
    "kind": "review",
    "taskId": "T",
    "workerThreadId": "other",
    "head": Json::string(candidate_sha),
    "pending": null,
    "autonomyBound": true,
    "recordConflict": false,
    "prUrl": Json::string(candidate_url),
  }
  assert_true(
    candidate_run(candidate_details(), sessions=[
      candidate_launch(),
      candidate_review(),
      other_worker,
    ])
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "review_worker_mismatch", .. }],
      ..
    },
  )
  let unknown_worker : Json = {
    "kind": "review",
    "taskId": "T",
    "workerThreadId": null,
    "prUrl": Json::string(candidate_url),
  }
  assert_eq(
    candidate_review_problem(
      [candidate_review(), unknown_worker],
      "T",
      "w",
      candidate_url,
      candidate_sha,
    ),
    "review_worker_mismatch",
  )
}

///|
test "unrelated watches do not change the candidate snapshot" {
  let sessions : Json = { "sessions": [candidate_launch()] }
  let unrelated : Json = {
    "prs": [
      {
        "pr": Json::string(candidate_url),
        "worker": "w",
        "status": "watching",
        "handingOver": false,
      },
      {
        "pr": "https://github.com/a/b/pull/99",
        "worker": "another",
        "status": "watching",
        "handingOver": false,
      },
    ],
  }
  assert_eq(
    candidate_watch_snapshot(candidate_watches(), sessions, Some("T")),
    candidate_watch_snapshot(unrelated, sessions, Some("T")),
  )
  let transferred : Json = {
    "prs": [
      {
        "pr": Json::string(candidate_url),
        "worker": "another",
        "status": "watching",
        "handingOver": false,
      },
    ],
  }
  assert_true(
    candidate_watch_snapshot(candidate_watches(), sessions, Some("T")) !=
    candidate_watch_snapshot(transferred, sessions, Some("T")),
  )
}

///|
async test "a watch being handed over cannot identify a candidate" {
  let watch : Json = {
    "prs": [
      {
        "pr": Json::string(candidate_url),
        "worker": "w",
        "status": "watching",
        "handingOver": true,
      },
    ],
  }
  assert_true(
    candidate_run(candidate_details(), watches=watch)
    is {
      "status": "unconfirmed",
      "candidates": [{ "reason": "watch_handover_unconfirmed", .. }],
      ..
    },
  )
  let sessions : Json = { "sessions": [candidate_launch()] }
  assert_true(
    candidate_watch_snapshot(candidate_watches(), sessions, Some("T")) !=
    candidate_watch_snapshot(watch, sessions, Some("T")),
  )
}
