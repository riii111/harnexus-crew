///|
test "legacy binding uses only a confirmed creation when no explicit value exists" {
  let sent : Json = {
    "tool": "create_thread",
    "answer": { "outcome": "done", "bound": false },
  }

  assert_eq(recorded_creation_binding({ "sent": sent }), false)
  assert_eq(
    recorded_creation_binding({ "sent": sent, "autonomyBound": Json::null() }),
    Json::null(),
  )
  assert_eq(
    recorded_creation_binding({
      "sent": {
        "tool": "send_message_to_thread",
        "answer": { "outcome": "done", "bound": true },
      },
    }),
    Json::null(),
  )
  assert_eq(
    recorded_creation_binding({
      "sent": {
        "tool": "create_thread",
        "answer": { "outcome": "unknown", "bound": true },
      },
    }),
    Json::null(),
  )
}
