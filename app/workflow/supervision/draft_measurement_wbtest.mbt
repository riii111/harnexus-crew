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
  }
}

///|
test "draft facts require a stable generation and creation after launch" {
  let url = "https://github.com/a/b/pull/1"
  let head = "1234567890123456789012345678901234567890"
  let valid : Json = {
    "url": Json::string(url),
    "state": "OPEN",
    "isDraft": true,
    "createdAt": "2024-01-01T00:00:02Z",
    "headRefOid": Json::string(head),
  }
  assert_eq(
    draft_observation_problem(valid, url, head, 1704067200000.0, true),
    "",
  )
  assert_eq(
    draft_observation_problem(valid, url, head, 1704067200000.0, false),
    "sources_changed",
  )
  assert_eq(
    draft_observation_problem(valid, url, head, 1704067202000.0, true),
    "creation_time_precision",
  )
  assert_eq(
    draft_observation_problem(valid, url, head, 1704067203000.0, true),
    "created_before_launch",
  )
  assert_eq(
    draft_observation_problem(valid, url, "other", 1704067200000.0, true),
    "pr_changed_or_not_draft",
  )
  assert_eq(
    draft_observation_problem(null, url, head, 1704067200000.0, true),
    "pr_details_unavailable",
  )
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
  let before_registration = measurement_result(
    "T",
    [initial, worker, selection],
    [measure_candidate(0, url, "verified")],
    false,
  )
  assert_true(
    before_registration
    is { "comparison": "match", "timing": "preauthorizedBefore", .. },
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
  assert_true(
    measurement_result(
      "T",
      [initial, selection],
      [{ "status": "unconfirmed", "reason": "pr_details_unavailable" }],
      false,
    )
    is {
      "comparison": "unconfirmed",
      "candidateStatus": "unavailable",
      "candidateReason": "pr_details_unavailable",
      ..
    },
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
test "a later failure for the selected PR does not erase its earlier observed candidate" {
  let url = "https://github.com/a/b/pull/1"
  let earlier = measure_candidate(1, url, "verified")
  let events = [
    measure_event(1, "parent", []),
    measure_event(2, "parent", [Json::string(url)]),
  ]
  let later : Json = {
    "status": "unconfirmed",
    "url": Json::string(url),
    "selectionBeforeRevision": 2,
    "reason": "pr_changed_or_not_draft",
  }
  assert_true(
    measurement_result("T", events, [earlier, later], false)
    is {
      "comparison": "match",
      "timing": "preauthorizedBefore",
      "candidateReason": "pr_changed_or_not_draft",
      ..
    },
  )
  let unknown : Json = {
    "status": "unconfirmed",
    "url": Json::string(url),
    "selectionBeforeRevision": null,
    "reason": "pr_changed_or_not_draft",
  }
  assert_true(
    measurement_result("T", events, [earlier, unknown], false)
    is { "comparison": "unconfirmed", "timing": "notApplicable", .. },
  )
  let other : Json = {
    "status": "unconfirmed",
    "url": "https://github.com/a/b/pull/2",
    "selectionBeforeRevision": 2,
    "reason": "pr_changed_or_not_draft",
  }
  assert_true(
    measurement_result("T", events, [earlier, other], false)
    is { "comparison": "unconfirmed", "timing": "notApplicable", .. },
  )
  let selection_with_gap = [
    measure_event(1, "parent", []),
    measure_event(3, "parent", [Json::string(url)]),
  ]
  assert_true(
    measurement_result("T", selection_with_gap, [earlier, later], false)
    is { "comparison": "unconfirmed", "timing": "notApplicable", .. },
  )
}

///|
test "a later ignored failure cannot replace the reason for an ambiguous candidate" {
  let url = "https://github.com/a/b/pull/1"
  let events = [
    measure_event(1, "parent", []),
    measure_event(2, "parent", [Json::string(url)]),
  ]
  let earlier = measure_candidate(1, url, "verified")
  let other : Json = {
    "status": "unconfirmed",
    "url": "https://github.com/a/b/pull/2",
    "reason": "pr_details_unavailable",
  }
  let later : Json = {
    "status": "unconfirmed",
    "url": Json::string(url),
    "selectionBeforeRevision": 2,
    "reason": "pr_changed_or_not_draft",
  }
  for evidence in [[earlier, other, later], [earlier, later, other]] {
    let result = measurement_result("T", events, evidence, false)
    assert_true(
      result
      is {
        "comparison": "unconfirmed",
        "reason": "pr_details_unavailable",
        "candidateReasons": [
          "pr_changed_or_not_draft",
          "pr_details_unavailable",
        ],
        ..
      },
      msg=result.stringify(),
    )
  }
}

///|
async test "retry accepts a revision written with the legacy target field" {
  let root = @testkit.scratch("draft-measurement-legacy")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let env = @environment.Env::new({ "HOME": root, "XDG_STATE_HOME": root })
  let state_path = "launch/state.json"
  let launches : Json = {
    "sessions": [
      {
        "threadId": "w",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
        "statePath": Json::string(state_path),
      },
    ],
  }
  let raw : Json = { "launch/state.json": { "draftMeasurementVersion": 2 } }
  let input : Json = {
    "parentThreadId": "p",
    "generation": "g",
    "taskId": "T",
    "workerThreadId": "w",
    "payload": { "target": "merge", "expectedPullRequests": [] },
  }
  let directory = measurement_directory(env, "p", "g", "T")
  @store.save_json(
    "\{directory}/revision-1.json",
    {
      "parent": "p",
      "generation": "g",
      "task": "T",
      "worker": "w",
      "revision": 1,
      "role": "parent",
      "selection": [],
      "target": "merge",
    },
    exclusive=true,
  )
  record_draft_measurement(input, { "revision": 1 }, "p", env, (launches, raw))
  assert_true(@store.read_json_or_null("\{directory}/conflict-1.json") is Null)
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
    "draftMeasurementVersion": 2,
    "draftMeasurementStartedAt": 1704067200000,
    "request": {
      "taskId": "T",
      "report": { "target": "merge", "expectedPullRequests": [] },
    },
  }
  @store.save_json(path, launch, exclusive=false)
  let url = "https://github.com/a/b/pull/1"
  let measurement_dir = measurement_directory(env, "p", "g", "T")
  let fixtures : Array[(String, Json)] = [
    ("revision-1.json", { "revision": 1, "role": "parent", "selection": [] }),
    ("revision-2.json", { "revision": 2, "role": "worker", "selection": null }),
    (
      "revision-3.json",
      { "revision": 3, "role": "parent", "selection": [Json::string(url)] },
    ),
    (
      "candidate-first.json",
      {
        "status": "observed",
        "url": Json::string(url),
        "revision": 2,
        "permission": "absent",
        "orderProven": true,
      },
    ),
  ]
  for (name, event) in fixtures {
    guard event is Object(fields) else { abort("fixture") }
    let record = fields.copy()
    record["parent"] = "p"
    record["generation"] = "g"
    record["task"] = "T"
    record["worker"] = "w"
    @store.save_json(
      "\{measurement_dir}/\{name}",
      Json::object(record),
      exclusive=true,
    )
  }
  let aggregate = draft_measurements("p", "g", env)
  assert_true(
    aggregate is { "counts": { "match": 1, "noPermissionBefore": 1, .. }, .. },
  )
  let other_path = "\{measurement_dir}/candidate-other.json"
  let later_path = "\{measurement_dir}/candidate-later.json"
  @store.save_json(
    other_path,
    {
      "parent": "p",
      "generation": "g",
      "task": "T",
      "worker": "w",
      "status": "unconfirmed",
      "url": "https://github.com/a/b/pull/2",
      "reason": "pr_details_unavailable",
    },
    exclusive=true,
  )
  @store.save_json(
    later_path,
    {
      "parent": "p",
      "generation": "g",
      "task": "T",
      "worker": "w",
      "status": "unconfirmed",
      "url": Json::string(url),
      "selectionBeforeRevision": 3,
      "reason": "pr_changed_or_not_draft",
    },
    exclusive=true,
  )
  let failures = draft_measurements("p", "g", env)
  assert_true(
    failures
    is {
      "reasons": { "pr_details_unavailable": 1, .. },
      "candidateReasons": {
        "pr_details_unavailable": 1,
        "pr_changed_or_not_draft": 1,
        ..
      },
      ..
    },
  )
  @store.remove_record(other_path)
  @store.remove_record(later_path)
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
