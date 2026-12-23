///|
fn observe_policy() -> Json {
  {
    "slots": [
      {
        "id": "morning",
        "startsAt": "2026-12-24T05:00:00+09:00",
        "endsAt": "2026-12-24T06:00:00+09:00",
        "slotLimit": 1,
        "continuationLimit": 2,
      },
    ],
    "candidates": [
      {
        "taskId": "org/repo#7",
        "identities": ["https://github.com/Org/Repo/issues/7", "manual:example"],
        "repositories": ["org/repo"],
        "issues": ["org/repo#7"],
        "operations": ["research"],
        "slots": ["morning"],
      },
    ],
  }
}

///|
test "reservation candidate accepts the same issue and alias identity as comparison" {
  let result = reservation_candidate(observe_policy(), "org/repo#7", "morning")

  assert_eq(@jsonio.field(result, "slotLimit"), 1)
  assert_eq(
    reservation_identity("https://github.com/Org/Repo/issues/7"),
    "gh:org/repo#7",
  )
  assert_eq(reservation_identity("manual:example"), "manual:example")
}

///|
test "reservation candidate rejects ambiguous identities" {
  let policy = observe_policy()
  let candidates = array(@jsonio.field(policy, "candidates"))
  candidates.push({
    "taskId": "manual/other",
    "identities": ["manual:other", "manual:example"],
    "repositories": ["org/repo"],
    "issues": [],
    "operations": ["research"],
    "slots": ["morning"],
  })
  let rejected = Some(reservation_candidate(policy, "org/repo#7", "morning")) catch {
    _ => None
  }

  assert_true(rejected is None)
}

///|
test "reservation PR comparison distinguishes known unrelated and unknown associations" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let other : Json = [
    {
      "url": "https://github.com/org/repo/pull/12",
      "title": "other",
      "body": "other task",
      "state": "OPEN",
      "closingIssuesReferences": [
        {
          "number": 8,
          "url": "https://github.com/org/repo/issues/8",
          "repository": { "name": "repo", "owner": { "login": "org" } },
        },
      ],
    },
  ]

  assert_false(reservation_pr_conflicts(other, candidate, "org/repo"))
  let unknown : Json = [
    {
      "url": "https://github.com/org/repo/pull/13",
      "title": "unknown",
      "body": "",
      "state": "OPEN",
      "closingIssuesReferences": [],
    },
  ]
  let result = Some(reservation_pr_conflicts(unknown, candidate, "org/repo")) catch {
    _ => None
  }

  assert_true(result is None)
  let matching : Json = [
    {
      "url": "https://github.com/org/repo/pull/14",
      "title": "fix",
      "body": "Fixes #7",
      "state": "OPEN",
      "closingIssuesReferences": [],
    },
  ]

  assert_true(reservation_pr_conflicts(matching, candidate, "org/repo"))
}

///|
async test "reservation snapshot reads isolated configuration and rejects a limit mismatch" {
  let root = @testkit.scratch("reservation-observe")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let desk = "\{root}/agent-desk"
  @store.prepare_directory(desk + "/items")
  @store.write_atomic(
    desk + "/reservation-policy.yaml",
    observe_policy().stringify(),
  )
  let config : Json = {
    "limits": { "max_waiting_reviews": 1, "max_continues": 2 },
  }
  @store.write_atomic(desk + "/config.yaml", config.stringify())
  let item : Json = {
    "key": "gh:org/repo#7",
    "status": "ready",
    "worker_thread": "",
  }
  @store.write_atomic(desk + "/items/sample.yaml", item.stringify())
  let env = @environment.Env::new({
    "HOME": root,
    "PATH": @env.get_env_var("PATH").unwrap(),
  })
  let (_, conflict, _) = reservation_snapshot(env, "org/repo#7", "morning")

  assert_false(conflict)
  let changed : Json = {
    "limits": { "max_waiting_reviews": 1, "max_continues": 1 },
  }
  @store.write_atomic(desk + "/config.yaml", changed.stringify())
  let outcome = Some(reservation_snapshot(env, "org/repo#7", "morning")) catch {
    _ => None
  }

  assert_true(outcome is None)
}

///|
test "reservation launch history excludes other tasks and holds matching identities" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let unrelated : Json = {
    "/state/launch/example/state.json": {
      "request": {
        "taskId": "org/repo#8",
        "documentRefs": ["https://github.com/org/repo/issues/8"],
      },
    },
  }
  reservation_launch_conflict(unrelated, candidate)

  for file in ["state.json", "pending.json"] {
    let record : Json = {
      "request": {
        "taskId": "other",
        "documentRefs": ["https://github.com/org/repo/issues/7/"],
      },
    }
    let matched = Json::object(
      Map::from_array([("/state/launch/example/" + file, record)]),
    )

    let outcome = try {
      reservation_launch_conflict(matched, candidate)
      false
    } catch {
      _ => true
    }

    assert_true(outcome)
  }
}

