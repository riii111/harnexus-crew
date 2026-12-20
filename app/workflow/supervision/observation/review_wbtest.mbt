///|
fn review(status : String) -> Json {
  {
    "kind": "review",
    "taskId": "team",
    "workerThreadId": "w",
    "threadId": "r",
    "pending": null,
    "autonomyBound": true,
    "base": "b",
    "head": "h",
    "round": 2,
    "prUrl": Json::string(URL),
    "returnDelivery": { "status": Json::string(status), "eventId": "second" },
    "documentRefs": ["/dev/null", "/dev/null/missing", "relative"],
    "impact": {
      "topics": {
        "protection": { "applies": false },
        "spillover": { "applies": true, "basis": "reason" },
      },
      "conditions": [
        { "id": "done", "refs": [Json::string(URL)] },
        {
          "id": "next",
          "when": "before_merge",
          "owner": "worker",
          "refs": [
            "note",
            Json::string(URL),
            "https://github.com/out/side/pull/1",
          ],
        },
      ],
    },
  }
}

///|
test "manual acceptance binds both commits, reviewer and request even on a repeated head" {
  let completed = Json::string("completed")
  let manual : Json = {
    "base": "b",
    "head": "h",
    "reviewer": "r",
    "returnEventId": "second",
  }
  for
    (status, automatic, basis, reconcile) in [
      ("processed", true, Json::string("automatic"), false),
      ("processed", false, Json::string("manual"), false),
      ("no_record", true, Json::string("manual"), false),
      ("not_applicable", false, Json::string("legacy"), false),
      ("pending", true, Json::null(), true),
      ("unknown", false, Json::null(), true),
      ("not_sent", false, Json::null(), true),
      ("unverifiable", true, Json::null(), true),
    ] {
    let judgement = review_judgement(
      review(status),
      completed,
      [manual],
      automatic,
    )
    assert_eq(field(judgement, "basis"), basis)
    assert_eq(field(judgement, "reconcile"), @json.to_json(reconcile))
    assert_eq(
      field(
        review_judgement(review(status), "inProgress", [manual], automatic),
        "basis",
      ),
      Json::null(),
    )
  }

  for key in ["base", "head", "reviewer", "returnEventId"] {
    guard manual is Object(fields) else { abort("invalid fixture") }
    let wrong = fields.copy()
    wrong[key] = "previous"
    let judgement = review_judgement(
      review("no_record"),
      completed,
      [Json::object(wrong)],
      true,
    )
    assert_eq(field(judgement, "basis"), Json::null())
  }

  let legacy : Json = { "base": "b", "head": "h" }

  assert_true(
    review_judgement(legacy, completed, [], false) is { "basis": Null, .. },
  )
  assert_true(
    review_judgement(legacy, completed, [manual], false)
    is { "basis": "legacy", .. },
  )

  let invalid = review_judgement(
    { "returnDelivery": null },
    completed,
    [manual],
    true,
  )

  assert_eq(field(invalid, "reason"), Json::string("state_invalid"))
}

///|
async test "acknowledgement keeps only outstanding conditions and limits reference queries to the grant" {
  let sessions = [launch("team", "w"), review("processed")]

  for settled in [false, true] {
    let accepted : Json = if settled { ["done", "next"] } else { ["done"] }
    let result = observe(fixture(sessions, expected="none"), {
      "team": {
        "worker": "w",
        "prsKnown": true,
        "prs": [],
        "acknowledged": true,
        "acceptedConditions": accepted,
      },
    })

    if settled {
      assert_eq(result, Json::empty_object())
    } else {
      let target = field(result, "review:team:r")
      assert_true(
        target
        is { "complete": true, "progress": "acknowledged", "turn": Null, .. },
      )
      let request = field(target, "request")
      assert_eq(field(request, "round"), @json.to_json(2))
      assert_eq(field(request, "pr"), Json::string(URL))
      assert_eq(field(request, "unreadableDocuments"), ["/dev/null/missing"])
      assert_true(
        field(request, "topics")
        is {
          "protection": { "status": "not_applicable", .. },
          "rollout": { "status": "not_recorded", .. },
          "spillover": { "status": "applies", "basis": "reason", .. },
          ..
        },
      )
      assert_true(
        field(request, "conditions")
        is Array(
          [
            { "accepted": true, "observed": Array([]), .. },
            {
              "accepted": false,
              "when": "before_merge",
              "owner": "worker",
              "observed": Array(
                [
                  { "head": "h", .. },
                  { "unavailable": "outside_repositories", .. },
                ]
              ),
              ..
            },
          ]
        ),
      )
    }
  }
}

///|
async test "a processed return stops stall detection only after acceptance" {
  let source = Source::{
    run: fixture([], expected="r"),
    clock: () => 1000.0,
    repositories: [],
    observer: "o",
    parent: "p",
    generation: "g",
  }
  let manual : Json = {
    "base": "b",
    "head": "h",
    "reviewer": "r",
    "returnEventId": "second",
  }
  for
    (automatic, records, basis, complete) in [
      (false, [], Json::null(), false),
      (false, [manual], Json::string("manual"), true),
      (true, [], Json::string("automatic"), true),
    ] {
    let scope : Json = { "acceptedReviews": Json::array(records) }
    guard observe_session(source, review("processed"), scope, automatic)
      is Some(
        {
          "complete": actual,
          "progress": String(token),
          "review": judgement,
          ..
        }
      ) else {
      abort("missing review observation")
    }
    assert_eq(field(judgement, "basis"), basis)
    assert_eq(actual, @json.to_json(complete))
    assert_eq(@json.parse(token), ["b", "h", "[\"t\",\"completed\",null]"])
  }
}
