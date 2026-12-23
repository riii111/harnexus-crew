///|
fn desk_test_record() -> Json {
  {
    "taskId": "T",
    "workerThreadId": "w",
    "revision": 2,
    "workerPayload": {
      "questions": [
        {
          "id": "q1",
          "recipient": "person",
          "kind": "decision",
          "text": "Choose",
          "options": [{ "text": "A" }, { "text": "B", "recommended": true }],
        },
        {
          "id": "q2",
          "recipient": "coordinator",
          "kind": "action",
          "text": "Internal",
          "options": [],
        },
      ],
    },
  }
}

///|
fn desk_test_snapshot() -> Json {
  {
    "taskId": "T",
    "workerThreadId": "w",
    "reportRevision": 2,
    "questions": [
      {
        "id": "q1",
        "text": "Choose",
        "options": ["A", "B"],
        "expiresAt": "2099-01-01T00:00:00Z",
      },
    ],
  }
}

///|
test "snapshot binds person questions to the saved worker and report version" {
  let original = desk_test_snapshot()
  let record = desk_test_record()

  assert_true(desk_snapshot_matches_report("p", original, record))
  guard original is Object(fields) else { fail("fixture") }
  let identity_changes : Array[(String, Json)] = [
    ("taskId", "other"),
    ("workerThreadId", "other"),
    ("reportRevision", 3),
  ]

  for (key, value) in identity_changes {
    let copy = fields.copy()
    copy[key] = value
    assert_false(desk_snapshot_matches_report("p", Json::object(copy), record))
  }

  let changes : Array[Json] = [
    {
      "taskId": "T",
      "workerThreadId": "w",
      "reportRevision": 2,
      "questions": [],
    },
    {
      "taskId": "T",
      "workerThreadId": "w",
      "reportRevision": 2,
      "questions": [
        {
          "id": "q1",
          "text": "Changed",
          "options": ["A", "B"],
          "expiresAt": "2099-01-01T00:00:00Z",
        },
      ],
    },
    {
      "taskId": "T",
      "workerThreadId": "w",
      "reportRevision": 2,
      "questions": [
        {
          "id": "q1",
          "text": "Choose",
          "options": ["B", "A"],
          "expiresAt": "2099-01-01T00:00:00Z",
        },
      ],
    },
    {
      "taskId": "T",
      "workerThreadId": "w",
      "reportRevision": 2,
      "questions": [
        {
          "id": "q1",
          "text": "Choose",
          "options": ["A", "A"],
          "expiresAt": "2099-01-01T00:00:00Z",
        },
      ],
    },
    {
      "taskId": "T",
      "workerThreadId": "w",
      "reportRevision": 2,
      "questions": [
        {
          "id": "q2",
          "text": "Internal",
          "options": [],
          "expiresAt": "2099-01-01T00:00:00Z",
        },
      ],
    },
  ]

  for changed in changes {
    assert_false(desk_snapshot_matches_report("p", changed, record))
  }
}

///|
test "parent-only task uses its parent as the Desk worker" {
  let original = desk_test_record()
  guard original is Object(fields) else { fail("invalid fixture") }
  let copy = fields.copy()
  copy["workerThreadId"] = null
  copy["parentPayload"] = {
    "selfReport": @jsonio.field(original, "workerPayload"),
  }
  let snapshot = desk_test_snapshot()
  guard snapshot is Object(snapshot_fields) else { fail("invalid fixture") }
  let self_snapshot = snapshot_fields.copy()
  self_snapshot["workerThreadId"] = "p"

  assert_true(
    desk_snapshot_matches_report(
      "p",
      Json::object(self_snapshot),
      Json::object(copy),
    ),
  )
  assert_false(desk_snapshot_matches_report("p", snapshot, Json::object(copy)))
}

///|
test "duplicate option labels are ambiguous even when report and registration agree" {
  let original = desk_test_record()
  guard original is Object(fields) else { fail("fixture") }
  let copy = fields.copy()
  copy["workerPayload"] = {
    "questions": [
      {
        "id": "q1",
        "recipient": "person",
        "kind": "decision",
        "text": "Choose",
        "options": [{ "text": "A" }, { "text": "A" }],
      },
    ],
  }
  let snapshot : Json = {
    "taskId": "T",
    "workerThreadId": "w",
    "reportRevision": 2,
    "questions": [
      {
        "id": "q1",
        "text": "Choose",
        "options": ["A", "A"],
        "expiresAt": "2099-01-01T00:00:00Z",
      },
    ],
  }

  assert_false(desk_snapshot_matches_report("p", snapshot, Json::object(copy)))
}
