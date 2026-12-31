///|
fn mock_path() -> String {
  "\{@env.current_dir().unwrap()}/app/workflow/supervision/observation_mock.sh"
}

///|
async test "only the exact host conflict exit and reason confirms an unsaved report" {
  for
    (status, body, conflict) in [
      (
        "4", "{\"outcome\":\"rejected\",\"reason\":\"report_revision_conflict\"}",
        true,
      ),
      (
        "0", "{\"outcome\":\"rejected\",\"reason\":\"report_revision_conflict\"}",
        false,
      ),
      (
        "1", "{\"outcome\":\"rejected\",\"reason\":\"report_revision_conflict\"}",
        false,
      ),
      ("4", "{\"outcome\":\"rejected\"}", false),
      ("4", "not json", false),
    ] {
    let answer = Some(
      run_command(
        @environment.Env::new({
          "PATH": "/bin:/usr/bin",
          "FAKE_REPORT_STATUS": status,
          "FAKE_REPORT_BODY": body,
        }),
        ["harnexus", "autonomy", "report-write"],
        None,
        which=_ => Some(mock_path()),
      ),
    ) catch {
      _ => None
    }
    assert_eq(answer is Some(_), conflict)
  }
}

///|
async test "Crew queries use the supplied state directory and pr-wake directly" {
  let home = @testkit.scratch("supervision")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(home))
  let env = @environment.Env::new({
    "HOME": home,
    "HARNEXUS_CREW_PR_WAKE": mock_path(),
  })
  let state = run_command(
    env,
    ["harnexus-crew", "state", "--parent", "p", "--generation", "g"],
    None,
    which=_ => None,
  )

  assert_eq(state, {
    "parentThreadId": "p",
    "autonomyGeneration": "g",
    "sessions": [],
  })

  let watches = run_command(env, ["harnexus-crew", "watch", "--status"], None, which=_ => {
    None
  })

  assert_true(
    watches is { "prs": [{ "pending": Number(_, repr=Some("0.0")), .. }], .. },
  )
}

///|
async test "observer delivery preserves JSON on failure and passes argv, stdin and environment separately" {
  for outcome in ["not_sent", "unknown"] {
    let env = @environment.Env::new({
      "FAKE_OUTCOME": outcome,
      "PATH": "/bin:/usr/bin",
    })
    let answer = run_command(
      env,
      ["harnexus", "observer", "event", "fake observer"],
      Some({ "prompt": "a & b" }),
      which=name => if name == "harnexus" { Some(mock_path()) } else { None },
    )

    assert_eq(answer, { "outcome": Json::string(outcome) })
  }
}

///|
async test "PR queries keep URL arguments intact and send no input" {
  let result = run_command(
    @environment.Env::new({ "PATH": "/bin:/usr/bin" }),
    ["gh-loupe", "pr", "overview", "fake?x=1&y=2"],
    None,
    which=name => if name == "gh-loupe" { Some(mock_path()) } else { None },
  )

  assert_true(
    result is { "data": { "required": Number(_, repr=Some("1.0")), .. }, .. },
  )
}

///|
async test "fixed checks reject a nonzero exit even with JSON output" {
  let result = Some(
    run_command(
      @environment.Env::new({ "PATH": "/bin:/usr/bin" }),
      ["gh-loupe", "pr", "checks", "fake"],
      None,
      which=name => if name == "gh-loupe" { Some(mock_path()) } else { None },
    ),
  ) catch {
    _ => None
  }

  assert_true(result is None)
}

///|
async test "missing, unstartable and invalid responses fail observation" {
  for path in [None, Some("/nonexistent/harnexus"), Some(mock_path())] {
    let message = try {
      ignore(
        run_command(
          @environment.Env::new({}),
          ["harnexus", "autonomy", "history", "p"],
          None,
          which=_ => path,
        ),
      )
      "success"
    } catch {
      @failure.TaskFailed(message) => message
    }

    assert_eq(message, "harnexus observation failed")
  }
}
