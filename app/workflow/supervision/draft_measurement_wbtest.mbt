///|
fn measure_event(revision : Int32, role : String, selection : Json) -> Json {
  {
    "revision": Json::number(revision.to_double()),
    "role": Json::string(role),
    "selection": selection,
  }
}

///|
fn measure_candidate(
  revision : Int32,
  url : String,
  permission : String,
  ordered~ : Bool = true,
) -> Json {
  {
    "revision": Json::number(revision.to_double()),
    "url": Json::string(url),
    "status": "observed",
    "orderProven": Json::boolean(ordered),
    "permission": Json::string(permission),
    "apiCalls": 0,
  }
}

///|
test "candidate comparison and timing are independent" {
  let url = "https://github.com/a/b/pull/1"
  let initial = measure_event(1, "parent", [])
  let worker = measure_event(2, "worker", null)
  let selection = measure_event(3, "parent", [Json::string(url)])
  let before = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(2, url, "absent")],
    false,
  )
  assert_true(
    before is { "comparison": "match", "timing": "noPermissionBefore", .. },
  )
  let authorized = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(2, url, "verified")],
    false,
  )
  assert_true(
    authorized is { "comparison": "match", "timing": "preauthorizedBefore", .. },
  )
  let unverified = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(2, url, "unverified")],
    false,
  )
  assert_true(
    unverified
    is { "comparison": "match", "timing": "permissionUnverifiedBefore", .. },
  )
  let later = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(4, url, "absent")],
    false,
  )
  assert_true(
    later is { "comparison": "match", "timing": "afterOrUnknown", .. },
  )
  let uncertain = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(2, url, "absent", ordered=false)],
    false,
  )
  assert_true(
    uncertain is { "comparison": "match", "timing": "afterOrUnknown", .. },
  )
  let different = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(2, "https://github.com/a/b/pull/2", "absent")],
    false,
  )
  assert_true(
    different is { "comparison": "different", "timing": "notApplicable", .. },
  )
}

///|
test "missing revisions, absent observations and duplicate evidence are explicit" {
  let url = "https://github.com/a/b/pull/1"
  let initial = measure_event(1, "parent", [])
  let selection = measure_event(3, "parent", [Json::string(url)])
  let candidate = measure_candidate(2, url, "absent")
  let gap = measurement_result("T", [initial, selection], [candidate], false)
  assert_true(
    gap
    is {
      "comparison": "match",
      "timing": "afterOrUnknown",
      "reason": "revision_gap",
      ..
    },
  )
  assert_true(
    measurement_result("T", [], [], false)
    is { "comparison": "unconfirmed", "reason": "revision_gap", .. },
  )
  assert_true(
    measurement_result("T", [initial], [], false)
    is { "comparison": "unselected", "reason": "selection_not_observed", .. },
  )
  assert_true(
    measurement_result("T", [initial, selection], [], false)
    is { "comparison": "unconfirmed", "reason": "candidate_not_observed", .. },
  )
  let repeated = measurement_result(
    "T",
    [initial, measure_event(2, "worker", null), selection],
    [candidate, candidate],
    false,
  )
  assert_true(repeated is { "comparison": "match", .. })
  let multiple = measurement_result(
    "T",
    [initial, selection],
    [candidate, measure_candidate(2, "https://github.com/a/b/pull/2", "absent")],
    false,
  )
  assert_true(
    multiple
    is { "comparison": "unconfirmed", "reason": "multiple_candidates", .. },
  )
  assert_true(
    measurement_result("T", [initial, selection], [candidate], true)
    is { "comparison": "unconfirmed", "reason": "conflicting_records", .. },
  )
}

