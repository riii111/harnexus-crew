///|
const URL : String = "https://github.com/a/b/pull/1"

///|
fn watch(status~ : String = "watching", pending~ : Json = 0) -> Json {
  {
    "pr": Json::string(URL),
    "status": Json::string(status),
    "reason": null,
    "pending": pending,
    "followUp": 0,
    "handingOver": false,
    "checkedAt": "1970-01-01T09:00:01.125+09:00",
  }
}

///|
fn overview(
  head~ : String = "head",
  state~ : String = "OPEN",
  merge~ : String = "CLEAN",
  draft~ : Bool = false,
  failed~ : Int32 = 0,
  pending~ : Int32 = 1,
  threads~ : Int32 = 0,
  total~ : Int32 = 2,
) -> Json {
  {
    "pullRequest": {
      "url": Json::string(URL),
      "state": Json::string(state),
      "headRefOid": Json::string(head),
      "mergeStateStatus": Json::string(merge),
      "baseRefOid": "base",
      "isDraft": Json::boolean(draft),
      "reviewDecision": "REVIEW_REQUIRED",
    },
    "checks": {
      "required": @json.to_json(failed + pending),
      "passed": 0,
      "pending": @json.to_json(pending),
      "failed": @json.to_json(failed),
      "all": {
        "total": @json.to_json(total),
        "passed": 0,
        "failed": @json.to_json(failed),
        "pending": @json.to_json(2 - failed),
      },
    },
    "reviewThreads": { "unresolved": @json.to_json(threads) },
  }
}

///|
async test "a draft state change during observation is unavailable" {
  let calls = []
  let result = Some(
    report_observation(
      fake(calls, [
        overview(draft=true),
        { "reviews": [] },
        overview(draft=false),
      ]),
      URL,
      ["a/b"],
    ),
  ) catch {
    _ => None
  }

  assert_true(result is None)
}

///|
fn fake(calls : Array[String], replies : Array[Json]) -> Query {
  (argv, payload) => {
    guard argv is ["gh-loupe", "pr", command, url] &&
      url == URL &&
      payload is None else {
      abort("unexpected query")
    }
    calls.push(command)
    guard calls.length() <= replies.length() else { abort("extra query") }
    let data = replies[calls.length() - 1]
    if data is Null {
      @failure.fail("unavailable")
    }

    { "schemaVersion": 1, "data": data }
  }
}

///|
async test "condition references distinguish non-PR, outside grant and unreadable without probing unauthorized URLs" {
  let calls = []
  let run = fake(calls, [null, overview()])
  for
    bad in [
      URL + "0/",
      URL + "?q",
      "https://github.com/a/b/pull/01",
      "https://github.com/a/b/pull/0",
      "https://github.com/a/b/pull/",
      "other",
    ] {
    assert_eq(pr_reference(run, bad, ["a/b"], 1), None)
  }

  assert_eq(
    pr_reference(run, URL, [], 1),
    Some({
      "pr": Json::string(URL),
      "observedAt": 1,
      "unavailable": "outside_repositories",
    }),
  )
  let refused = Some(pr_observation(run, watch(), ["a/c"], 1)) catch {
    _ => None
  }

  assert_true(refused is None)
  assert_eq(calls, [])
  assert_eq(
    pr_reference(run, URL, ["A/B"], 1),
    Some({
      "pr": Json::string(URL),
      "observedAt": 1,
      "unavailable": "unreadable",
    }),
  )
  assert_eq(
    pr_reference(run, URL, ["a/b"], 2),
    Some({
      "pr": Json::string(URL),
      "observedAt": 2,
      "state": "OPEN",
      "head": "head",
    }),
  )
  assert_eq(calls, ["overview", "overview"])
}

///|
async test "watch is fresh at ages zero through 600, including a fractional timestamp with offset" {
  for
    (age, fresh) in [
      (-1, false),
      (0, true),
      (599, true),
      (600, true),
      (601, false),
    ] {
    let calls = []
    let result = pr_observation(
      fake(calls, [overview(), { "reviews": [] }, overview()]),
      watch(),
      ["a/b"],
      1.125 + age.to_double(),
    )
    assert_eq(calls, ["overview", "reviews", "overview"])

    let expected : Json = if fresh {
      []
    } else {
      [Json::string("pr_watch_unavailable:\{URL}")]
    }

    assert_eq(@jsonio.field(result, "issues"), expected)
    assert_true(
      result
      is {
        "complete": True,
        "progress": String(_),
        "pr": {
          "checks": { "required": 1, .. },
          "allChecks": { "total": 2, .. },
          "reviews": [],
          "base": "base",
          "draft": False,
          "reviewDecision": "REVIEW_REQUIRED",
          ..
        },
        ..
      },
    )
  }

  assert_eq(@timestamp.parse("2024-02-29T00:00:00Z"), Some(1709164800.0))
  for
    invalid in [
      "2023-02-29T00:00:00Z", "2024-02-29T00:00:00", "1970-01-01T00:00:00+24:00",
      "1970-01-01T00:00:00.Z",
    ] {
    assert_eq(@timestamp.parse(invalid), None)
  }
}

