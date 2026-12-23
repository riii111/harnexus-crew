///|
fn reservation_fixture() -> Json {
  {
    "now": "2026-12-23T06:00:00+09:00",
    "aliases": [{ "key": "gh:org/repo#7", "aliases": ["manual:example"] }],
    "assignments": [],
    "conflicts": [],
    "slots": [
      {
        "id": "morning",
        "limit": 2,
        "used": 0,
        "startsAt": "2026-12-23T06:00:00+09:00",
        "endsAt": "2026-12-23T07:00:00+09:00",
      },
    ],
    "reservations": [
      {
        "reservationId": "r1",
        "revision": "v1",
        "selectedRevision": "v1",
        "key": "https://github.com/Org/Repo/issues/7",
        "selected": true,
        "cancelled": false,
        "slot": "morning",
        "startsAt": "2026-12-23T06:00:00+09:00",
        "endsAt": "2026-12-23T07:00:00+09:00",
        "expiresAt": "2026-12-23T07:00:00+09:00",
        "permission": {
          "autonomy": true,
          "scope": { "repo": "org/repo" },
          "target": "draft_pr",
        },
        "requested": { "scope": { "repo": "org/repo" }, "target": "draft_pr" },
      },
    ],
  }
}

///|
fn first_reservation(data : Json) -> Json raise @failure.TaskFailed {
  array(@jsonio.field(data, "reservations"))[0]
}

///|
fn first_result(data : Json) -> Json raise @failure.TaskFailed {
  first_reservation(compare_reservations(data))
}

///|
fn has_reason(data : Json, reason : String) -> Bool raise @failure.TaskFailed {
  array(@jsonio.field(first_result(data), "reasons")).contains(Json(reason))
}

///|
test "reservation comparison normalizes issues and excludes duplicate manual aliases" {
  let data = reservation_fixture()
  let reservations = array(@jsonio.field(data, "reservations"))
  let second = parse(first_reservation(data).stringify())
  fields(second)["reservationId"] = "r2"
  fields(second)["key"] = "manual:example"
  reservations.push(second)
  let result = array(@jsonio.field(compare_reservations(data), "reservations"))

  assert_eq(@jsonio.field(result[0], "key"), "gh:org/repo#7")
  assert_eq(@jsonio.field(result[0], "eligible"), true)
  assert_eq(@jsonio.field(result[1], "reasons"), ["duplicate_task"])
  fields(data)["assignments"] = [
    {
      "active": true,
      "threadId": "worker",
      "repositories": ["org/repo"],
      "issues": ["manual:example"],
    },
  ]

  assert_true(has_reason(data, "active_assignment"))
  fields(data)["assignments"] = []
  fields(data)["conflicts"] = [{ "key": "manual:example", "kind": "pr" }]

  assert_true(has_reason(data, "pr"))
}

///|
test "reservation comparison requires current explicit permission and rejects stale or missing data" {
  let data = reservation_fixture()
  let item = fields(first_reservation(data))
  item["selectedRevision"] = "old"
  item["cancelled"] = true
  item["permission"] = { "approved": true }

  assert_true(has_reason(data, "revision_changed"))
  assert_true(has_reason(data, "cancelled_or_unknown"))
  assert_true(has_reason(data, "permission_mismatch"))
  item["permission"] = { "autonomy": true, "scope": {}, "target": "draft_pr" }

  assert_true(has_reason(data, "permission_mismatch"))
  item.remove("revision") |> ignore
  item.remove("selected") |> ignore

  assert_true(has_reason(data, "missing_identity"))
  assert_true(has_reason(data, "not_selected"))
  fields(data)["assignments"] = [
    { "active": true, "threadId": "t", "repositories": [], "issues": ["#7"] },
  ]

  assert_true(rejected(() => compare_reservations(data)))
}

///|
test "windows expire exclusively and capacity is allocated only to eligible selections" {
  let data = reservation_fixture()
  let item = fields(first_reservation(data))
  fields(data)["now"] = "2026-12-23T07:00:00+09:00"

  assert_true(has_reason(data, "outside_window"))
  assert_true(has_reason(data, "expired"))
  fields(data)["now"] = "2026-12-23T06:00:00+09:00"
  item["startsAt"] = "2026-12-23 06:00:00+09:00"

  assert_true(has_reason(data, "invalid_time"))
  item["startsAt"] = "2026-12-23T06:00:00+09:00"
  fields(data)["slots"] = [
    {
      "id": "morning",
      "limit": 1,
      "used": 0,
      "startsAt": "2026-12-23T06:00:00+09:00",
      "endsAt": "2026-12-23T07:00:00+09:00",
    },
  ]
  let second = parse(first_reservation(data).stringify())
  fields(second)["reservationId"] = "r2"
  fields(second)["key"] = "manual:other"
  array(@jsonio.field(data, "reservations")).push(second)
  let result = array(@jsonio.field(compare_reservations(data), "reservations"))

  assert_eq(@jsonio.field(result[1], "reasons"), ["slot_full"])
  item["cancelled"] = true
  let next = array(@jsonio.field(compare_reservations(data), "reservations"))

  assert_eq(@jsonio.field(next[1], "eligible"), true)
}

