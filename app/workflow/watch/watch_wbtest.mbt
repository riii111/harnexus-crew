///|
fn status_listing(
  entries : Array[(String, String, String)],
) -> Map[String, Json] {
  let prs = entries.map(entry => {
    let (pr, worker, status) = entry
    Json::object({
      "pr": Json::string(pr),
      "worker": Json::string(worker),
      "status": Json::string(status),
    })
  })

  { "sender": Json::string("sender"), "prs": Json::array(prs) }
}

///|
async test "ordinary links keep pr-wake's ownership rules and an unreadable origin links nothing" {
  @app_testkit.with_fake_cli("w-origin", mock="pr-wake.sh", stand_ins=[], rig => {
    let env = rig.env([("CODEX_THREAD_ID", "worker")])
    let calls : Array[Array[String]] = []

    let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
      calls.push(argv)
      { "watched": Json::string("pr"), "warning": Json::string("warning") }
    }

    let linked = link_pr(
      env,
      "https://github.com/o/r/pull/3",
      origin=_ => false,
      pr_wake=invoke,
    )

    assert_eq(linked.get("warning"), Some(Json::string("warning")))
    assert_eq(calls, [["link", "https://github.com/o/r/pull/3"]])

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
async test "an autonomous worker is linked once to its own PR and checked against the watch" {
  @app_testkit.with_fake_cli("w-own", mock="pr-wake.sh", stand_ins=[], rig => {
    let env = rig.env([("CODEX_THREAD_ID", "worker")])
    let calls : Array[Array[String]] = []
    let holders : Array[(String, String, String)] = [
      ("https://github.com/o/r/pull/9", "other", "watching"),
      ("https://github.com/O/R/pull/3", "previous", "ended"),
    ]

    let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
      calls.push(argv)

      if argv[0] != "link" {
        status_listing(holders)
      } else {
        holders.push(("https://github.com/o/r/pull/3", "worker", "draft"))
        let answer : Map[String, Json] = {
          "threadId": Json::string("worker"),
          "watched": Json::string("https://github.com/o/r/pull/3"),
          "warning": Json::string("no sender"),
        }
        answer
      }
    }

    let linked = link_pr(
      env,
      "https://github.com/O/R/pull/3?tab=files",
      origin=_ => true,
      pr_wake=invoke,
    )

    assert_eq(
      linked.get("watched"),
      Some(Json::string("https://github.com/o/r/pull/3")),
    )
    assert_eq(linked.get("warning"), Some(Json::string("no sender")))
    assert_eq(linked.get("skipped"), None)
    assert_eq(calls, [
      ["status", "--json"],
      ["link", "https://github.com/O/R/pull/3?tab=files"],
      ["status", "--json"],
    ])
    calls.clear()
    ignore(
      link_pr(
        env,
        "https://github.com/o/r/pull/3",
        origin=_ => true,
        pr_wake=invoke,
      ),
    )

    let links = calls.filter(argv => argv[0] == "link")

    assert_eq(links, [["link", "https://github.com/o/r/pull/3"]])
    assert_false(calls.iter().any(argv => argv.contains("--take-over")))
  })
}

///|
async test "an autonomous worker leaves a PR watched for another chat as it is" {
  @app_testkit.with_fake_cli("w-held", mock="pr-wake.sh", stand_ins=[], rig => {
    let env = rig.env([("CODEX_THREAD_ID", "worker")])
    let calls : Array[Array[String]] = []

    let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
      calls.push(argv)
      status_listing([("https://github.com/o/r/pull/3", "other", "halted")])
    }

    let left = link_pr(
      env,
      "https://github.com/o/r/pull/3",
      origin=_ => true,
      pr_wake=invoke,
    )

    assert_eq(left.get("watched"), Some(Json::null()))
    assert_eq(
      left.get("skipped"),
      Some(Json::string("watched_by_another_chat")),
    )
    assert_eq(left.get("watchedBy"), Some(Json::string("other")))
    assert_true(left.get("warning") is Some(String(_)))
    assert_eq(calls, [["status", "--json"]])
  })
}

///|
async test "an autonomous worker takes a stopped watch over before the engine resumes it" {
  @app_testkit.with_fake_cli("w-resume", mock="pr-wake.sh", stand_ins=[], rig => {
    let env = rig.env([("CODEX_THREAD_ID", "worker")])
    let holders = [("https://github.com/o/r/pull/3", "gone", "stopped")]

    let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
      if argv[0] == "link" {
        holders[0] = ("https://github.com/o/r/pull/3", "worker", "stopped")
        let answer : Map[String, Json] = {
          "watched": Json::string("https://github.com/o/r/pull/3"),
        }
        answer
      } else {
        status_listing(holders)
      }
    }

    let linked = link_pr(
      env,
      "https://github.com/o/r/pull/3",
      origin=_ => true,
      pr_wake=invoke,
    )

    assert_eq(
      linked.get("watched"),
      Some(Json::string("https://github.com/o/r/pull/3")),
    )
  })
}

///|
async test "an autonomous link the watch does not record for the worker fails" {
  @app_testkit.with_fake_cli("w-unrecorded", mock="pr-wake.sh", stand_ins=[], rig => {
    let env = rig.env([("CODEX_THREAD_ID", "worker")])

    for listed in [[], [("https://github.com/o/r/pull/3", "other", "watching")]] {
      let seen : Array[Bool] = []

      let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
        if argv[0] == "link" {
          let answer : Map[String, Json] = {
            "watched": Json::string("https://github.com/o/r/pull/3"),
          }
          answer
        } else if seen.is_empty() {
          seen.push(true)
          status_listing([])
        } else {
          status_listing(listed)
        }
      }

      let error = @app_testkit.failure_of(() => {
        ignore(
          link_pr(
            env,
            "https://github.com/o/r/pull/3",
            origin=_ => true,
            pr_wake=invoke,
          ),
        )
      })

      assert_true(error.contains("is not watched for worker"))
    }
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
