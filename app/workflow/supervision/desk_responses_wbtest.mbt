///|
fn desk_key() -> Json {
  { "parentThreadId": "p", "generation": "g", "taskId": "T" }
}

///|
fn desk_registration() -> Json {
  {
    "status": "registered",
    "parentThreadId": "p",
    "generation": "g",
    "taskId": "T",
    "workerThreadId": "w",
    "revision": "v1",
    "reportRevision": 2,
    "expiresAt": "2099-01-02T00:00:00Z",
    "questions": [
      {
        "id": "q1",
        "text": "Choose",
        "options": ["A", "B"],
        "expiresAt": "2099-01-01T00:00:00Z",
        "consumed": false,
      },
    ],
  }
}

///|
fn desk_sessions() -> Json {
  {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [
      {
        "kind": "launch",
        "taskId": "T",
        "threadId": "w",
        "statePath": "one",
        "pending": null,
        "autonomyBound": true,
        "recordConflict": false,
      },
    ],
  }
}

///|
fn desk_states() -> Json {
  {
    "one": {
      "parentThreadId": "p",
      "autonomyGeneration": "g",
      "request": { "taskId": "T", "completionTarget": "draft_pr" },
    },
  }
}

///|
fn desk_send_input(event : String) -> Json {
  {
    "parentThreadId": "p",
    "generation": "g",
    "taskId": "T",
    "workerThreadId": "w",
    "revision": "v1",
    "reportRevision": 2,
    "eventId": Json::string(event),
    "response": { "kind": "answer", "questionId": "q1", "option": "A" },
  }
}

///|
async test "Desk get confirms registered question against report and rejects changed report" {
  let root = @testkit.scratch("desk-get")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut changed = false
  let mut capable = true

  let call : Query = (argv, _) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        {
          "exit": 0,
          "body": if capable {
            { "deskProtocol": 1 }
          } else {
            { "deskProtocol": 0 }
          },
        }
      ["autonomy", "desk-get"] => { "exit": 0, "body": desk_registration() }
      ["autonomy", "report-list"] => {
        let record = desk_test_record()
        guard record is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if changed {
          copy["revision"] = 3
        }

        { "exit": 0, "body": { "records": [Json::object(copy)] } }
      }
      _ => @failure.fail("unexpected host call")
    }
  }

  let result = desk_action_in(
    "desk-get",
    desk_key(),
    None,
    call,
    (_, _) => desk_sessions(),
    () => desk_states(),
    root,
    true,
  )

  assert_eq(result, desk_registration())
  changed = true
  let stale = Some(
    desk_action_in(
      "desk-get",
      desk_key(),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(stale is None)
  changed = false
  capable = false
  let unsupported = Some(
    desk_action_in(
      "desk-get",
      desk_key(),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(unsupported is None)
}

///|
async test "unknown delivery remains blocked across calls and no new event is sent" {
  let root = @testkit.scratch("desk-send")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut sends = 0
  let mut outcome = "not_recorded"

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => { "exit": 0, "body": desk_registration() }
      ["autonomy", "report-list"] =>
        { "exit": 0, "body": { "records": [desk_test_record()] } }
      ["autonomy", "desk-status"] =>
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
            "outcome": Json::string(outcome),
          },
        }
      ["autonomy", "desk-send"] => {
        sends += 1

        if !(payload is Some(body) &&
          @jsonio.field(body, "reportRevision") is Null) {
          @failure.fail("incorrect host input")
        }

        outcome = "unknown"
        { "exit": 0, "body": { "outcome": "unknown" } }
      }
      _ => @failure.fail("unexpected host call")
    }
  }

  let result = desk_action_in(
    "desk-send",
    desk_send_input("one"),
    None,
    call,
    (_, _) => desk_sessions(),
    () => desk_states(),
    root,
    true,
  )

  assert_true(result is { "outcome": "unknown", .. })

  for event in ["one", "two"] {
    let blocked = Some(
      desk_action_in(
        "desk-send",
        desk_send_input(event),
        None,
        call,
        (_, _) => desk_sessions(),
        () => desk_states(),
        root,
        true,
      ),
    ) catch {
      _ => None
    }
    assert_true(blocked is None)
  }

  assert_eq(sends, 1)
}

