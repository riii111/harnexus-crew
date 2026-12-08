///|
let autonomy_options : Array[String] = ["--autonomy-generation", "first"]

///|
async fn Rig::review_child(
  self : Rig,
  parent : Context,
) -> String raise @failure.TaskFailed {
  let launch = self.write_launch_file()
  ignore(launch_in(parent, launch_args(launch, extra=autonomy_options)))
  self.write_review_file(extra=",\"workerChatId\":\"child\"")
}

///|
async fn review_autonomously(
  ctx : Context,
  path : String,
  options~ : Array[String] = autonomy_options,
) -> Json raise @failure.TaskFailed {
  review_in(ctx, review_args(path, extra=options), _ => {
    @failure.fail("unexpected Cloud review")
  })
}

///|
async fn resolve_child(
  ctx : Context,
  path : String,
  child : String,
) -> Json raise @failure.TaskFailed {
  resolve_in(ctx, { request: path, sent: true, thread_id: Some(child), })
}

///|
async test "autonomous review keeps the original reviewer, candidate bookkeeping, configured template and settings" {
  with_rig(
    "autonomy-review",
    [done("child"), done("reviewer"), done("reviewer")],
    rig => {
      let parent = rig.context([])
      let review = rig.review_child(parent)
      write_text(
        "\{rig.root}/.config/harnexus/models.json",
        "{\"reviewer\":{\"model\":\"configured-reviewer\",\"thinking\":\"high\"}}",
      )
      let worker = rig.context([("CODEX_THREAD_ID", "child")])
      let ctx = {
        ..worker,
        review_project: caller => {
          if caller != "child" {
            @failure.fail("review project queried for the wrong caller")
          }

          "review-home"
        },
        prompt: (kind, fields) => {
          if !(kind is AutonomousReviewer) ||
            fields["worker_chat_id"] != "child" {
            @failure.fail("wrong review template inputs")
          }

          "\{fields["base"]}...\{fields["head"]}"
        },
      }
      ignore(review_autonomously(ctx, review))
      let first = rig.calls[1]
      let sent = value_of(first.2, "arguments")
      let prompt = @jsonio.as_text(@jsonio.field(sent, "prompt"))

      assert_eq((first.0, first.1), ("child", "autonomy_delegate"))
      assert_eq(value_of(first.2, "parentThreadId"), Json::string("w1"))
      assert_eq(
        @jsonio.field(sent, "model"),
        Json::string("configured-reviewer"),
      )
      assert_eq(@jsonio.field(sent, "thinking"), Json::string("high"))
      assert_true(prompt.has_suffix("\{BASE}...\{HEAD_1}"))
      assert_true(prompt.contains("\"threadId\":\"child\""))
      assert_true(prompt.contains("parentThreadId"))
      assert_true(prompt.contains("\"w1\""))

      let duplicate = @apptestkit.failure_of(() => {
        ignore(review_autonomously(ctx, review))
      })

      assert_true(duplicate.contains("already sent"))
      assert_eq(rig.calls.length(), 2)
      rig.head.val = HEAD_2
      let _ = review_autonomously(
        ctx,
        review,
        options=autonomy_options +
          ["--model", "changed-reviewer", "--thinking", "xhigh"],
      )
      let another = rig.calls[2]

      assert_eq((another.0, another.1), ("child", "autonomy_continue"))
      assert_eq(value_of(another.2, "parentThreadId"), Json::string("w1"))
      assert_eq(value_of(another.2, "threadId"), Json::string("reviewer"))
      assert_eq(value_of(another.2, "model"), Json::string("changed-reviewer"))
      assert_eq(value_of(another.2, "thinking"), Json::string("xhigh"))
      assert_true(
        value_of(first.2, "eventId") != value_of(another.2, "eventId"),
      )
      let status = show_request_state_in(ctx, review)

      assert_eq(@jsonio.field(status, "workerThreadId"), Json::string("child"))
      assert_eq(@jsonio.field(status, "head"), Json::string(HEAD_2))
      assert_eq(@jsonio.field(status, "base"), Json::string(BASE))
      assert_eq(
        @jsonio.field(status, "reviewerThreadId"),
        Json::string("reviewer"),
      )
    },
  )
}

