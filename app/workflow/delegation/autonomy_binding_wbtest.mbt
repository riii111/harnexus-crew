///|
test "legacy binding uses only a confirmed creation when no explicit value exists" {
  let sent = Json::object({
    "tool": Json::string("create_thread"),
    "answer": Json::object({
      "outcome": Json::string("done"),
      "bound": Json::boolean(false),
    }),
  })

  assert_eq(
    recorded_creation_binding(Json::object({ "sent": sent })),
    Json::boolean(false),
  )
  assert_eq(
    recorded_creation_binding(
      Json::object({ "sent": sent, "autonomyBound": Json::null() }),
    ),
    Json::null(),
  )
  assert_eq(
    recorded_creation_binding(
      Json::object({
        "sent": Json::object({
          "tool": Json::string("send_message_to_thread"),
          "answer": Json::object({
            "outcome": Json::string("done"),
            "bound": Json::boolean(true),
          }),
        }),
      }),
    ),
    Json::null(),
  )
  assert_eq(
    recorded_creation_binding(
      Json::object({
        "sent": Json::object({
          "tool": Json::string("create_thread"),
          "answer": Json::object({
            "outcome": Json::string("unknown"),
            "bound": Json::boolean(true),
          }),
        }),
      }),
    ),
    Json::null(),
  )
}
