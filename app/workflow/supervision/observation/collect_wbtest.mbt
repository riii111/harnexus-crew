///|
const URL : String = "https://github.com/a/b/pull/1"

///|
fn launch(task : String, worker : String) -> Json {
  {
    "kind": "launch",
    "taskId": Json::string(task),
    "threadId": Json::string(worker),
    "pending": null,
    "autonomyBound": true,
  }
}

///|
fn spec(worker : String, prs~ : Array[Json] = []) -> Json {
  {
    "worker": Json::string(worker),
    "acknowledged": false,
    "prs": Json::array(prs),
    "prsKnown": true,
  }
}

///|
fn fixture(
  sessions : Array[Json],
  watches~ : Array[Json] = [],
  after~ : Json = ["a/b"],
  generation~ : String = "g",
  revoked~ : Bool = false,
  state_generation~ : String = "g",
  status~ : String = "completed",
  fail_progress~ : Bool = false,
  expected~ : String = "w",
) -> Query {
  let mut reads = 0

  (argv, payload) => {
    match (argv, payload) {
      (["harnexus", "observer", "parents", "o"], None) => {
        reads += 1
        let repos : Json = if reads == 1 { ["a/b"] } else { after }
        {
          "outcome": "done",
          "parents": [
            {
              "threadId": "p",
              "generation": Json::string(
                if revoked && reads > 1 {
                  "new"
                } else {
                  generation
                },
              ),
              "repositories": repos,
            },
          ],
        }
      }
      (["harnexus-crew", "state", "--parent", "p", "--generation", "g"], None) => {
        guard reads == 1 else { abort("missing authorization") }
        {
          "parentThreadId": "p",
          "autonomyGeneration": Json::string(state_generation),
          "sessions": Json::array(sessions),
        }
      }
      (["harnexus-crew", "watch", "--status"], None) =>
        { "prs": Json::array(watches) }
      (
        ["harnexus", "observer", "progress", "o"],
        Some(
          {
            "threadId": "p",
            "generation": "g",
            "childThreadId": String(child),
            ..
          }
        ),
      ) if child == expected => {
        if fail_progress {
          @failure.fail("missing progress")
        }

        {
          "outcome": "done",
          "observedAt": 1000000,
          "childThreadId": Json::string(child),
          "turnId": "t",
          "status": Json::string(status),
        }
      }
      (["gh-loupe", "pr", "overview", url], None) if url == URL =>
        {
          "schemaVersion": 1,
          "data": {
            "pullRequest": {
              "url": Json::string(URL),
              "state": "OPEN",
              "headRefOid": "h",
              "mergeStateStatus": "CLEAN",
            },
            "checks": {
              "required": 1,
              "passed": 0,
              "pending": 0,
              "failed": 1,
              "all": { "total": 1, "passed": 0, "pending": 0, "failed": 1 },
            },
            "reviewThreads": { "unresolved": 0 },
          },
        }
      (["gh-loupe", "pr", "reviews", url], None) if url == URL =>
        { "schemaVersion": 1, "data": { "reviews": [] } }
      _ => abort("unexpected observation")
    }
  }
}

///|
async fn observe(run : Query, tasks : Json) -> Json raise @failure.TaskFailed {
  field(
    collect(
      run,
      observer="o",
      parent="p",
      generation="g",
      tasks~,
      automatic=true,
      clock=() => 1000.0,
    ),
    "targets",
  )
}

///|
async test "authorization before and after collection and unauthorized watched PRs fail globally" {
  let sessions = [launch("team", "w")]
  for
    (run, reason) in [
      (
        fixture(sessions, generation="other"),
        "parent or generation is not authorized",
      ),
      (
        fixture(sessions, revoked=true),
        "parent or generation is not authorized",
      ),
      (
        fixture(sessions, state_generation="other"),
        "crew state identity mismatch",
      ),
      (fixture(sessions, after=[]), "authorized repositories changed"),
      (fixture(sessions, after=null), "authorized repositories unavailable"),
      (
        fixture(sessions, watches=[
          { "worker": "w", "pr": "https://github.com/out/side/pull/2" },
        ]),
        "PR is outside the authorized repositories",
      ),
    ] {
    let message = try {
      ignore(observe(run, { "team": spec("w") }))
      ""
    } catch {
      e => e.message()
    }

    assert_eq(message, reason)
  }
}