///|
async test "an unrelated parent, old generation and ordinary continuation cannot send an autonomous review" {
  with_rig("autonomy-review-owner", [done("child"), done("reviewer")], rig => {
    let parent = rig.context([])
    let review = rig.review_child(parent)
    let worker = rig.context([("CODEX_THREAD_ID", "child")])
    ignore(review_autonomously(worker, review))
    rig.head.val = HEAD_2

    for
      (caller, flags) in [
        ("other-parent", autonomy_options),
        ("w1", autonomy_options),
        ("child", ["--autonomy-generation", "later"]),
        ("child", []),
      ] {
      let ctx = rig.context([("CODEX_THREAD_ID", caller)])

      let result = @apptestkit.failure_of(() => {
        ignore(review_autonomously(ctx, review, options=flags))
      })

      assert_false(result.is_empty(), msg=caller)
    }

    assert_eq(rig.calls.length(), 2)
  })
}

///|
async test "a legacy parent-owned reviewer continues only from the parent" {
  with_rig(
    "autonomy-review-legacy",
    [done("child"), done("reviewer"), done("reviewer")],
    rig => {
      let parent = rig.context([])
      let review = rig.review_child(parent)
      let worker = rig.context([("CODEX_THREAD_ID", "child")])

      let denied = @apptestkit.failure_of(() => {
        ignore(review_autonomously(parent, review))
      })

      assert_true(denied.contains("only the worker"))
      assert_eq(rig.calls.length(), 1)
      ignore(review_autonomously(worker, review))
      let path = "\{rig.state_dir("review", "\{rig.checkout()}\nchild")}/state.json"
      let state = read_state(path)
      guard state is Object(fields) else { abort("review state missing") }
      fields.remove("autonomyRequesterThreadId")
      write_text(path, state.stringify())
      rig.head.val = HEAD_2

      let wrong_caller = @apptestkit.failure_of(() => {
        ignore(review_autonomously(worker, review))
      })

      assert_false(wrong_caller.is_empty())
      ignore(review_autonomously(parent, review))
      let (caller, tool, payload) = rig.calls[2]

      assert_eq((caller, tool), ("w1", "autonomy_continue"))
      assert_eq(value_of(payload, "threadId"), Json::string("reviewer"))
      assert_true(payload.get("parentThreadId") is None)
      assert_true(
        @jsonio.as_text(value_of(payload, "prompt")).contains(
          "\"threadId\":\"w1\"",
        ),
      )
      assert_eq(
        @jsonio.as_text(value_of(payload, "prompt")),
        "## autonomy-review-return\nレビューの返却先と送信方法はこの節に従う。読み取りのみで独立に検証し、対象 head・判定・根拠を、固定した親と世代 {\"threadId\":\"w1\",\"generation\":\"first\"} へ返す。同じ候補の判定には固定 eventId を使い、prompt とともに harnexus autonomy event の標準入力に渡す。停止・世代違い・送達不明なら別経路へ転送しない。\n検証を終えた判定イベントには、harnexus autonomy --help に acknowledge がある場合だけ completedResult: true を加える。相談や検証不能の報告は従来どおり送る。\n\nreviewer prompt for TR1",
      )
      let shown = show_request_state_in(parent, review)

      assert_eq(@jsonio.field(shown, "head"), Json::string(HEAD_2))
      assert_eq(@jsonio.field(shown, "base"), Json::string(BASE))
    },
  )
}

///|
async test "parent finds worker's unknown review using the original request" {
  with_rig(
    "autonomy-review-parent-pending",
    [
      done("child"),
      @bridge.CallAnswer::failed(Unknown, error="connection lost"),
    ],
    rig => {
      let parent = rig.context([])
      ignore(rig.review_child(parent))
      let review = rig.write_review_file()
      let worker = rig.context([("CODEX_THREAD_ID", "child")])

      let failure = @apptestkit.failure_of(() => {
        ignore(review_autonomously(worker, review))
      })

      assert_false(failure.is_empty())
      let shown = show_request_state_in(parent, review)

      assert_eq(@jsonio.field(shown, "workerThreadId"), Json::string("child"))
      assert_eq(@jsonio.field(shown, "pending"), Json::string("unknown"))
      assert_eq(@jsonio.field(shown, "pendingHead"), Json::string(HEAD_1))
      let resolved = resolve_in(parent, {
        request: review,
        sent: false,
        thread_id: None,
      })

      assert_eq(@jsonio.field(resolved, "status"), Json::string("unknown"))
    },
  )
}

