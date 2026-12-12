///|
async test "link skips autonomous workers and preserves ordinary ownership" {
  @app_testkit.with_fake_cli("w-origin", mock="pr-wake.sh", stand_ins=[], rig => {
    let env = rig.env([("CODEX_THREAD_ID", "worker")])
    let calls : Array[Array[String]] = []

    let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
      calls.push(argv)
      { "watched": Json::string("pr"), "warning": Json::string("warning") }
    }

    let skipped = link_pr(
      env,
      "https://github.com/o/r/pull/3",
      origin=_ => true,
      pr_wake=invoke,
    )

    assert_eq(skipped.get("skipped"), Some(Json::string("autonomous")))
    assert_eq(calls.length(), 0)
    let linked = link_pr(
      env,
      "https://github.com/o/r/pull/3",
      origin=_ => false,
      pr_wake=invoke,
    )

    assert_eq(linked.get("warning"), Some(Json::string("warning")))
    assert_eq(calls[0], ["link", "https://github.com/o/r/pull/3"])

    let error = @app_testkit.failure_of(() => {
      ignore(
        link_pr(
          env,
          "https://github.com/o/r/pull/3",
          origin=_ => @failure.fail("origin unavailable"),
          pr_wake=invoke,
        ),
      )
    })

    assert_true(error.contains("origin unavailable"))
    assert_eq(calls.length(), 1)
  })
}

///|
async test "without an option the watch is handed to pr-wake's engine" {
  @app_testkit.with_fake_cli(
    "w-7",
    mock="pr-wake.sh",
    stand_ins=["pr-wake", "pr-wake-engine"],
    rig => {
      let input : @workflow.WatchInput = {
        dry_run: false,
        prs: [],
        release: None,
        status: false,
        sender: false,
        link: None,
      }

      let found = name => {
        if name == "pr-wake" {
          Some("\{rig.bin}/pr-wake")
        } else {
          None
        }
      }

      let stopped = watch(input, rig.env([]), which=found)

      assert_eq(stopped, Json::object({ "watch": Json::string("stopped") }))
      assert_true(rig.ran(name="pr-wake-engine"))
      assert_false(rig.ran(name="pr-wake"))
    },
  )
}