///|
async test "saved report revisions and existing PR observations can be compared after a generation changes" {
  let root = @testkit.scratch("draft-measurement")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
  let directory = @store.state_directory(env.state_root(), "launch", "fixture")
  let path = "\{directory}/state.json"
  let launch : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "autonomyBound": true,
    "threadId": "w",
    "draftMeasurementVersion": 1,
    "request": {
      "taskId": "T",
      "report": { "target": "merge", "expectedPullRequests": [] },
    },
  }
  @store.save_json(path, launch, exclusive=false)
  let url = "https://github.com/a/b/pull/1"
  let head = "1234567890123456789012345678901234567890"
  let parent : Json = { "target": "merge", "expectedPullRequests": [] }
  let worker : Json = {
    "pullRequests": [Json::string(url)],
    "heads": { "https://github.com/a/b/pull/1": Json::string(head) },
  }
  fn input(revision : Int32, payload : Json) -> Json {
    {
      "parentThreadId": "p",
      "generation": "g",
      "taskId": "T",
      "workerThreadId": "w",
      "expectedRevision": Json::number((revision - 1).to_double()),
      "payload": payload,
    }
  }
  record_draft_measurement(input(1, parent), { "revision": 1 }, "p", env)
  record_draft_measurement(input(2, worker), { "revision": 2 }, "w", env)
  let shown_launch : Json = {
    "kind": "launch",
    "taskId": "T",
    "threadId": "w",
    "statePath": Json::string(path),
    "pending": null,
    "autonomyBound": true,
    "recordConflict": false,
  }
  let review : Json = {
    "kind": "review",
    "taskId": "T",
    "workerThreadId": "w",
    "head": Json::string(head),
    "prUrl": Json::string(url),
    "pending": null,
    "autonomyBound": true,
    "recordConflict": false,
  }
  let raw : Map[String, Json] = Map([(path, launch)])
  let observations : Map[String, Json] = Map([
    (
      url,
      { "pr": { "head": Json::string(head), "state": "OPEN", "draft": true } },
    ),
  ])
  let data : Json = {
    "parent": "p",
    "generation": "g",
    "sessions": { "sessions": [shown_launch, review] },
    "raw": Json::object(raw),
    "reports": [
      {
        "taskId": "T",
        "workerThreadId": "w",
        "revision": 2,
        "parentPayload": parent,
        "workerPayload": worker,
      },
    ],
    "observations": Json::object(observations),
    "tasks": [],
  }
  record_draft_observations(env, data)
  record_draft_observations(env, data)
  record_draft_measurement(
    input(3, { "target": "merge", "expectedPullRequests": [Json::string(url)] }),
    { "revision": 3 },
    "p",
    env,
  )
  let aggregate = draft_measurements("p", "g", env)
  assert_true(
    aggregate
    is {
      "counts": { "match": 1, "noPermissionBefore": 1, .. },
      "cost": { "storedObservations": 1, "additionalApiCalls": 0, .. },
      ..
    },
  )
  let next = draft_measurements("p", "other", env)
  assert_true(next is { "tasks": [], .. })
  for
    (name, bound) in [
      ("false", Json::boolean(false)),
      ("unknown", Json::null()),
    ] {
    let unbound = @store.state_directory(env.state_root(), "launch", name)
    guard launch is Object(original) else { abort("fixture") }
    let copy = original.copy()
    copy["autonomyBound"] = bound
    copy["threadId"] = Json::string(name)
    @store.save_json(
      "\{unbound}/state.json",
      Json::object(copy),
      exclusive=false,
    )
    let current = draft_measurements("p", "g", env)
    assert_true(
      current
      is {
        "tasks": [{ "comparison": "match", .. }],
        "counts": { "match": 1, .. },
        ..
      },
    )
    copy["autonomyGeneration"] = "other"
    @store.save_json(
      "\{unbound}/state.json",
      Json::object(copy),
      exclusive=false,
    )
    let only_unbound = draft_measurements("p", "other", env)
    assert_true(only_unbound is { "tasks": [], .. })
    copy["autonomyGeneration"] = "g"
    @store.save_json(
      "\{unbound}/state.json",
      Json::object(copy),
      exclusive=false,
    )
  }
  let duplicate = @store.state_directory(
    env.state_root(),
    "launch",
    "duplicate",
  )
  @store.save_json("\{duplicate}/state.json", launch, exclusive=false)
  let ambiguous = draft_measurements("p", "g", env)
  assert_true(
    ambiguous
    is {
      "tasks": [
        { "comparison": "unconfirmed", "reason": "conflicting_records", .. },
      ],
      "counts": { "unconfirmed": 1, .. },
      ..
    },
  )
}