///|
async test "ambiguous parent and worker pending reviews require an explicit worker" {
  with_rig(
    "autonomy-review-ambiguous",
    [
      done("child"),
      @bridge.CallAnswer::failed(Unknown, error="lost parent review"),
      @bridge.CallAnswer::failed(Unknown, error="lost worker review"),
    ],
    rig => {
      let parent = rig.context([])
      ignore(rig.review_child(parent))
      let review = rig.write_review_file()
      let worker = rig.context([("CODEX_THREAD_ID", "child")])
      ignore(
        @apptestkit.failure_of(() => {
          ignore(review_in(parent, review_args(review), rig.review_cloud()))
        }),
      )
      ignore(
        @apptestkit.failure_of(() => ignore(review_autonomously(worker, review))),
      )

      let ambiguous = @apptestkit.failure_of(() => {
        ignore(
          resolve_in(parent, { request: review, sent: false, thread_id: None, }),
        )
      })

      assert_true(ambiguous.contains("set workerChatId"))
      let wrong = rig.write_review_file(extra=",\"workerChatId\":\"reviewer\"")

      let wrong_state = @apptestkit.failure_of(() => {
        ignore(show_request_state_in(parent, wrong))
      })

      let wrong_resolve = @apptestkit.failure_of(() => {
        ignore(
          resolve_in(parent, { request: wrong, sent: false, thread_id: None, }),
        )
      })

      assert_true(wrong_state.contains("workerChatId"))
      assert_true(wrong_resolve.contains("workerChatId"))
      let own = rig.write_review_file(extra=",\"workerChatId\":\"w1\"")
      let own_state = show_request_state_in(parent, own)

      assert_eq(@jsonio.field(own_state, "pending"), Json::string("unknown"))
      ignore(
        resolve_in(parent, { request: own, sent: false, thread_id: None, }),
      )
      let child = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
      let shown = show_request_state_in(parent, child)

      assert_eq(@jsonio.field(shown, "pending"), Json::string("unknown"))
      assert_eq(@jsonio.field(shown, "pendingHead"), Json::string(HEAD_1))
    },
  )
}

///|
async test "host rejection never falls back to an ungated review" {
  with_rig(
    "autonomy-review-stopped",
    [
      done("child"),
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"rejected\",\"message\":\"stale generation\"}",
        ),
      ),
    ],
    rig => {
      let parent = rig.context([])
      let review = rig.review_child(parent)
      let worker = rig.context([("CODEX_THREAD_ID", "child")])

      let failure = @apptestkit.failure_of(() => {
        ignore(review_autonomously(worker, review))
      })

      assert_true(failure.contains("not sent"))
      assert_eq(rig.calls.length(), 2)
      assert_eq(rig.calls[1].1, "autonomy_delegate")
      assert_false(
        exists(
          "\{rig.state_dir("review", "\{rig.checkout()}\nchild")}/pending.json",
        ),
      )
    },
  )
}

///|
fn recovered(child : String, event_id : String) -> @bridge.CallAnswer {
  @bridge.CallAnswer::new(Done, [
    ("threadId", Json::string(child)),
    ("eventId", Json::string(event_id)),
    ("generation", Json::string("first")),
    ("bound", Json::boolean(true)),
  ])
}

