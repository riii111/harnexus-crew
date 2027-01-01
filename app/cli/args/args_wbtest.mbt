///|
test "option values, repetition and termination" {
  check_commands([
    (
      "launch",
      ["--request", "a"],
      "launch request=a model=(none) thinking=(none)",
    ),
    (
      "launch",
      ["--request=a=b", "--model", "-"],
      "launch request=a=b model=- thinking=(none)",
    ),
    (
      "launch",
      ["--request", "a", "--request", "b", "--request="],
      "launch request= model=(none) thinking=(none)",
    ),
    ("check", ["--"], "check"),
    ("dispatch-state", ["item.yaml"], "dispatch-state item.yaml"),
    ("dispatch-state", [], "usage: expected an item path"),
    ("dispatch-purpose", [], "dispatch-purpose"),
    ("dispatch-check", [], "dispatch-check"),
    (
      "launch",
      ["--request", "a", "--"],
      "launch request=a model=(none) thinking=(none)",
    ),
    (
      "launch",
      ["--request=--x"],
      "launch request=--x model=(none) thinking=(none)",
    ),
    (
      "launch",
      ["--request"],
      "usage: Option '--request <value>' argument missing",
    ),
  ])
}

///|
test "help takes precedence over a missing request but not a bad option" {
  check_commands([
    ("launch", ["-h"], "help"),
    ("launch", ["--help"], "help"),
    ("launch", ["--help", "--nope"], "usage: Unknown option '--nope'"),
    ("launch", ["-hh"], "usage: Unknown option '-hh'"),
    ("launch", ["-h", "--nope"], "usage: Unknown option '--nope'"),
  ])
}

///|
test "reports requires the fixed parent and generation together" {
  check_commands([
    ("reports", [], "reports"),
    (
      "reports",
      ["--parent", "p", "--generation", "g", "--task-id", "t"],
      "reports",
    ),
    (
      "reports",
      ["--parent", "p"],
      "usage: --parent and --generation are required together for a report",
    ),
    (
      "reports",
      ["--task-id", "t"],
      "usage: --parent and --generation are required together for a report",
    ),
    (
      "reports",
      ["--parent", "p", "--generation", "g", "--selection", "s.json"],
      "usage: Unknown option '--selection'",
    ),
  ])
}

///|
test "review validates request and recovery options and resolve keeps the thread ID" {
  check_commands([
    (
      "review",
      ["--request", "a", "--ask", "q", "--model", "m"],
      "usage: --ask takes none of --update-base, --recover, --model, --thinking and --retry-refused",
    ),
    (
      "review",
      ["--request", "a", "--recover=discard", "--update-base"],
      "review request=a update_base=true discard=true ask=(none)",
    ),
    (
      "review",
      ["--request", "a", "--recover", "other"],
      "usage: --recover must be one of discard",
    ),
    ("review", ["--ask", "q"], "usage: --request is required"),
    (
      "resolve",
      ["--request", "a", "--not-sent", "--thread-id", "t"],
      "resolve request=a sent=false thread=t",
    ),
  ])
}

///|
test "watch requires a single mode" {
  check_commands([
    ("watch", ["--status"], "status"),
    ("watch", ["--link=a"], "link a"),
    ("watch", [], "usage: use exactly one of --status and --link"),
    (
      "watch",
      ["--status", "--link", "a"],
      "usage: use exactly one of --status and --link",
    ),
    ("watch", ["--sender"], "usage: Unknown option '--sender'"),
  ])
}

///|
test "the command determines which options are required" {
  check_commands([
    ("launch", [], "usage: --request is required"),
    ("name", [], "usage: --pr is required"),
    ("name", ["--pr", "1"], "name pr=1"),
    ("state", [], "state all"),
    ("environment", [], "environment"),
  ])
}

///|
test "splitting at the first equals sign preserves Unicode names and values" {
  check_commands([
    ("check", ["--\u{1F600}=1"], "usage: Unknown option '--\u{1F600}'"),
    ("check", ["--\u{E9}=1"], "usage: Unknown option '--\u{E9}'"),
    ("name", ["--pr=\u{1F600}\u{E9}"], "name pr=\u{1F600}\u{E9}"),
  ])
}

///|
fn check_commands(rows : Array[(String, Array[String], String)]) -> Unit raise {
  for (command, args, expected) in rows {
    let invocation = command + " " + args.join(" ")
    let actual = describe_parse(command, args)
    assert_eq((invocation, actual), (invocation, expected))
  }
}

///|
test "an unknown option is refused with its name" {
  let unknown = [
    ("--nope", "--nope"),
    ("--nope=1", "--nope"),
    ("-x", "-x"),
    ("-hx", "-hx"),
    ("-h=1", "-h=1"),
    ("--=x", "--=x"),
    ("---x", "---x"),
    ("--req", "--req"),
  ]

  for option in unknown {
    assert_eq(
      describe_parse("check", [option.0]),
      "usage: Unknown option '\{option.1}'",
      msg=option.0,
    )
  }
}

///|
test "a stray argument is refused" {
  for arg in ["pos", "-", ""] {
    assert_eq(
      describe_parse("check", [arg]),
      "usage: Unexpected argument '\{arg}'. This command does not take positional arguments",
      msg=arg,
    )
  }
}

///|
test "an argument after a lone double dash is refused as a stray argument" {
  for arg in ["--", "--help"] {
    assert_eq(
      describe_parse("check", ["--", arg]),
      "usage: Unexpected argument '\{arg}'. This command does not take positional arguments",
      msg=arg,
    )
  }
}

