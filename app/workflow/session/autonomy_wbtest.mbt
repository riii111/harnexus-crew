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

///|
async test "autonomous review keeps the original reviewer, candidate bookkeeping, configured template and settings" {
  with_rig(
    "autonomy-review",
    [done("child"), done("reviewer"), done("reviewer")],
    rig => {
      let parent = rig.context([])
      let launch = rig.write_launch_file()
      let options = ["--autonomy-generation", "first"]
      ignore(launch_in(parent, launch_args(launch, extra=options)))
      let review = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
      write_text(
        "\{rig.root}/.config/harnexus/models.json",
        "{\"reviewer\":{\"model\":\"configured-reviewer\",\"thinking\":\"high\"}}",
      )
      let ctx = {
        ..parent,
        review_project: caller => {
          if caller != "w1" {
            @failure.fail("review project queried for the wrong caller")
          }

          "review-home"
        },
        prompt: (kind, fields) => {
          if !(kind is AutonomousReviewer) ||
            fields["worker_chat_id"] != "child" {
            @failure.fail("wrong review template inputs")
          }

          "configured template \{fields["base"]}...\{fields["head"]}"
        },
      }
      let invoke = async fn(
        extra : Array[String],
      ) -> Json raise @failure.TaskFailed {
        review_in(
          ctx,
          review_args(review, extra=options + extra),
          rig.review_cloud(),
        )
      }
      ignore(invoke([]))
      let first = rig.calls[1]
      let sent = value_of(first.2, "arguments")
      let prompt = @jsonio.as_text(@jsonio.field(sent, "prompt"))

      assert_eq(first.0, "w1")
      assert_eq(first.1, "autonomy_delegate")
      assert_eq(
        @jsonio.field(sent, "model"),
        Json::string("configured-reviewer"),
      )
      assert_eq(@jsonio.field(sent, "thinking"), Json::string("high"))
      assert_true(prompt.contains("configured template \{BASE}...\{HEAD_1}"))
      assert_true(prompt.has_prefix("## autonomy-review-return"))
      assert_true(prompt.contains("\"threadId\":\"w1\""))

      rig.head.val = HEAD_2
      let later = invoke(["--model", "changed-reviewer", "--thinking", "xhigh"])
      let another = rig.calls[2]

      assert_eq(another.0, "w1")
      assert_eq(another.1, "autonomy_continue")
      assert_eq(value_of(another.2, "threadId"), Json::string("reviewer"))
      assert_eq(value_of(another.2, "model"), Json::string("changed-reviewer"))
      assert_eq(value_of(another.2, "thinking"), Json::string("xhigh"))
      assert_true(
        value_of(first.2, "eventId") != value_of(another.2, "eventId"),
      )
      assert_eq(@jsonio.field(later, "threadId"), Json::string("reviewer"))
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
    let launch = rig.write_launch_file()
    let review = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
    let options = ["--autonomy-generation", "first"]
    ignore(launch_in(parent, launch_args(launch, extra=options)))
    ignore(
      review_in(parent, review_args(review, extra=options), rig.review_cloud()),
    )
    rig.head.val = HEAD_2

    for
      (caller, flags) in [
        ("other-parent", options),
        ("w1", ["--autonomy-generation", "later"]),
        ("child", []),
      ] {
      let result = try {
        ignore(
          review_in(
            rig.context([("CODEX_THREAD_ID", caller)]),
            review_args(review, extra=flags),
            rig.review_cloud(),
          ),
        )
        ""
      } catch {
        @failure.TaskFailed(message) => message
      }

      assert_true(
        result.contains("confirmed launch") ||
        result.contains("different caller"),
      )
    }

    assert_eq(rig.calls.length(), 2)
  })
}

///|
fn recovered(
  child : String,
  event_id : String,
  bound : Bool,
) -> @bridge.CallAnswer {
  @bridge.CallAnswer::new(Done, [
    ("threadId", Json::string(child)),
    ("eventId", Json::string(event_id)),
    ("generation", Json::string("first")),
    ("bound", Json::boolean(bound)),
  ])
}

///|
async test "explicit resolve recovers the original child receipt, without launching or waking anything" {
  for bound in [true, false] {
    let id = launch_event_id("project\nTR1")
    with_rig(
      "autonomy-recover",
      [
        bridge_answer(
          @jsonio.parse("{\"outcome\":\"unknown\",\"threadId\":\"child\"}"),
        ),
        recovered("child", id, bound),
      ],
      rig => {
        let launch = rig.write_launch_file()
        let parent = rig.context([])
        let options = ["--autonomy-generation", "first"]
        let pending_path = "\{rig.launch_dir()}/pending.json"

        let unknown = try {
          ignore(launch_in(parent, launch_args(launch, extra=options)))
          false
        } catch {
          @failure.TaskFailed(_) => true
        }

        assert_true(unknown)

        // An older pending launch did not store the deterministic receipt ID.
        if !bound && read_state(pending_path) is Object(pending) {
          pending.remove("autonomyEventId")
          write_text(pending_path, Json::object(pending).stringify())
        }

        let resolve : @workflow.ResolveInput = {
          request: launch,
          sent: true,
          thread_id: Some("child"),
        }

        let wrong_caller = try {
          ignore(
            resolve_in(rig.context([("CODEX_THREAD_ID", "unrelated")]), resolve),
          )
          ""
        } catch {
          @failure.TaskFailed(message) => message
        }

        assert_true(wrong_caller.contains("original parent"))
        assert_eq(rig.calls.length(), 1)
        let result = resolve_in(parent, resolve)
        let (caller, tool, fields) = rig.calls[1]

        assert_eq(rig.calls.length(), 2)
        assert_eq((caller, tool), ("w1", "autonomy_recover"))
        assert_eq(value_of(fields, "threadId"), Json::string("child"))
        assert_eq(value_of(fields, "eventId"), Json::string(id))
        assert_eq(value_of(fields, "verified"), Json::boolean(true))
        assert_eq(@jsonio.field(result, "autonomyBound"), Json::boolean(bound))
        assert_eq(@jsonio.field(result, "threadId"), Json::string("child"))
        assert_false(exists(pending_path))
      },
    )
  }
}

///|
async test "reviewer create recovery keeps pending unless the host confirms the exact original receipt" {
  with_rig(
    "autonomy-review-recover",
    [
      done("child"),
      @bridge.CallAnswer::failed(Unknown, error="connection lost"),
      recovered("other", "wrong", true),
    ],
    rig => {
      let ctx = rig.context([])
      let launch = rig.write_launch_file()
      let review = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
      let options = ["--autonomy-generation", "first"]
      ignore(launch_in(ctx, launch_args(launch, extra=options)))

      let unknown = try {
        ignore(
          review_in(ctx, review_args(review, extra=options), rig.review_cloud()),
        )
        ""
      } catch {
        @failure.TaskFailed(message) => message
      }

      let sent = try {
        ignore(
          resolve_in(ctx, {
            request: review,
            sent: true,
            thread_id: Some("reviewer"),
          }),
        )
        ""
      } catch {
        @failure.TaskFailed(message) => message
      }

      assert_true(unknown.contains("unknown"))
      assert_true(sent.contains("host recovery not confirmed"))
      assert_eq(rig.calls[2].1, "autonomy_recover")
      assert_eq(
        value_of(rig.calls[1].2, "eventId"),
        value_of(rig.calls[2].2, "eventId"),
      )
      let status = show_request_state_in(ctx, review)

      assert_eq(@jsonio.field(status, "pending"), Json::string("unknown"))
    },
  )
}