///|
async test "explicit resolve recovers the original child receipt, without launching or waking anything" {
  let id = launch_event_id("project\nTR1")
  with_rig(
    "autonomy-recover",
    [
      bridge_answer(
        @jsonio.parse("{\"outcome\":\"unknown\",\"threadId\":\"child\"}"),
      ),
      recovered("child", id),
    ],
    rig => {
      let launch = rig.write_launch_file()
      let parent = rig.context([])
      let pending_path = "\{rig.launch_dir()}/pending.json"

      let failure = @apptestkit.failure_of(() => {
        ignore(launch_in(parent, launch_args(launch, extra=autonomy_options)))
      })

      assert_false(failure.is_empty())

      let unrelated = rig.context([("CODEX_THREAD_ID", "unrelated")])

      let wrong_caller = @apptestkit.failure_of(() => {
        ignore(resolve_child(unrelated, launch, "child"))
      })

      assert_false(wrong_caller.is_empty())
      let pending = read_state(pending_path)
      if pending is Object(record) {
        record.remove("autonomyGeneration")
        write_text(pending_path, pending.stringify())

        let denied = @apptestkit.failure_of(() => {
          ignore(resolve_child(parent, launch, "child"))
        })

        assert_false(denied.is_empty())
        assert_eq(read_state(pending_path), pending)
        record["autonomyGeneration"] = Json::string("first")
        write_text(pending_path, pending.stringify())
      }

      assert_eq(rig.calls.length(), 1)
      let result = resolve_child(parent, launch, "child")
      let (caller, tool, fields) = rig.calls[1]

      assert_eq(rig.calls.length(), 2)
      assert_eq((caller, tool), ("w1", "autonomy_recover"))
      assert_eq(value_of(fields, "threadId"), Json::string("child"))
      assert_eq(value_of(fields, "eventId"), Json::string(id))
      assert_eq(value_of(fields, "verified"), Json::boolean(true))
      assert_eq(@jsonio.field(result, "autonomyBound"), Json::boolean(true))
      assert_eq(@jsonio.field(result, "threadId"), Json::string("child"))
      assert_false(exists(pending_path))
    },
  )
}

///|
async test "reviewer create recovery keeps pending unless the host confirms the exact original receipt" {
  with_rig(
    "autonomy-review-recover",
    [
      done("child"),
      @bridge.CallAnswer::failed(Unknown, error="connection lost"),
      recovered("other", "wrong"),
    ],
    rig => {
      let ctx = rig.context([])
      let review = rig.review_child(ctx)

      let worker = rig.context([("CODEX_THREAD_ID", "child")])

      let unknown = @apptestkit.failure_of(() => {
        ignore(review_autonomously(worker, review))
      })

      let sent = @apptestkit.failure_of(() => {
        ignore(resolve_child(worker, review, "reviewer"))
      })

      assert_false(unknown.is_empty())
      assert_false(sent.is_empty())
      assert_eq(rig.calls[2].1, "autonomy_recover")
      assert_eq(value_of(rig.calls[2].2, "parentThreadId"), Json::string("w1"))
      assert_eq(
        value_of(rig.calls[1].2, "eventId"),
        value_of(rig.calls[2].2, "eventId"),
      )
      let status = show_request_state_in(ctx, review)

      assert_eq(@jsonio.field(status, "pending"), Json::string("unknown"))
    },
  )
}

///|
async test "new task guidance is only for confirmed refused autonomous Worker launches" {
  for reason in [Json::null(), Json::string("directory_unknown")] {
    let pending : Map[String, Json] = {
      "status": Json::string("refused"),
      "tool": Json::string("create_thread"),
      "threadId": Json::string("child"),
      "reason": reason,
      "autonomyGeneration": Json::string("first"),
      "request": Json::object({}),
    }
    let refused = @apptestkit.failure_of(() => check_idle(Some(pending)))

    assert_true(refused.contains("resolve --not-sent"))
    assert_true(refused.contains("new taskId"))

    pending["status"] = Json::string("unknown")
    let unknown = @apptestkit.failure_of(() => check_idle(Some(pending)))

    assert_true(unknown.contains("never resend"))
    assert_false(unknown.contains("new taskId"))

    pending["status"] = Json::string("refused")
    pending.remove("autonomyGeneration")
    let manual = @apptestkit.failure_of(() => check_idle(Some(pending)))
    pending["autonomyGeneration"] = Json::string("first")
    pending.remove("request")
    pending["candidate"] = Json::object({})
    let reviewer = @apptestkit.failure_of(() => check_idle(Some(pending)))

    assert_false(manual.contains("new taskId"))
    assert_eq(reviewer, manual)
  }
}