///|
async test "partial scope gaps preserve the other worker and CI failure without probing the ambiguous task" {
  let other = launch("team:42", "other")
  let watches : Array[Json] = [
    {
      "worker": "w",
      "pr": Json::string(URL),
      "status": "watching",
      "checkedAt": "1970-01-01T00:16:40Z",
      "pending": 0,
      "followUp": 0,
      "handingOver": false,
    },
    { "worker": "other", "pr": "https://github.com/out/side/pull/2" },
  ]
  for
    (group, registration, reason) in [
      ([], spec("other"), "session_missing"),
      ([other], spec("wrong"), "worker_mismatch"),
      ([other, other], spec("other"), "task_ambiguous"),
    ] {
    let tasks : Map[String, Json] = { "team": spec("w") }

    if registration != Json::null() {
      tasks["team:42"] = registration
    }

    group.push(launch("team", "w"))
    let result = observe(fixture(group, watches~), Json::object(tasks))
    assert_eq(field(result, "scope:team:42"), {
      "issues": [Json::string(reason)],
    })
    assert_true(
      field(result, "launch:team:w")
      is { "turn": "completed", "complete": false, .. },
    )
    let pr = field(result, "pr:team:\{URL}")
    assert_eq(field(pr, "observedAt"), @json.to_json(1000))
    assert_eq(field(pr, "issues"), [Json::string("ci_failed:\{URL}:h")])
  }
}

///|
async test "unregistered confirmed worker remains observable when PRs are unknown" {
  let result = observe(fixture([launch("team", "w")]), {})

  assert_eq(field(result, "scope:team"), { "issues": ["prs_unconfirmed"] })
  assert_true(field(result, "launch:team:w") is { "turn": "completed", .. })
}

///|
async test "ambiguous and unconfirmed launches are not discovered" {
  let pending : Json = {
    "kind": "launch",
    "taskId": "team",
    "threadId": "w",
    "pending": "sending",
    "autonomyBound": true,
  }

  for sessions in [[launch("team", "w"), launch("team", "w")], [pending]] {
    let result = observe(fixture(sessions), {})
    assert_true(field(result, "launch:team:w") is Null)
    assert_true(field(result, "scope:team") is { "issues": Array(_), .. })
  }
}

///|
async test "acceptance is bound to the current worker" {
  let result = collect(
    fixture([launch("team", "w")]),
    observer="o",
    parent="p",
    generation="g",
    tasks={},
    acceptances={ "team": { "worker": "other" } },
    clock=() => 1000.0,
  )

  assert_eq(field(field(result, "targets"), "scope:team"), {
    "issues": ["acceptance_mismatch"],
  })
  assert_true(field(field(result, "targets"), "launch:team:w") is Null)
}

///|
async test "a manifest-only PR exposes CI failure even without a watch" {
  let result = observe(fixture([launch("team", "w")]), {
    "team": spec("w", prs=[Json::string(URL)]),
  })
  let pr = field(result, "pr:team:\{URL}")

  assert_eq(field(pr, "issues"), [
    Json::string("pr_watch_unavailable:\{URL}"),
    Json::string("ci_failed:\{URL}:h"),
  ])
}

///|
async test "pending and missing binding survive failed progress" {
  let session : Json = {
    "taskId": "team",
    "kind": "launch",
    "threadId": "w",
    "autonomyBound": false,
    "pending": "sent",
  }
  let result = observe(fixture([session], fail_progress=true), {
    "team": spec("w"),
  })

  assert_eq(field(result, "launch:team:w"), {
    "progress": null,
    "complete": false,
    "turn": null,
    "issues": ["crew_pending", "binding_unconfirmed"],
  })
}

///|
test "progress identity and inclusive time window" {
  for
    (at, valid) in [
      (879999, false),
      (880000, true),
      (1030000, true),
      (1030001, false),
    ] {
    let response : Json = {
      "childThreadId": "w",
      "outcome": "done",
      "turnId": "turn",
      "status": "inProgress",
      "observedAt": @json.to_json(at),
      "progressToken": "x",
    }
    assert_eq(
      target_from_progress("w", response, 1000000).1 is String(_),
      valid,
    )
    assert_eq(target_from_progress("other", response, 1000000).0, Json::null())
  }
  let running : Json = {
    "childThreadId": "w",
    "outcome": "done",
    "turnId": "t",
    "status": "inProgress",
    "observedAt": 1,
  }

  assert_eq(
    target_from_progress("w", running, 1),
    (Json::string("inProgress"), Json::null()),
  )
  assert_false(integer(@json.parse("1.0", preserve_number_repr=true)))
}

///|
async test "failed and interrupted turns stay visible and do not finish the task" {
  for status in ["failed", "interrupted"] {
    let result = observe(fixture([launch("team", "w")], status~), {
      "team": spec("w"),
    })
    let target = field(result, "launch:team:w")
    assert_eq(field(target, "issues"), [Json::string(status)])
    assert_true(target is { "complete": false, "progress": String(_), .. })
  }
}
