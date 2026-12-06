///|
async test "autonomous launch uses the gated route exactly once and pins the worker reply to the actual parent" {
  with_rig("autonomy-once", [done("child")], rig => {
    let path = rig.write_launch_file()
    let args = launch_args(path, extra=["--autonomy-generation", "first"])
    ignore(launch_in(rig.context([]), args))
    ignore(launch_in(rig.context([]), args))

    assert_eq(rig.calls.length(), 1)
    let (caller, tool, payload) = rig.calls[0]

    assert_eq(caller, "w1")
    assert_eq(tool, "autonomy_delegate")
    assert_eq(value_of(payload, "generation"), Json::string("first"))
    assert_eq(
      value_of(payload, "eventId"),
      Json::string("crew-launch-\{@store.sha256_hex("project\nTR1")}"),
    )
    let sent = value_of(payload, "arguments")
    let prompt = @jsonio.as_text(@jsonio.field(sent, "prompt"))

    assert_true(
      prompt.contains("{\"threadId\":\"w1\",\"generation\":\"first\"}"),
    )
    assert_true(prompt.contains("harnexus autonomy event"))
    assert_true(prompt.contains("candidate SHA"))
    let state = read_state("\{rig.launch_dir()}/state.json")

    assert_eq(@jsonio.field(state, "parentThreadId"), Json::string("w1"))
    assert_eq(@jsonio.field(state, "autonomyGeneration"), Json::string("first"))
  })
}

///|
async test "a refusal never falls back to an ungated launch; an unknown admission keeps the pending record" {
  for outcome in ["rejected", "unknown"] {
    with_rig("autonomy-refusal", [unknown_answer(outcome)], rig => {
      let path = rig.write_launch_file()
      let args = launch_args(path, extra=["--autonomy-generation", "first"])

      let failed = try {
        ignore(launch_in(rig.context([]), args))
        false
      } catch {
        @failure.TaskFailed(_) => true
      }

      assert_true(failed)
      assert_eq(rig.calls.length(), 1)
      assert_eq(rig.calls[0].1, "autonomy_delegate")
      assert_eq(
        exists("\{rig.launch_dir()}/pending.json"),
        outcome == "unknown",
      )
    })
  }
}
