///|
test "explicit environment overrides and host selection" {
  check_detection([
    (
      "explicit local",
      [("HARNEXUS_EXECUTION_ENV", "local")],
      "{\"environment\":\"local\",\"source\":\"explicit\",\"app\":\"codex\",\"note\":\"set by HARNEXUS_EXECUTION_ENV\"}",
    ),
    (
      "explicit local overrides Codex Cloud",
      [("HARNEXUS_EXECUTION_ENV", "local"), ("CODEX_ENVIRONMENT_ID", "e")],
      "{\"environment\":\"local\",\"source\":\"explicit\",\"app\":\"codex\",\"note\":\"set by HARNEXUS_EXECUTION_ENV\"}",
    ),
    (
      "explicit local keeps T3",
      [("HARNEXUS_EXECUTION_ENV", "local"), ("T3CODE_THREAD_ID", "t")],
      "{\"environment\":\"local\",\"source\":\"explicit\",\"app\":\"t3\",\"note\":\"set by HARNEXUS_EXECUTION_ENV\"}",
    ),
    (
      "explicit cloud without host",
      [("HARNEXUS_EXECUTION_ENV", "cloud")],
      "{\"environment\":\"cloud\",\"source\":\"explicit\",\"host\":null,\"note\":\"set by HARNEXUS_EXECUTION_ENV\"}",
    ),
    (
      "explicit cloud prefers Codex over Claude",
      [
        ("HARNEXUS_EXECUTION_ENV", "cloud"),
        ("CODEX_ENVIRONMENT_ID", "e"),
        ("CLAUDE_CODE_REMOTE", "true"),
      ],
      "{\"environment\":\"cloud\",\"source\":\"explicit\",\"host\":\"codex\",\"note\":\"set by HARNEXUS_EXECUTION_ENV\"}",
    ),
    (
      "explicit cloud on Claude",
      [("HARNEXUS_EXECUTION_ENV", "cloud"), ("CLAUDE_CODE_REMOTE", "true")],
      "{\"environment\":\"cloud\",\"source\":\"explicit\",\"host\":\"claude\",\"note\":\"set by HARNEXUS_EXECUTION_ENV\"}",
    ),
    (
      "invalid override",
      [("HARNEXUS_EXECUTION_ENV", "x")],
      "refused: HARNEXUS_EXECUTION_ENV must be cloud or local, not \"x\"",
    ),
  ])
}

///|
test "environment markers determine the host without exposing their values" {
  check_detection([
    (
      "Codex ID value stays private",
      [("CODEX_ENVIRONMENT_ID", "secret")],
      "{\"environment\":\"cloud\",\"source\":\"CODEX_ENVIRONMENT_ID\",\"host\":\"codex\",\"note\":\"CODEX_ENVIRONMENT_ID is an observed variable of Codex Cloud tasks, not a documented guarantee; set HARNEXUS_EXECUTION_ENV=cloud|local to decide explicitly\"}",
    ),
    (
      "Claude marker is true",
      [("CLAUDE_CODE_REMOTE", "true")],
      "{\"environment\":\"cloud\",\"source\":\"CLAUDE_CODE_REMOTE\",\"host\":\"claude\",\"note\":\"CLAUDE_CODE_REMOTE is set in Claude Code cloud sessions\"}",
    ),
    (
      "Codex wins over Claude",
      [("CODEX_ENVIRONMENT_ID", "e"), ("CLAUDE_CODE_REMOTE", "true")],
      "{\"environment\":\"cloud\",\"source\":\"CODEX_ENVIRONMENT_ID\",\"host\":\"codex\",\"note\":\"CODEX_ENVIRONMENT_ID is an observed variable of Codex Cloud tasks, not a documented guarantee; set HARNEXUS_EXECUTION_ENV=cloud|local to decide explicitly\"}",
    ),
    (
      "T3 thread selects local without a socket query",
      [("T3CODE_THREAD_ID", "t")],
      "{\"environment\":\"local\",\"source\":\"T3CODE_THREAD_ID\",\"app\":\"t3\",\"note\":\"T3 Code sets T3CODE_THREAD_ID for its agents and the commands they run\"}",
    ),
    (
      "Claude takes precedence over socket",
      [("CLAUDE_CODE_REMOTE", "true"), ("HOME", "/h")],
      "{\"environment\":\"cloud\",\"source\":\"CLAUDE_CODE_REMOTE\",\"host\":\"claude\",\"note\":\"CLAUDE_CODE_REMOTE is set in Claude Code cloud sessions\"}",
    ),
    (
      "numeric marker is not true",
      [("CLAUDE_CODE_REMOTE", "1"), ("HOME", "/h")],
      "ask /h/.local/state/harnexus/call.sock",
    ),
  ])
}