///|
test "ambiguous aliases cannot become candidates" {
  let data = reservation_fixture()
  array(@jsonio.field(data, "aliases")).push({
    "key": "manual:other",
    "aliases": ["manual:example"],
  })

  assert_true(has_reason(data, "ambiguous_alias"))
}

///|
test "merge is excluded by day and draft pull requests are excluded at night" {
  let data = reservation_fixture()
  let item = fields(first_reservation(data))
  fields(item["permission"])["target"] = "merge"
  fields(item["requested"])["target"] = "merge"

  assert_eq(@jsonio.field(first_result(data), "reasons"), [
    "merge_not_permitted",
  ])
  fields(item["permission"])["target"] = "draft_pr"
  fields(item["requested"])["target"] = "draft_pr"
  fields(data)["now"] = "2026-12-23T22:00:00+09:00"
  item["startsAt"] = "2026-12-23T22:00:00+09:00"
  item["endsAt"] = "2026-12-23T23:00:00+09:00"
  item["expiresAt"] = "2026-12-23T23:00:00+09:00"
  let slot = fields(array(@jsonio.field(data, "slots"))[0])
  slot["startsAt"] = item["startsAt"]
  slot["endsAt"] = item["endsAt"]

  assert_eq(@jsonio.field(first_result(data), "reasons"), [
    "night_write_restriction",
  ])
}

///|
test "timestamps finer than microseconds cannot advance the comparison" {
  let data = reservation_fixture()
  let item = fields(first_reservation(data))
  item["startsAt"] = "2026-12-23T06:00:00.0000001+09:00"

  assert_true(has_reason(data, "invalid_time"))
  item["startsAt"] = "2026-12-23T06:00:00+09:00"
  fields(data)["now"] = "2026-12-23T06:00:00.0000001+09:00"

  assert_true(rejected(() => compare_reservations(data)))
}

///|
test "legacy launch approval is compared without granting autonomy" {
  let data = reservation_fixture()
  let item = fields(first_reservation(data))
  item["permission"] = { "approved": true }
  item["legacy"] = {
    "item": {
      "status": "ready",
      "worker_thread": "",
      "attempts": [
        { "result": "planned" },
        { "result": "approved", "note": "返事なし" },
      ],
    },
    "checksPassed": true,
    "autonomyClear": true,
    "handoff": false,
  }

  assert_true(has_reason(data, "permission_mismatch"))
  assert_eq(
    @jsonio.field(@jsonio.field(first_result(data), "legacy"), "status"),
    "eligible",
  )
  fields(@jsonio.field(item["legacy"], "item"))["attempts"] = [
    { "result": "planned" },
    { "result": "approved" },
    { "result": "plan_cancelled", "note": "持ち越し" },
  ]

  assert_eq(
    @jsonio.field(@jsonio.field(first_result(data), "legacy"), "status"),
    "excluded",
  )
  item["legacy"] = {}

  assert_eq(
    @jsonio.field(@jsonio.field(first_result(data), "legacy"), "status"),
    "unknown",
  )
}

///|
test "slot windows cannot overlap or be relabeled" {
  let data = reservation_fixture()
  let slots = array(@jsonio.field(data, "slots"))
  slots.push({
    "id": "duplicate",
    "limit": 1,
    "used": 0,
    "startsAt": "2026-12-23T06:30:00+09:00",
    "endsAt": "2026-12-23T07:30:00+09:00",
  })

  assert_true(rejected(() => compare_reservations(data)))
  slots.pop() |> ignore
  fields(first_reservation(data))["endsAt"] = "2026-12-23T06:45:00+09:00"

  assert_true(has_reason(data, "slot_window_mismatch"))
}

///|
test "reservation keys follow the host boundary without changing assignment normalization" {
  let data = reservation_fixture()
  let item = fields(first_reservation(data))

  for raw in [" gh:org/repo#7 ", "gh:manual:work", "gh:org/repo#07"] {
    item["key"] = Json(raw)
    assert_true(has_reason(data, "missing_identity"))
  }

  for
    (raw, expected) in [
      ("gh:Org/RePo#7", "gh:org/repo#7"),
      ("https://github.com/Org/Repo/issues/7/", "gh:org/repo#7"),
      ("manual:WOrk", "manual:work"),
    ] {
    item["key"] = Json(raw)
    assert_eq(@jsonio.field(first_result(data), "key"), Json(expected))
  }
  item["key"] = "gh:org/repo#7"
  fields(data)["aliases"] = [
    { "key": "gh:org/repo#7", "aliases": [" manual:example"] },
  ]

  assert_true(rejected(() => compare_reservations(data)))
  fields(data)["aliases"] = []
  fields(data)["conflicts"] = [{ "key": "gh:manual:example", "kind": "worker" }]

  assert_true(rejected(() => compare_reservations(data)))
  fields(data)["conflicts"] = []
  fields(data)["assignments"] = [
    {
      "active": true,
      "threadId": "existing",
      "repositories": ["org/repo"],
      "issues": [" gh:org/repo#7 "],
    },
  ]

  assert_true(has_reason(data, "active_assignment"))
}