///|
test "reservation active assignment matches aliases" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let active : Json = [
    {
      "active": true,
      "threadId": "parent",
      "repositories": ["org/repo"],
      "issues": ["manual:example"],
    },
  ]

  assert_true(reservation_assignment_conflict(active, candidate))
}

///|
async test "reservation PR adapter uses only the fixed read-only arguments" {
  let mock = "\{@env.current_dir().unwrap()}/app/workflow/dispatch/reservation_gh_mock.sh"
  let env = @environment.Env::new({ "PATH": "/bin:/usr/bin" })
  let result = reservation_pull_requests(env, "org/repo", which=_ => Some(mock))

  assert_eq(result, [])
  let invalid = Some(
    reservation_pull_requests(env, "org/repo --state all", which=_ => Some(mock)),
  ) catch {
    _ => None
  }

  assert_true(invalid is None)
}

///|
test "reservation observation expires from the start of collection" {
  assert_eq(reservation_observation_window(1000.0, 14999.0), {
    "observedAt": 1000,
    "validUntil": 16000,
  })
  let expired = Some(reservation_observation_window(1000.0, 16000.0)) catch {
    _ => None
  }

  assert_true(expired is None)
  let backwards = Some(reservation_observation_window(1000.0, 999.0)) catch {
    _ => None
  }

  assert_true(backwards is None)
}

///|
async test "reservation authentication adapter uses fixed options without token output" {
  let mock = "\{@env.current_dir().unwrap()}/app/workflow/dispatch/reservation_auth_mock.sh"
  let env = @environment.Env::new({ "PATH": "/bin:/usr/bin" })
  let result = reservation_auth_status(env, which=_ => Some(mock))

  assert_eq(result, { "hosts": {} })
}

///|
test "reservation authentication requires one active successful account" {
  let account : Json = {
    "hosts": {
      "github.com": [
        {
          "host": "github.com",
          "active": true,
          "state": "success",
          "login": "Example-User",
        },
      ],
    },
  }

  assert_eq(reservation_authenticated_login(account), "example-user")
  let invalid : Array[Json] = [
    { "hosts": { "github.com": [] } },
    {
      "hosts": {
        "github.com": [
          {
            "host": "github.com",
            "active": true,
            "state": "error",
            "login": "user",
          },
        ],
      },
    },
    {
      "hosts": {
        "github.com": [
          {
            "host": "github.com",
            "active": true,
            "state": "success",
            "login": "user",
            "error": "bad",
          },
        ],
      },
    },
    {
      "hosts": {
        "github.com": [
          {
            "host": "github.com",
            "active": false,
            "state": "success",
            "login": "user",
          },
        ],
      },
    },
  ]

  for status in invalid {
    let result = Some(reservation_authenticated_login(status)) catch {
      _ => None
    }
    assert_true(result is None)
  }
}

///|
async test "reservation preflight combines isolated issue, assignments and PR observations" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )

  let read : async (Array[String]) -> Json raise @failure.TaskFailed = args => {
    match args {
      ["harnexus", "autonomy", "list"] => []
      ["gh-loupe", "issue", "overview", _] =>
        {
          "data": {
            "issue": {
              "url": "https://github.com/org/repo/issues/7",
              "state": "OPEN",
              "assignees": ["owner"],
            },
          },
        }
      ["gh-loupe", "issue", "relations", _, "--limit", "100"] =>
        {
          "data": {
            "blockedBy": { "items": [], "totalCount": 0, "truncated": false },
          },
        }
      _ => @failure.fail("unexpected observation")
    }
  }

  let clear = reservation_preflight(candidate, false, {}, "owner", read, _ => [])

  assert_true(clear)

  let occupied = reservation_preflight(candidate, true, {}, "owner", read, _ => {
    []
  })

  assert_false(occupied)
  let unknown = Some(
    reservation_preflight(candidate, false, {}, "owner", read, _ => {
      [
        {
          "url": "https://github.com/org/repo/pull/14",
          "title": "other",
          "body": "",
          "state": "OPEN",
          "closingIssuesReferences": [],
        },
      ]
    }),
  ) catch {
    _ => None
  }

  assert_true(unknown is None)
}