///|
async test "only the same operation can retry a confirmed not_sent outcome" {
  let root = @testkit.scratch("desk-retry")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut sends = 0
  let mut outcome = "not_recorded"

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => { "exit": 0, "body": desk_registration() }
      ["autonomy", "report-list"] =>
        { "exit": 0, "body": { "records": [desk_test_record()] } }
      ["autonomy", "desk-status"] =>
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
            "outcome": Json::string(outcome),
          },
        }
      ["autonomy", "desk-send"] => {
        sends += 1
        outcome = if sends == 1 { "not_sent" } else { "done" }
        { "exit": 0, "body": { "outcome": Json::string(outcome) } }
      }
      _ => @failure.fail("unexpected host call")
    }
  }

  ignore(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )
  let different = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("two"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(different is None)
  ignore(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )
  ignore(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )

  assert_eq(sends, 2)
}

///|
async test "disabled sends and mismatched status identities cannot reach the host send" {
  let root = @testkit.scratch("desk-disabled")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut calls = 0

  let call : Query = (argv, _) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-status"] =>
        {
          "exit": 0,
          "body": {
            "parentThreadId": "other",
            "generation": "g",
            "eventId": "one",
            "outcome": "not_recorded",
          },
        }
      ["autonomy", "desk-send"] => {
        calls += 1
        { "exit": 0, "body": { "outcome": "done" } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let disabled = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      false,
    ),
  ) catch {
    _ => None
  }

  assert_true(disabled is None)
  let mismatched = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(mismatched is None)
  assert_eq(calls, 0)
}