///|
async test "an unstable head, check or thread count discards findings but retains the watch notice" {
  let first = overview(failed=1)
  for
    last in [
      overview(head="new", failed=1),
      overview(),
      overview(failed=1, threads=1),
      overview(failed=1, total=3),
      Json::null(),
    ] {
    let result = pr_observation(
      fake([], [first, { "reviews": [] }, last]),
      watch(pending=1),
      ["a/b"],
      2,
    )
    let expected : Json = {
      "complete": true,
      "pr": null,
      "progress": null,
      "issues": [
        Json::string("pr_notice_pending:\{URL}"),
        Json::string("pr_unavailable:\{URL}"),
      ],
    }
    assert_eq(result, expected)
  }
}

///|
async test "unreadable reviews alone preserve conflicts, failed CI and unresolved IDs" {
  let data = overview(failed=1, threads=1, merge="DIRTY")
  for
    reviews in [
      Json::null(),
      { "reviews": [], "truncated": true },
      { "reviews": [{ "state": "APPROVED", "author": "a" }] },
    ] {
    let calls = []
    let result = pr_observation(
      fake(calls, [data, { "reviewThreads": [{ "id": "id" }] }, reviews, data]),
      watch(),
      ["a/b"],
      2,
    )
    assert_eq(calls, ["overview", "review-threads", "reviews", "overview"])
    assert_true(
      result is { "pr": { "reviews": Null, "unresolvedThreads": 1, .. }, .. },
    )
    assert_eq(
      @jsonio.field(result, "issues"),
      @json.to_json([
        "pr_conflict:\{URL}:head",
        "ci_failed:\{URL}:head",
        "review_unresolved:\{URL}:id",
      ]),
    )
  }
}

///|
async test "invalid check totals and unavailable thread IDs stop before reviews" {
  for
    responses in [
      [overview(total=1)],
      [overview(threads=1), { "reviewThreads": [] }],
      [overview(threads=1), { "reviewThreads": [{ "id": null }] }],
      [Json::null()],
    ] {
    let result = pr_observation(fake([], responses), watch(), ["a/b"], 2)
    assert_eq(
      @jsonio.field(result, "issues"),
      @json.to_json(["pr_unavailable:\{URL}"]),
    )
    assert_true(result is { "pr": Null, "progress": Null, .. })
  }
}

///|
async test "ended watches only cover closed PRs and optional checks cannot prove required CI" {
  for state in ["OPEN", "MERGED", "CLOSED"] {
    let data = overview(state~, pending=0)
    let result = pr_observation(
      fake([], [data, { "reviews": [] }, data]),
      watch(status="ended"),
      ["a/b"],
      602,
    )

    let issue = if state == "OPEN" {
      "pr_watch_unavailable:\{URL}"
    } else {
      "pr_\{state.to_lower()}:\{URL}:head"
    }

    assert_eq(
      @jsonio.field(result, "issues"),
      @json.to_json([issue, "ci_unknown:\{URL}:head"]),
    )
  }
}

///|
async test "invalid watch counts do not hide independently observed PR facts" {
  for
    pending in [
      @json.parse("0.0", preserve_number_repr=true),
      Json::boolean(false),
      Json::number(-1),
    ] {
    let result = pr_observation(
      fake([], [overview(), { "reviews": [] }, overview()]),
      watch(pending~),
      ["a/b"],
      2,
    )
    assert_true(
      result
      is { "issues": [String(first), ..], "pr": { "head": "head", .. }, .. } &&
      first == "pr_watch_unavailable:\{URL}",
    )
  }
}

///|
test "comments preserve the latest stance, and anonymous reviewers stay separate" {
  let reviews = submitted_reviews(
    {
      "reviews": [
        {
          "author": "early",
          "state": "APPROVED",
          "commitOid": "old",
          "submittedAt": "then",
        },
        {
          "author": "present",
          "state": "CHANGES_REQUESTED",
          "commitOid": "old",
        },
        { "author": "early", "state": "COMMENTED", "commitOid": "head" },
        { "author": "withdrawn", "state": "APPROVED", "commitOid": "head" },
        { "author": "withdrawn", "state": "DISMISSED", "commitOid": "head" },
        { "author": "present", "state": "APPROVED", "commitOid": "head" },
        { "author": null, "state": "APPROVED", "commitOid": null },
        { "author": null, "state": "CHANGES_REQUESTED", "commitOid": "head" },
      ],
    },
    "head",
  )
  let expected : Json = [
    {
      "author": "early",
      "status": "approved_outdated",
      "commit": "old",
      "submittedAt": "then",
    },
    {
      "author": "present",
      "status": "approved_current",
      "commit": "head",
      "submittedAt": null,
    },
    {
      "author": "withdrawn",
      "status": "dismissed",
      "commit": "head",
      "submittedAt": null,
    },
    {
      "author": null,
      "status": "approved_commit_unknown",
      "commit": null,
      "submittedAt": null,
    },
    {
      "author": null,
      "status": "changes_requested",
      "commit": "head",
      "submittedAt": null,
    },
  ]

  assert_eq(reviews, expected)
}
