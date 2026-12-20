///|
async test "the bridge receives one versioned request and returns an unversioned answer" {
  @app_testkit.with_bridge(
    "call-10",
    _ => Some("{\"version\":1,\"outcome\":\"done\",\"result\":{}}"),
    (path, lines) => {
      let answer = call_json(bridge_env(path), "name_thread", {
        "name": Json::string("Impl TR1"),
      })

      assert_eq(lines, [
        "{\"version\":1,\"threadId\":\"w1\",\"tool\":\"name_thread\",\"arguments\":{\"name\":\"Impl TR1\"}}",
      ])
      assert_eq(answer, "{\"outcome\":\"done\",\"result\":{}}")
    },
  )
}

///|
async test "a bridge's answer keeps every field" {
  @app_testkit.with_bridge(
    "call-2",
    _ => {
      Some(
        "{\"version\":1,\"result\":[1],\"outcome\":\"newly_added\",\"later\":{\"a\":null}}",
      )
    },
    (path, _) => {
      let answer = call_json(bridge_env(path), "create_thread", {})

      assert_eq(
        @jsonio.parse(answer),
        @jsonio.parse(
          "{\"result\":[1],\"outcome\":\"newly_added\",\"later\":{\"a\":null}}",
        ),
      )
    },
  )
}

///|
async test "a call sent without an answer in time is unknown" {
  @testkit.serial(() => {
    @app_testkit.with_bridge("call-6", _ => None, (path, lines) => {
      let answer = call_json(
        bridge_env(path),
        "create_thread",
        {},
        timeout_ms=50,
      )

      assert_eq(
        answer, "{\"outcome\":\"unknown\",\"error\":\"no answer: ETIMEDOUT\"}",
      )
      assert_eq(lines.length(), 1)
    })
  })
}

///|
async test "an answer without an outcome is unknown" {
  for reply in ["{\"version\":1}", "{\"outcome\":3}", "[]", "nope", ""] {
    @app_testkit.with_bridge("call-7", _ => Some(reply), (path, _) => {
      let answer = call_json(bridge_env(path), "create_thread", {})

      assert_eq(
        answer,
        "{\"outcome\":\"unknown\",\"error\":\"no answer: answer without outcome\"}",
        msg=reply,
      )
    })
  }
}

///|
async test "a bridge that hangs up on the call leaves it unknown" {
  @testkit.with_server(
    @app_testkit.socket_path("call-8"),
    stream => ignore(@testkit.read_request(stream)),
    path => {
      let answer = call_json(bridge_env(path), "create_thread", {})

      assert_eq(
        answer, "{\"outcome\":\"unknown\",\"error\":\"no answer: answer without outcome\"}",
      )
    },
  )
}

///|
async test "a socket path nobody listens on leaves the call unsent, with a hint to open the app" {
  let answer = call_json(
    @app_testkit.env_of([("HARNEXUS_CALL_SOCKET", "/nonexistent/call.sock")]),
    "create_thread",
    {},
  )

  assert_eq(
    answer,
    failed_json(
      "not_sent",
      "/nonexistent/call.sock: ENOENT; no bridge has opened the socket; \{SOCKET_HINT}",
    ),
  )
}

///|
async test "a socket left by an exited bridge leaves the call unsent, with a hint to run again" {
  let path = @app_testkit.socket_path("call-9")
  @testkit.close_fd(@testkit.listen(path))
  defer @testkit.remove_file(path)

  let answer = call_json(
    @app_testkit.env_of([("HARNEXUS_CALL_SOCKET", path)]),
    "x",
    {},
  )

  assert_eq(
    answer,
    failed_json(
      "not_sent",
      "\{path}: ECONNREFUSED; a bridge that has exited left the socket; the running bridge takes it over within seconds, so run again, and reopen the app if it persists",
    ),
  )
}

///|
async test "a socket turned off leaves the call unsent" {
  let answer = call_json(
    @app_testkit.env_of([("HARNEXUS_CALL_SOCKET", "off")]),
    "x",
    {},
  )

  assert_eq(
    answer,
    failed_json("not_sent", "the call socket is off (HARNEXUS_CALL_SOCKET=off)"),
  )
}

///|
async test "a socket setting the environment refuses leaves the call unsent with its message" {
  for
    env in [
      @app_testkit.env_of([("HARNEXUS_CALL_SOCKET", "call.sock")]),
      @app_testkit.env_of([
        ("HOME", "/h"),
        ("HARNEXUS_STATE_PATH", "state.json"),
      ]),
    ] {
    let refusal = @app_testkit.failure_of(() => {
      @environment.resolve_caller_socket(env)
    })

    assert_eq(
      call_json(env, "x", {}),
      failed_json("not_sent", refusal),
      msg=refusal,
    )
  }
}

///|
test "a sandbox refusal gets the sandbox hint" {
  for code in ["EPERM", "EACCES"] {
    assert_eq(
      socket_hint(Some(code)),
      "the sandbox blocked the connection; run outside the sandbox",
      msg=code,
    )
  }
}

///|
test "no error code, or an unknown one, gets the general hint" {
  assert_eq(socket_hint(None), SOCKET_HINT, msg="none")

  assert_eq(socket_hint(Some("EOTHER")), SOCKET_HINT, msg="EOTHER")
}

///|
fn bridge_env(path : String) -> @environment.Env {
  @app_testkit.env_of([("HARNEXUS_CALL_SOCKET", path), ("HOME", "/nonexistent")])
}

///|
async fn call_json(
  env : @environment.Env,
  tool : String,
  args : Map[String, Json],
  timeout_ms? : Int32,
) -> String {
  let answer = match timeout_ms {
    Some(limit) => call_app(env, "w1", tool, args, timeout_ms=limit)
    None => call_app(env, "w1", tool, args)
  }

  json_text(answer.to_json())
}
