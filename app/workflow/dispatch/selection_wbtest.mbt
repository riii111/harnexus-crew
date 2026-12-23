///|
fn rejected(work : () -> Json raise @failure.TaskFailed) -> Bool {
  try {
    ignore(work())
    false
  } catch {
    _ => true
  }
}

///|
test "explicit assignments preserve conflicts, skip inactive rows and isolate ambiguous numbers" {
  let row : Json = {
    "active": true,
    "threadId": "parent",
    "repositories": ["org/app"],
    "issues": [
      "org/other#7", "https://github.com/Org/Other/issues/7", "manual:job", "#7",
      "7", "gh:org/app#7",
    ],
  }
  let other : Json = {
    "active": true,
    "threadId": "other",
    "repositories": ["org/app", "org/other"],
    "issues": ["#7", "org/app#7"],
  }

  assert_eq(assignments([row, other, { "active": false }]), {
    "owners": {
      "gh:org/other#7": ["parent"],
      "manual:job": ["parent"],
      "gh:org/app#7": ["parent", "other"],
    },
    "unresolved": [{ "threadId": "other", "issue": "#7" }],
  })
  fields(row)["issues"] = []

  assert_eq(assignments([row]), assignments([]))
  assert_true(rejected(() => assignments({ "outcome": "tool_error" })))
}

///|
test "assignment lookup normalizes recognized keys and keeps ambiguous aliases unresolved" {
  let rows : Json = [
    {
      "active": true,
      "threadId": "parent",
      "repositories": ["org/app"],
      "issues": [
        "https://github.com/Org/App/issues/7/", "GH:Org/App#7", "  org/app#7  ",
        "org/app#007", "gh:manual:work", "job alias",
      ],
    },
    {
      "active": true,
      "threadId": "other",
      "repositories": ["org/app"],
      "issues": ["manual:work"],
    },
  ]

  assert_eq(assignments(rows), {
    "owners": { "gh:org/app#7": ["parent"], "manual:work": ["parent", "other"] },
    "unresolved": [
      { "threadId": "parent", "issue": "org/app#007" },
      { "threadId": "parent", "issue": "job alias" },
    ],
  })
}

///|
test "default selection stops after the first mixed rank and respects the limit" {
  let candidates : Array[Json] = [
    { "key": "a", "purpose": "auth", "rank": 0 },
    { "key": "b", "purpose": "auth", "rank": 0 },
    { "key": "c", "purpose": "pay", "rank": 1 },
    { "key": "d", "purpose": "auth", "rank": 2 },
    { "key": "e", "purpose": "pay", "rank": 2 },
  ]
  let data : Json = { "candidates": Json::array(candidates), "limit": 5 }

  assert_eq(select(data), { "selected": ["a", "b"] })
  fields(data)["limit"] = 1

  assert_eq(select(data), { "selected": ["a"] })
  fields(data)["limit"] = 0

  assert_eq(select(data), { "selected": [] })
  fields(data)["limit"] = 5

  for candidate in candidates {
    fields(candidate)["rank"] = 0
  }

  assert_eq(select(data), { "selected": ["a", "b", "d"] })
  fields(candidates[1])["rank"] = 2

  assert_true(rejected(() => select(data)))
  fields(candidates[1])["rank"] = 0
  candidates.push(candidates[0])

  assert_true(rejected(() => select(data)))
}

///|
test "a selection is a checked union in priority order" {
  let data : Json = {
    "limit": 3,
    "candidates": [
      { "key": "a", "purpose": "auth", "rank": 0 },
      { "key": "b", "purpose": "pay", "rank": 1 },
      { "key": "c", "purpose": "auth", "rank": 2 },
    ],
  }
  let obj = fields(data)
  obj["selection"] = { "keys": ["b", "a"], "count": 2 }

  assert_eq(select(data), { "selected": ["a", "b"] })
  obj["selection"] = { "purposes": ["auth", "pay"], "count": 3 }

  assert_eq(select(data), { "selected": ["a", "b", "c"] })
  obj["selection"] = { "purposes": ["auth", "pay"], "keys": ["a"], "count": 3 }

  assert_eq(select(data), { "selected": ["a", "b", "c"] })
  obj["limit"] = 2
  let invalid : Array[Json] = [
    { "purposes": ["auth"], "count": 1 },
    { "purposes": ["unknown"], "count": 1 },
    { "keys": ["a"] },
    { "keys": ["a", "a"], "count": 2 },
    { "purposes": ["auth", "pay"], "count": 3 },
    { "keys": [], "count": 0 },
    { "keys": ["a"], "count": true },
  ]

  for choice in invalid {
    obj["selection"] = choice
    assert_true(rejected(() => select(data)))
  }

  assert_true(
    rejected(() => select(parse("{\"limit\":1.0,\"candidates\":[]}"))),
  )
}