///|
async test "a nonzero send with not_sent text stays unknown until status confirms it" {
  let root = @testkit.scratch("desk-nonzero")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut sends = 0
  let mut status = "not_recorded"

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => { "exit": 0, "body": desk_registration() }
      ["autonomy", "report-list"] =>
        { "exit": 0, "body": { "records": [desk_test_record()] } }
      ["autonomy", "desk-status"] =>
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
            "outcome": Json::string(status),
          },
        }
      ["autonomy", "desk-send"] => {
        sends += 1
        status = "unknown"
        { "exit": 1, "body": { "outcome": "not_sent" } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let first = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(first is None)
  let second = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(second is None)
  assert_eq(sends, 1)
}

///|
async test "parent-only registration is restricted to the parent and tied to self-report" {
  let root = @testkit.scratch("desk-parent-only")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let record = desk_test_record()
  guard record is Object(fields) else { fail("fixture") }
  let copied = fields.copy()
  copied["workerThreadId"] = null
  copied["parentPayload"] = {
    "selfReport": @jsonio.field(record, "workerPayload"),
  }
  let snapshot : Json = {
    "parentThreadId": "p",
    "generation": "g",
    "taskId": "T",
    "workerThreadId": "p",
    "revision": "v1",
    "reportRevision": 2,
    "expiresAt": "2099-01-02T00:00:00Z",
    "questions": [
      {
        "id": "q1",
        "text": "Choose",
        "options": ["A", "B"],
        "expiresAt": "2099-01-01T00:00:00Z",
      },
    ],
  }
  let mut registered = 0

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "report-list"] =>
        { "exit": 0, "body": { "records": [Json::object(copied)] } }
      ["autonomy", "desk-register"] => {
        if !(payload is Some(value) &&
          @jsonio.field(value, "parentThreadId") is Null) {
          @failure.fail("invalid host input")
        }

        registered += 1
        { "exit": 0, "body": { "registered": true } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let sessions : Json = {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  }
  let denied = Some(
    desk_action_in(
      "desk-register",
      snapshot,
      Some("w"),
      call,
      (_, _) => sessions,
      () => Json::empty_object(),
      root,
      false,
    ),
  ) catch {
    _ => None
  }

  assert_true(denied is None)
  let accepted = desk_action_in(
    "desk-register",
    snapshot,
    Some("p"),
    call,
    (_, _) => sessions,
    () => Json::empty_object(),
    root,
    false,
  )

  assert_true(accepted is { "registered": true, .. })
  assert_eq(registered, 1)
}

///|
async test "report changes between validation and send block the transport" {
  let root = @testkit.scratch("desk-race")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut reads = 0
  let mut sends = 0

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => { "exit": 0, "body": desk_registration() }
      ["autonomy", "report-list"] => {
        reads += 1
        let original = desk_test_record()
        guard original is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if reads > 1 {
          copy["revision"] = 3
        }

        { "exit": 0, "body": { "records": [Json::object(copy)] } }
      }
      ["autonomy", "desk-status"] =>
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
            "outcome": "not_recorded",
          },
        }
      ["autonomy", "desk-send"] => {
        sends += 1
        { "exit": 0, "body": { "outcome": "done" } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let blocked = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(blocked is None)
  assert_eq(sends, 0)
}

///|
async test "a null operation file cannot erase an uncertain operation" {
  let root = @testkit.scratch("desk-corrupt")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let directory = @store.state_directory(
    root,
    "desk-response",
    desk_key().stringify(),
  )
  @store.save_json(directory + "/operation.json", null, exclusive=false)
  let mut sends = 0

  let call : Query = (argv, _) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-send"] => {
        sends += 1
        { "exit": 0, "body": { "outcome": "done" } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let blocked = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("one"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(blocked is None)
  assert_eq(sends, 0)
}

///|
async test "a later distinct question can proceed after the old answer is confirmed not sent" {
  let root = @testkit.scratch("desk-superseded")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut version = 1
  let mut sends = 0

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => {
        let original = desk_registration()
        guard original is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if version == 2 {
          copy["revision"] = "v2"
          copy["reportRevision"] = 3
          copy["questions"] = [
            {
              "id": "q3",
              "text": "New question",
              "options": ["C"],
              "expiresAt": "2099-01-01T00:00:00Z",
              "consumed": false,
            },
          ]
        }

        { "exit": 0, "body": Json::object(copy) }
      }
      ["autonomy", "report-list"] => {
        let original = desk_test_record()
        guard original is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if version == 2 {
          copy["revision"] = 3
          copy["workerPayload"] = {
            "questions": [
              {
                "id": "q3",
                "recipient": "person",
                "kind": "decision",
                "text": "New question",
                "options": [{ "text": "C" }],
              },
            ],
          }
        }

        { "exit": 0, "body": { "records": [Json::object(copy)] } }
      }
      ["autonomy", "desk-status"] => {
        let event = @jsonio.field(payload.unwrap_or(Json::null()), "eventId")
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": event,
            "outcome": if event == Json::string("old") && sends > 0 {
              "not_sent"
            } else if event == Json::string("new") && sends > 1 {
              "done"
            } else {
              "not_recorded"
            },
          },
        }
      }
      ["autonomy", "desk-send"] => {
        sends += 1
        {
          "exit": 0,
          "body": { "outcome": if sends == 1 { "not_sent" } else { "done" } },
        }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  ignore(
    desk_action_in(
      "desk-send",
      desk_send_input("old"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )
  version = 2
  let old_retry = Some(
    desk_action_in(
      "desk-send",
      desk_send_input("old"),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(old_retry is None)
  let same_question = desk_send_input("different")
  guard same_question is Object(fields) else { fail("fixture") }
  let same_copy = fields.copy()
  same_copy["revision"] = "v2"
  same_copy["reportRevision"] = 3
  let blocked = Some(
    desk_action_in(
      "desk-send",
      Json::object(same_copy),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(blocked is None)
  let next : Json = {
    "parentThreadId": "p",
    "generation": "g",
    "taskId": "T",
    "workerThreadId": "w",
    "revision": "v2",
    "reportRevision": 3,
    "eventId": "new",
    "response": { "kind": "answer", "questionId": "q3", "option": "C" },
  }
  let result = desk_action_in(
    "desk-send",
    next,
    None,
    call,
    (_, _) => desk_sessions(),
    () => desk_states(),
    root,
    true,
  )

  assert_true(result is { "outcome": "done", .. })
  assert_eq(sends, 2)
}

///|
async test "oversized host input is rejected before saving and does not block a valid operation" {
  let root = @testkit.scratch("desk-input-bounds")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut sends = 0
  let mut outcome = "not_recorded"

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => { "exit": 0, "body": desk_registration() }
      ["autonomy", "report-list"] =>
        { "exit": 0, "body": { "records": [desk_test_record()] } }
      ["autonomy", "desk-status"] =>
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
            "outcome": Json::string(outcome),
          },
        }
      ["autonomy", "desk-send"] => {
        sends += 1
        outcome = "done"
        { "exit": 0, "body": { "outcome": "done" } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let original = desk_send_input("one")
  guard original is Object(fields) else { fail("fixture") }
  let long_consultation = fields.copy()
  long_consultation["response"] = {
    "kind": "consultation",
    "text": Json::string("a".repeat(64001)),
  }
  let oversized = Some(
    desk_action_in(
      "desk-send",
      Json::object(long_consultation),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(oversized is None)
  let long_id = fields.copy()
  long_id["eventId"] = Json::string("x".repeat(257))
  let invalid_id = Some(
    desk_action_in(
      "desk-send",
      Json::object(long_id),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(invalid_id is None)
  assert_true(
    desk_response_shape({
      "kind": "consultation",
      "text": Json::string("a".repeat(64000)),
    }),
  )
  assert_false(
    desk_response_shape({
      "kind": "answer",
      "questionId": Json::string("q".repeat(257)),
      "option": "A",
    }),
  )
  let result = desk_action_in(
    "desk-send",
    original,
    None,
    call,
    (_, _) => desk_sessions(),
    () => desk_states(),
    root,
    true,
  )

  assert_true(result is { "outcome": "done", .. })
  assert_eq(sends, 1)
}

///|
async fn desk_superseded_operations_case(
  old_response : Json,
  new_response : Json,
  allowed : Bool,
) -> Unit {
  let root = @testkit.scratch("desk-superseded-operations")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut version = 1
  let mut sends = 0

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => {
        let registration = desk_registration()
        guard registration is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if version == 2 {
          copy["revision"] = "v2"
          copy["reportRevision"] = 3
        }

        { "exit": 0, "body": Json::object(copy) }
      }
      ["autonomy", "report-list"] => {
        let record = desk_test_record()
        guard record is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if version == 2 {
          copy["revision"] = 3
        }

        { "exit": 0, "body": { "records": [Json::object(copy)] } }
      }
      ["autonomy", "desk-status"] => {
        let event = @jsonio.field(payload.unwrap_or(Json::null()), "eventId")
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": event,
            "outcome": if event == Json::string("old") && sends > 0 {
              "not_sent"
            } else if event == Json::string("new") && sends > 1 {
              "done"
            } else {
              "not_recorded"
            },
          },
        }
      }
      ["autonomy", "desk-send"] => {
        sends += 1
        {
          "exit": 0,
          "body": { "outcome": if sends == 1 { "not_sent" } else { "done" } },
        }
      }
      _ => @failure.fail("unexpected host call")
    }
  }

  let fixture = desk_send_input("old")
  guard fixture is Object(fields) else { fail("fixture") }
  let first = fields.copy()
  first["response"] = old_response
  ignore(
    desk_action_in(
      "desk-send",
      Json::object(first),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )
  version = 2
  let second = fields.copy()
  second["eventId"] = "new"
  second["revision"] = "v2"
  second["reportRevision"] = 3
  second["response"] = new_response
  let result = Some(
    desk_action_in(
      "desk-send",
      Json::object(second),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }
  assert_eq(result is Some(_), allowed)
  assert_eq(sends, if allowed { 2 } else { 1 })
}

///|
async test "superseded not-sent consultations and answers permit only distinct operations" {
  let answer : Json = { "kind": "answer", "questionId": "q1", "option": "A" }
  let consult : Json = { "kind": "consultation", "text": "First" }
  desk_superseded_operations_case(consult, answer, true)
  desk_superseded_operations_case(answer, consult, true)
  desk_superseded_operations_case(
    consult,
    { "kind": "consultation", "text": "Second" },
    true,
  )
  desk_superseded_operations_case(
    consult,
    { "kind": "consultation", "text": "  First  " },
    false,
  )
  desk_superseded_operations_case(
    answer,
    { "kind": "answer", "questionId": "q1", "option": "B" },
    false,
  )
}

///|
async test "earlier not-sent consultation stays protected after another operation and reload" {
  let root = @testkit.scratch("desk-operation-history")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let mut version = 1
  let mut sends = 0
  let outcomes : Map[String, String] = Map([])

  let call : Query = (argv, payload) => {
    match argv {
      ["autonomy", "desk-capabilities"] =>
        { "exit": 0, "body": { "deskProtocol": 1 } }
      ["autonomy", "desk-get"] => {
        let registration = desk_registration()
        guard registration is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if version == 2 {
          copy["revision"] = "v2"
          copy["reportRevision"] = 3
        }

        { "exit": 0, "body": Json::object(copy) }
      }
      ["autonomy", "report-list"] => {
        let record = desk_test_record()
        guard record is Object(fields) else { @failure.fail("fixture") }
        let copy = fields.copy()

        if version == 2 {
          copy["revision"] = 3
        }

        { "exit": 0, "body": { "records": [Json::object(copy)] } }
      }
      ["autonomy", "desk-status"] => {
        let event = @jsonio.as_text(
          @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
        )
        {
          "exit": 0,
          "body": {
            "parentThreadId": "p",
            "generation": "g",
            "eventId": Json::string(event),
            "outcome": Json::string(
              outcomes.get(event).unwrap_or("not_recorded"),
            ),
          },
        }
      }
      ["autonomy", "desk-send"] => {
        sends += 1
        let event = @jsonio.as_text(
          @jsonio.field(payload.unwrap_or(Json::null()), "eventId"),
        )
        let outcome = if sends == 1 { "not_sent" } else { "done" }
        outcomes[event] = outcome
        { "exit": 0, "body": { "outcome": Json::string(outcome) } }
      }
      _ => @failure.fail("unexpected call")
    }
  }

  let fixture = desk_send_input("first")
  guard fixture is Object(fields) else { fail("fixture") }
  let first = fields.copy()
  first["response"] = { "kind": "consultation", "text": "First" }
  ignore(
    desk_action_in(
      "desk-send",
      Json::object(first),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )
  version = 2
  let second = fields.copy()
  second["eventId"] = "answer"
  second["revision"] = "v2"
  second["reportRevision"] = 3
  ignore(
    desk_action_in(
      "desk-send",
      Json::object(second),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  )
  let third = second.copy()
  third["eventId"] = "repeated"
  third["response"] = { "kind": "consultation", "text": " First " }
  let blocked = Some(
    desk_action_in(
      "desk-send",
      Json::object(third),
      None,
      call,
      (_, _) => desk_sessions(),
      () => desk_states(),
      root,
      true,
    ),
  ) catch {
    _ => None
  }

  assert_true(blocked is None)
  assert_eq(sends, 2)
  third["eventId"] = "different"
  third["response"] = { "kind": "consultation", "text": "Second" }
  let result = desk_action_in(
    "desk-send",
    Json::object(third),
    None,
    call,
    (_, _) => desk_sessions(),
    () => desk_states(),
    root,
    true,
  )

  assert_true(result is { "outcome": "done", .. })
  assert_eq(sends, 3)
}
