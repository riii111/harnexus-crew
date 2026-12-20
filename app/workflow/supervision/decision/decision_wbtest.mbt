///|
fn check(
  previous : Json,
  now : Double,
  targets : Json?,
  known~ : Array[(String, String)] = [],
) -> Survey raise @failure.TaskFailed {
  survey(
    { "parent": "p", "generation": "g", "tasks": { "team": {}, "team:42": {} } },
    { "decision": previous },
    targets,
    now,
    known,
  )
}

///|
fn worker(progress : String, complete~ : Bool = false) -> Json? {
  Some({
    "launch:team:w": {
      "progress": Json::string(progress),
      "complete": Json::boolean(complete),
      "issues": [],
    },
  })
}

///|
test "stall threshold and opaque progress tokens" {
  let first = check(null, 0, worker("a"))

  for at in [3599.0, 3600.0, 3601.0] {
    let result = check(first.decision, at, worker("a"))
    assert_eq(
      result.findings,
      if at < 3600 {
        []
      } else {
        [("launch:team:w", "stalled")]
      },
    )
  }

  assert_eq(check(first.decision, 3601, worker("a", complete=true)).findings, [])
  assert_eq(check(first.decision, 3601, worker("b")).findings, [])
  let quoted = check(null, 0, worker("\"a\""))

  assert_eq(check(quoted.decision, 3601, worker(" \"a\"")).findings, [])
  let unrelated = check(null, 0, worker("[1, 2]"))

  assert_eq(check(unrelated.decision, 3601, worker("[1,2]")).findings, [])
}

///|
test "review clocks compare nested samples but do not parse the token" {
  fn review(progress : String) -> Json? {
    Some({
      "review:team:r": {
        "progress": Json::string(progress),
        "complete": false,
        "issues": [],
      },
    })
  }

  let legacy = review(
    (
      #|["b", "h", "[\"\\u65e5\", \"inProgress\", \"[1, 2]\"]"]
    ),
  )
  let current = review(
    (
      #|["b","h","[\"日\",\"inProgress\",\"[1, 2]\"]"]
    ),
  )
  let changed = review(
    (
      #|["b","h","[\"日\",\"inProgress\",\"[1,2]\"]"]
    ),
  )
  let before = check(null, 0, legacy)

  assert_eq(check(before.decision, 3600, current).findings, [
    ("review:team:r", "stalled"),
  ])
  assert_eq(check(before.decision, 3600, changed).findings, [])
}

///|
test "missing scope holds only its own findings and clock" {
  let first = check(null, 0, worker("x"))
  let known = [
    ("launch:team:w", "failed"),
    ("scope:team", "prs_unconfirmed"),
    ("launch:team:42:w", "interrupted"),
  ]
  let gap = check(
    first.decision,
    3500,
    Some({
      "scope:team": { "issues": ["prs_unconfirmed"] },
      "launch:team:42:w": {
        "issues": ["failed", "binding_unconfirmed", "failed"],
        "progress": "y",
        "complete": false,
      },
    }),
    known~,
  )

  assert_true(
    gap.targets is Some(Object(map)) &&
    map.length() == 1 &&
    map.contains("launch:team:42:w"),
  )
  assert_eq(gap.findings, [
    ("launch:team:42:w", "binding_unconfirmed"),
    ("launch:team:42:w", "failed"),
    ("scope:team", "prs_unconfirmed"),
  ])
  assert_eq(unconfirmed(known, gap.uncertain_targets), [known[0]])
  assert_eq(check(gap.decision, 3600, worker("x")).findings, [
    ("launch:team:w", "stalled"),
  ])
  assert_eq(
    owner("pr:team:42:https://github.com/a/b/pull/1", []),
    (Some("pr"), Some("team:42"), Some("https://github.com/a/b/pull/1")),
  )
}

///|
test "PR facts, watch registration and child progress have independent gaps" {
  let first = check(null, 0, worker("x"))
  let gap = check(
    first.decision,
    3599,
    Some({
      "pr:team:u": { "issues": ["pr_unavailable:u"], "progress": null },
      "pr:team:v": {
        "issues": ["pr_watch_unavailable:v"],
        "progress": "y",
        "complete": true,
      },
      "launch:team:w": { "issues": ["crew_pending"], "progress": null },
    }),
  )

  assert_eq(gap.findings, [
    ("launch:team:w", "crew_pending"),
    ("launch:team:w", "unavailable"),
    ("pr:team:u", "pr_unavailable:u"),
    ("pr:team:v", "pr_watch_unavailable:v"),
  ])
  let known = [
    ("pr:team:u", "ci_failed:u:h"),
    ("pr:team:u", "pr_notice_pending:u"),
    ("pr:team:v", "ci_failed:v:h"),
    ("pr:team:v", "pr_notice_pending:v"),
    ("launch:team:w", "stalled"),
    ("launch:team:w", "binding_unconfirmed"),
  ]

  assert_eq(unconfirmed(known, gap.uncertain_targets), [
    known[0],
    known[3],
    known[4],
  ])
  assert_eq(check(gap.decision, 3600, worker("x")).findings, [])
}

///|
test "history outage can independently hold receipts without duplicating findings" {
  let known = [
    ("receipt:e", "unknown"),
    ("history", "unavailable"),
    ("observer", "collection_unavailable"),
    ("launch:team:w", "failed"),
  ]
  let first = check(null, 0, worker("x"))
  let gap = check(first.decision, 3599, None, known~)

  assert_eq(gap.targets, None)
  assert_eq(gap.decision, first.decision)
  assert_eq(carried(unconfirmed(known, gap.uncertain_targets), gap.findings), [
    known[3],
  ])
  gap.uncertain_targets["receipt:e"] = None
  gap.uncertain_targets["history"] = None
  gap.findings.push(("history", "unavailable"))

  assert_eq(carried(unconfirmed(known, gap.uncertain_targets), gap.findings), [
    known[0],
    known[3],
  ])
  assert_eq(check(gap.decision, 3600, worker("x")).findings, [
    ("launch:team:w", "stalled"),
  ])
}

///|
test "previous parent, generation and observation time must match" {
  let cases : Array[Json] = [
    { "parent": "p", "generation": "old", "observed_at": 0, "targets": {} },
    { "parent": "other", "generation": "g", "observed_at": 0, "targets": {} },
    { "parent": "p", "generation": "g", "observed_at": 2, "targets": {} },
  ]

  for previous in cases {
    let rejected = try {
      ignore(check(previous, 1, worker("x")))
      false
    } catch {
      @failure.TaskFailed(_) => true
    }

    assert_true(rejected)
  }
}