///|
test "socket discovery when the environment is unknown" {
  check_detection([
    (
      "default socket",
      [("HOME", "/h")],
      "ask /h/.local/state/harnexus/call.sock",
    ),
    (
      "absolute socket",
      [("HARNEXUS_CALL_SOCKET", "/s/c.sock")],
      "ask /s/c.sock",
    ),
    ("relative socket", [("HARNEXUS_CALL_SOCKET", "rel")], "nothing to ask"),
    (
      "empty markers are ignored",
      [
        ("HARNEXUS_EXECUTION_ENV", ""),
        ("CODEX_ENVIRONMENT_ID", ""),
        ("T3CODE_THREAD_ID", ""),
        ("HOME", "/h"),
      ],
      "ask /h/.local/state/harnexus/call.sock",
    ),
  ])
}

///|
fn check_detection(
  rows : Array[(String, Array[(String, String)], String)],
) -> Unit raise {
  for (label, input, expected) in rows {
    let actual = detected(input)
    assert_eq((label, actual), (label, expected))
  }
}

///|
test "the T3 variable decides the app before the Codex one" {
  inspect(
    app_of(env_of([("T3CODE_THREAD_ID", "t"), ("CODEX_THREAD_ID", "c")])).name(),
    content="t3",
  )
}

///|
test "an empty T3 variable leaves the app as Codex" {
  inspect(app_of(env_of([("T3CODE_THREAD_ID", "")])).name(), content="codex")
}

///|
test "each app has its own thread variable" {
  inspect(thread_variable(T3), content="T3CODE_THREAD_ID")

  inspect(thread_variable(Codex), content="CODEX_THREAD_ID")
}

///|
test "a relative directory setting is ignored and the directory falls back below HOME" {
  let env = env_of([
    ("HOME", "/h/"),
    ("XDG_CONFIG_HOME", "rel"),
    ("T3CODE_HOME", "t3"),
  ])

  inspect(env.config_home(), content="/h/.config/harnexus")
  inspect(env.t3_home(), content="/h/.t3")
}

///|
test "an absolute directory setting is used as the directory" {
  let env = env_of([("XDG_STATE_HOME", "/xs//z/"), ("CODEX_HOME", "/cx/./a")])

  inspect(env.state_root(), content="/xs/z/harnexus-crew")
  inspect(env.codex_home(), content="/cx/./a")
}

///|
test "an empty HOME is used as it is" {
  inspect(env_of([("HOME", "")]).home(), content="")

  inspect(env_of([("HOME", "")]).config_home(), content=".config/harnexus")
}

///|
test "the call socket sits beside the harnexus state path" {
  let state = env_of([
    ("HOME", "/h"),
    ("HARNEXUS_STATE_PATH", "/a/../b/threads.json"),
  ])

  inspect(resolve_harnexus_state_path(state), content="/a/../b/threads.json")

  inspect(resolve_call_socket_path(state), content="/b/call.sock")
}

///|
test "the call socket path is the one HARNEXUS_CALL_SOCKET gives" {
  inspect(
    resolve_call_socket_path(env_of([("HARNEXUS_CALL_SOCKET", "/s/c.sock")])),
    content="/s/c.sock",
  )
}

///|
test "a caller has no socket when HARNEXUS_CALL_SOCKET is off" {
  assert_eq(
    resolve_caller_socket(env_of([("HOME", "/h")])),
    Some("/h/.local/state/harnexus/call.sock"),
  )

  assert_eq(
    resolve_caller_socket(env_of([("HARNEXUS_CALL_SOCKET", "off")])),
    None,
  )
}

///|
test "the call socket path ignores an off setting and uses the default" {
  inspect(
    resolve_call_socket_path(
      env_of([("HARNEXUS_CALL_SOCKET", "off"), ("HOME", "/h")]),
    ),
    content="/h/.local/state/harnexus/call.sock",
  )
}

///|
test "a relative HARNEXUS_CALL_SOCKET is refused" {
  inspect(
    refusal(() => {
      ignore(
        resolve_call_socket_path(env_of([("HARNEXUS_CALL_SOCKET", "rel")])),
      )
    }),
    content="HARNEXUS_CALL_SOCKET must be on, off or an absolute path",
  )
}

///|
test "a relative HARNEXUS_STATE_PATH is refused" {
  inspect(
    refusal(() => {
      ignore(
        resolve_harnexus_state_path(env_of([("HARNEXUS_STATE_PATH", "rel")])),
      )
    }),
    content="HARNEXUS_STATE_PATH must be an absolute path",
  )
}

///|
fn detected(pairs : Array[(String, String)]) -> String {
  try {
    match detect(env_of(pairs)) {
      Settled(found) => found.to_json().stringify()
      AskSocket(path) => "ask \{path}"
      NothingToAsk => "nothing to ask"
    }
  } catch {
    @failure.TaskFailed(message) => "refused: \{message}"
  }
}

///|
fn env_of(pairs : Array[(String, String)]) -> Env {
  let vars = Map([])

  for pair in pairs {
    let (name, value) = pair
    vars[name] = value
  }

  Env::new(vars)
}

///|
fn refusal(work : () -> Unit raise @failure.TaskFailed) -> String {
  try {
    work()
    "accepted"
  } catch {
    @failure.TaskFailed(message) => message
  }
}