///|
test "a value that looks like an option is ambiguous" {
  let ambiguous = "usage: Option '--request' argument is ambiguous.\nDid you forget to specify the option argument for '--request'?\nTo specify an option argument starting with a dash use '--request=-XYZ'."

  for value in ["--model", "-1", "--"] {
    assert_eq(
      describe_parse("launch", ["--request", value]),
      ambiguous,
      msg=value,
    )
  }
}

///|
test "state selects a single scope and keeps option error precedence" {
  inspect(
    describe_parse("state", ["--request", "r", "--compact"]),
    content="state request=r compact=true",
  )
  inspect(
    describe_parse("state", ["--parent", "p", "--generation", "g"]),
    content="state parent=p generation=g",
  )
  for
    args in [
      ["--parent", "p", "--compact"],
      ["--generation", "g"],
      ["--request", "r", "--parent", "p", "--generation", "g"],
    ] {
    assert_eq(
      describe_parse("state", args),
      "usage: --parent and --generation must be used together, without --request",
      msg=args.join(" "),
    )
  }
}

///|
test "compact state requires a request" {
  for
    args in [["--compact"], ["--parent", "p", "--generation", "g", "--compact"]] {
    assert_eq(
      describe_parse("state", args),
      "usage: --compact requires --request",
      msg=args.join(" "),
    )
  }
}

///|
test "a flag takes no value" {
  let flags = [
    (["--request", "a", "--update-base=1"], "--update-base"),
    (["--help=1"], "--help"),
  ]

  for flag in flags {
    assert_eq(
      describe_parse("review", flag.0),
      "usage: Option '\{flag.1}' does not take an argument",
      msg=flag.1,
    )
  }
}

///|
test "resolve refuses neither or both of sent and not-sent" {
  let both = ["--request", "a", "--sent", "--not-sent"]
  let neither = ["--request", "a"]

  for argv in [neither, both] {
    assert_eq(
      describe_parse("resolve", argv),
      "usage: exactly one of --sent and --not-sent is required",
      msg=argv.join(" "),
    )
  }
}

///|
fn describe_parse(command : String, rest : Array[String]) -> String {
  try {
    match parse_command(command, rest[:]) {
      Help => "help"
      Run(Launch(a)) =>
        "launch request=\{a.request} model=\{show_option(a.model)} thinking=\{show_option(a.thinking)}"
      Run(Review(a)) =>
        "review request=\{a.request} update_base=\{a.update_base} discard=\{a.discard_pending} ask=\{show_option(a.ask)}"
      Run(ReviewStatus(_, _, _, _, _)) => "review-status"
      Run(Reports(_, _, _, _)) => "reports"
      Run(DraftMeasurements(_, _)) => "draft-measurements"
      Run(ReportWrite(_)) => "report-write"
      Run(ReportPatch(_, _)) => "report-patch"
      Run(ReviewRecord(_)) => "review-record"
      Run(State(Issue(issue))) => "state issue=" + issue
      Run(State(All)) => "state all"
      Run(State(Request(path, compact~))) =>
        "state request=\{path} compact=\{compact}"
      Run(State(Autonomy(parent~, generation~))) =>
        "state parent=\{parent} generation=\{generation}"
      Run(Resolve(a)) =>
        "resolve request=\{a.request} sent=\{a.sent} thread=\{show_option(a.thread_id)}"
      Run(Name(a)) => "name pr=\{a.pr}"
      Run(Watch(Status)) => "status"
      Run(Watch(Link(url))) => "link \{url}"
      Run(Monitor(_)) => "monitor"
      Run(BindObserver(_)) => "bind-observer"
      Run(Rework(_)) => "record-rework"
      Run(CloudWorker(_, _, _)) => "codex-cloud-worker"
      Run(Environment) => "environment"
      Run(DispatchState(path)) => "dispatch-state " + path
      Run(DispatchPurpose) => "dispatch-purpose"
      Run(DispatchCheck) => "dispatch-check"
      Run(Check) => "check"
    }
  } catch {
    UsageError(message) => "usage: " + message
  }
}

///|
fn show_option(value : String?) -> String {
  value.unwrap_or("(none)")
}

///|
test "monitor filters include hidden rows when explicitly requested" {
  for
    args in [
      ["--state=s", "list", "--manifest", "m", "--actor", "none"],
      ["list", "--manifest=m", "--all", "--actor=none", "--state", "s"],
    ] {
    assert_true(
      parse_command("monitor", args[:])
      is Run(
        Monitor(
          {
            action: List(Some("none"), true, compact=false),
            manifest: "m",
            state: "s",
          }
        )
      ),
    )
  }

  for
    args in [
      ["run", "--compact"],
      ["init", "--compact"],
      ["list", "--actor=other"],
      ["--all"],
      ["bad"],
      ["list", "run"],
    ] {
    assert_true(
      describe_parse("monitor", args + ["--manifest=m", "--state=s"]).has_prefix(
        "usage:",
      ),
    )
  }
}

///|
test "cloud worker identity is checked before touching the registry" {
  let id = "96729258-0D86-4771-9F59-6EE4D981EDC5"
  guard parse_command("codex-cloud-worker", ["attach", "a/b", "TASK", id])
    is Run(CloudWorker(Attach(uuid), _, _)) else {
    fail("expected attach")
  }

  assert_eq(uuid, id.to_lower())
  for
    args in [
      ["get", "repo", "id"],
      ["prepare", "a/b", " id"],
      ["attach", "a/b", "id", "invalid"],
    ] {
    assert_true(describe_parse("codex-cloud-worker", args).has_prefix("usage:"))
  }
}
