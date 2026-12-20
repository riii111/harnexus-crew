///|
fn status_listing(
  entries : Array[(String, String, String)],
) -> Map[String, Json] {
  let prs : Array[Json] = entries.map(entry => {
    let (pr, worker, status) = entry
    {
      "pr": Json::string(pr),
      "worker": Json::string(worker),
      "status": Json::string(status),
    }
  })

  { "sender": Json::string("sender"), "prs": Json::array(prs) }
}

///|
const PR : String = "https://github.com/o/r/pull/3"

///|
let worker_env : @environment.Env = @environment.Env::new({
  "CODEX_THREAD_ID": "worker",
})

///|
async test "ordinary links keep pr-wake's ownership rules and an unreadable origin links nothing" {
  let calls = []

  let invoke : async (Array[String]) -> Map[String, Json] raise @failure.TaskFailed = argv => {
    calls.push(argv)
    { "watched": "pr", "warning": "warning" }
  }

  let linked = link_pr(worker_env, PR, origin=_ => false, pr_wake=invoke)

  assert_eq(linked.get("warning"), Some("warning"))
  assert_eq(calls, [["link", PR]])

  let error = @app_testkit.failure_of(() => {
    link_pr(
      worker_env,
      PR,
      origin=_ => @failure.fail("origin unavailable"),
      pr_wake=invoke,
    )
  })

  assert_true(error.contains("origin unavailable"))
  assert_eq(calls.length(), 1)
}

///|
async fn worker_link(
  calls : Array[Array[String]],
  before : Array[(String, String, String)],
  after : Array[(String, String, String)],
  url~ : String = PR,
  response~ : Map[String, Json] = { "watched": Json::string(PR) },
) -> Map[String, Json] raise @failure.TaskFailed {
  let mut linked = false

  link_pr(worker_env, url, origin=_ => true, pr_wake=argv => {
    calls.push(argv)

    if argv[0] == "link" {
      linked = true
      response
    } else {
      status_listing(if linked { after } else { before })
    }
  })
}

///|
async test "an autonomous worker links its own PR once and checks the watch" {
  let calls = []
  let before = [
    ("https://github.com/o/r/pull/9", "other", "watching"),
    ("https://github.com/O/R/pull/3", "previous", "ended"),
  ]
  let own = (PR, "worker", "draft")
  let after = [..before, own]
  let url = "https://github.com/O/R/pull/3?tab=files"
  let response : Map[String, Json] = {
    "threadId": "worker",
    "watched": Json::string(PR),
    "warning": "no sender",
  }
  let linked = worker_link(calls, before, after, url~, response~)

  assert_eq(linked.get("watched"), Some(Json::string(PR)))
  assert_eq(linked.get("warning"), Some("no sender"))
  assert_eq(linked.get("skipped"), None)
  assert_eq(calls, [["status", "--json"], ["link", url], ["status", "--json"]])
  calls.clear()
  ignore(worker_link(calls, after, [..after, own], response~))

  assert_eq(calls.filter(argv => argv[0] == "link"), [["link", PR]])
  assert_false(calls.iter().any(argv => argv.contains("--take-over")))
}

///|
async test "an autonomous worker leaves a PR watched for another chat as it is" {
  let calls = []
  let held = [(PR, "other", "halted")]
  let left = worker_link(calls, held, held)

  assert_eq(left.get("watched"), Some(Json::null()))
  assert_eq(left.get("skipped"), Some("watched_by_another_chat"))
  assert_eq(left.get("watchedBy"), Some("other"))
  assert_true(left.get("warning") is Some(String(_)))
  assert_eq(calls, [["status", "--json"]])
}

///|
async test "a stopped watch transfers to the new worker before resuming" {
  let linked = worker_link([], [(PR, "gone", "stopped")], [
    (PR, "worker", "stopped"),
  ])

  assert_eq(linked.get("watched"), Some(Json::string(PR)))
}

///|
async test "an autonomous link the watch does not record for the worker fails" {
  for listed in [[], [(PR, "other", "watching")]] {
    let calls = []
    let error = @app_testkit.failure_of(() => worker_link(calls, [], listed))

    assert_true(error.contains("is not watched for worker"))
    assert_eq(calls, [["status", "--json"], ["link", PR], ["status", "--json"]])
  }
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

      assert_eq(stopped, { "watch": "stopped" })
      assert_true(rig.ran(name="pr-wake-engine"))
      assert_false(rig.ran(name="pr-wake"))
    },
  )
}