///|
async test "reservation source membership rejects incomplete searches" {
  let snapshot : Json = {
    "selected": { "key": "gh:org/repo#7", "source": "main" },
    "config": {
      "sources": [
        {
          "name": "main",
          "query": "repo:org/repo is:issue is:open assignee:@me",
        },
      ],
    },
  }
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let source = reservation_sources(snapshot, candidate)[0]

  let good : async (Array[String]) -> Json raise @failure.TaskFailed = _ => {
    "data": {
      "repository": "org/repo",
      "issues": [{ "url": "https://github.com/org/repo/issues/7" }],
      "totalCount": 1,
      "truncated": false,
      "incompleteResults": false,
    },
  }

  reservation_source_membership(source, good)

  let incomplete : async (Array[String]) -> Json raise @failure.TaskFailed = _ => {
    "data": {
      "repository": "org/repo",
      "issues": [{ "url": "https://github.com/org/repo/issues/7" }],
      "totalCount": 1,
      "truncated": false,
      "incompleteResults": true,
    },
  }

  let rejected = try {
    reservation_source_membership(source, incomplete)
    false
  } catch {
    _ => true
  }

  assert_true(rejected)
}

///|
test "reservation PR references distinguish repositories and reject inconsistent URLs" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let other : Json = [
    {
      "url": "https://github.com/org/repo/pull/14",
      "title": "change",
      "body": "",
      "state": "OPEN",
      "closingIssuesReferences": [
        {
          "number": 7,
          "url": "https://github.com/other/repo/issues/7",
          "repository": { "name": "repo", "owner": { "login": "other" } },
        },
      ],
    },
  ]

  assert_false(reservation_pr_conflicts(other, candidate, "org/repo"))
  let inconsistent : Json = [
    {
      "url": "https://github.com/org/repo/pull/15",
      "title": "change",
      "body": "",
      "state": "OPEN",
      "closingIssuesReferences": [
        {
          "number": 7,
          "url": "https://github.com/org/repo/issues/7",
          "repository": { "name": "repo", "owner": { "login": "other" } },
        },
      ],
    },
  ]
  let rejected = Some(
    reservation_pr_conflicts(inconsistent, candidate, "org/repo"),
  ) catch {
    _ => None
  }

  assert_true(rejected is None)
}

///|
test "reservation observations reject unidentified assignments and truncated PR references" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let active : Json = [
    {
      "active": true,
      "threadId": "other",
      "repositories": ["org/repo"],
      "issues": [],
    },
  ]
  let unknown = Some(reservation_assignment_conflict(active, candidate)) catch {
    _ => None
  }

  assert_true(unknown is None)
  let references : Array[Json] = []

  for _ in 0..<100 {
    references.push({
      "number": 8,
      "url": "https://github.com/org/repo/issues/8",
      "repository": { "name": "repo", "owner": { "login": "org" } },
    })
  }

  let pull : Json = [
    {
      "url": "https://github.com/org/repo/pull/14",
      "title": "other",
      "body": "",
      "state": "OPEN",
      "closingIssuesReferences": Json::array(references),
    },
  ]
  let truncated = Some(reservation_pr_conflicts(pull, candidate, "org/repo")) catch {
    _ => None
  }

  assert_true(truncated is None)
}

///|
test "reservation references require the complete issue number" {
  let key = "gh:org/repo#7"
  for
    value in [
      "Fixes #7", "Fixes org/repo#7", "https://github.com/org/repo/issues/7/",
    ] {
    assert_true(reference_text(value, key, "org/repo"))
  }
  for
    value in [
      "Fixes #70", "Fixes org/repo#70", "https://github.com/org/repo/issues/70",
    ] {
    assert_false(reference_text(value, key, "org/repo"))
  }
}

///|
test "reservation launch identity checks URL variants and rejects missing references" {
  let candidate = reservation_candidate(
    observe_policy(),
    "org/repo#7",
    "morning",
  )
  let bad_requests : Array[Json] = [
    {
      "taskId": "other",
      "documentRefs": ["https://github.com/org/repo/issues/7#issuecomment-123"],
    },
    {
      "taskId": "other",
      "documentRefs": ["https://github.com/org/repo/issues/7/?view=1#detail"],
    },
    {
      "taskId": "https://github.com/org/repo/issues/7",
      "documentRefs": ["/tmp/design.md"],
    },
    { "taskId": "other", "documentRefs": [] },
    { "taskId": "other", "documentRefs": [""] },
    { "taskId": "other", "documentRefs": ["   "] },
  ]

  for file in ["state.json", "pending.json"] {
    for request in bad_requests {
      let record : Json = { "request": request }
      let states = Json::object(
        Map::from_array([("/state/launch/example/" + file, record)]),
      )

      let rejected = try {
        reservation_launch_conflict(states, candidate)
        false
      } catch {
        _ => true
      }

      assert_true(rejected)
    }

    let other : Json = {
      "request": {
        "taskId": "https://github.com/org/repo/issues/70",
        "documentRefs": ["https://github.com/org/repo/issues/70?view=1#comment"],
      },
    }
    let states = Json::object(
      Map::from_array([("/state/launch/example/" + file, other)]),
    )
    reservation_launch_conflict(states, candidate)
  }
}
