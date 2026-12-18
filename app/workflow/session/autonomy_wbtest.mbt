///|
let autonomy_options : Array[String] = ["--autonomy-generation", "first"]

///|
async test "a delegated worker cannot start an ordinary review before or after its launch record" {
  with_rig("origin-first-review", [done("child"), done("reviewer")], rig => {
    let review = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
    let worker = rig.context([("CODEX_THREAD_ID", "child")])
    let delegated = { ..worker, origin: _ => true, }

    let no_record = @apptestkit.failure_of(() => {
      ignore(review_autonomously(delegated, review, options=[]))
    })

    assert_true(no_record.contains("original autonomy generation"))

    let pending = @apptestkit.failure_of(() => {
      ignore(review_autonomously(delegated, review))
    })

    assert_true(pending.contains("confirmed launch"))
    assert_eq(rig.calls.length(), 0)
    let parent = rig.context([])
    ignore(rig.review_child(parent))

    let omitted = @apptestkit.failure_of(() => {
      ignore(review_autonomously(delegated, review, options=[]))
    })

    assert_true(omitted.contains("original autonomy generation"))
    assert_eq(rig.calls.length(), 1)
    ignore(review_autonomously(delegated, review))

    assert_eq(rig.calls[1].1, "autonomy_delegate")
  })
}

///|
async test "an unreadable origin never falls back to an ordinary review" {
  with_rig("origin-error", [], rig => {
    let review = rig.write_review_file()
    let worker = rig.context([])
    let ctx = { ..worker, origin: _ => @failure.fail("origin unavailable"), }

    let error = @apptestkit.failure_of(() => {
      ignore(review_in(ctx, review_args(review), rig.review_cloud()))
    })

    assert_true(error.contains("origin unavailable"))
    assert_eq(rig.calls.length(), 0)
  })
}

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
  review_in({ ..ctx, origin: _ => true, }, review_args(path, extra=options), _ => {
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
async test "autonomous review uses the autonomous template and passes reviewer settings through the host gate" {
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
      // Reviewer templates link to this heading in place of the worker-direct reply.
      assert_true(prompt.has_prefix("## autonomy-review-return\n"))
      assert_true(prompt.has_suffix("\{BASE}...\{HEAD_1}"))
      assert_true(prompt.contains("\"threadId\":\"child\""))
      assert_true(prompt.contains("parentThreadId"))
      assert_true(prompt.contains("\"w1\""))
      assert_true(prompt.contains("再送でも入力を変えない"))
      assert_true(prompt.contains("別経路への転送もしない"))
      let first_return = recorded_return_event(rig)

      assert_true(prompt.contains("\"\{first_return}\""))
      assert_eq(
        @jsonio.field(show_request_state_in(ctx, review), "returnDelivery"),
        {
          "status": "unverifiable",
          "eventId": Json::string(first_return),
          "reason": "history_unavailable",
        },
      )
      rig.history.val = Some([
        {
          "generation": "first",
          "eventId": Json::string(first_return),
          "caller": "reviewer",
          "kind": "event",
          "outcome": "done",
        },
      ])

      assert_eq(
        @jsonio.field(
          show_request_state_in(ctx, review, compact=true),
          "returnDelivery",
        ),
        { "status": "processed", "eventId": Json::string(first_return) },
      )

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
      let second_return = recorded_return_event(rig)

      assert_true(second_return != first_return)
      assert_true(
        @jsonio.as_text(value_of(another.2, "prompt")).contains(
          "\"\{second_return}\"",
        ),
      )
      assert_eq(
        @jsonio.field(show_request_state_in(ctx, review), "returnDelivery"),
        {
          "status": "unverifiable",
          "eventId": Json::string(second_return),
          "reason": "history_out_of_range",
        },
      )
    },
  )
}

///|
fn recorded_return_event(rig : Rig) -> String {
  let directory = rig.state_dir("review", "\{rig.checkout()}\nchild")
  let records = @store.read_records(directory) catch {
    failed => abort(failed.message())
  }

  let record = match records.pending {
    Some(pending) => pending
    None => records.loaded
  }

  @jsonio.as_text(@jsonio.field(record, "autonomyReturnEventId"))
}

///|
async test "a review request that was not sent keeps its return event ID when sent again" {
  with_rig(
    "autonomy-review-unsent",
    [
      done("child"),
      @bridge.CallAnswer::failed(NotSent, error="bridge down"),
      done("reviewer"),
    ],
    rig => {
      let parent = rig.context([])
      let review = rig.review_child(parent)
      let worker = rig.context([("CODEX_THREAD_ID", "child")])

      let unsent = @apptestkit.failure_of(() => {
        ignore(review_autonomously(worker, review))
      })

      assert_true(unsent.contains("was not sent"))
      ignore(review_autonomously(worker, review))
      let prompt_of = fn(call : (String, String, Map[String, Json])) {
        @jsonio.field(value_of(call.2, "arguments"), "prompt")
      }

      assert_eq(prompt_of(rig.calls[2]), prompt_of(rig.calls[1]))
      assert_true(
        @jsonio.as_text(prompt_of(rig.calls[2])).contains(
          "\"\{recorded_return_event(rig)}\"",
        ),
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
async test "launch reports and persists the creation binding including a stopped generation" {
  for bound in [Json::boolean(true), Json::boolean(false), Json::null()] {
    with_rig(
      "autonomy-binding",
      [
        @bridge.CallAnswer::new(Done, [
          ("threadId", Json::string("child")),
          ("bound", bound),
        ]),
      ],
      rig => {
        let parent = rig.context([])
        let launch = rig.write_launch_file()
        let result = launch_in(
          parent,
          launch_args(launch, extra=autonomy_options),
        )

        assert_eq(@jsonio.field(result, "autonomyBound"), bound)
        let existing = launch_in(
          parent,
          launch_args(launch, extra=autonomy_options),
        )

        assert_eq(@jsonio.field(existing, "autonomyBound"), bound)
        let shown = show_request_state_in(parent, launch)

        assert_eq(@jsonio.field(shown, "autonomyBound"), bound)
        let saved = read_state("\{rig.launch_dir()}/state.json")
        guard saved is Object(fields) else { abort("missing state") }
        fields.remove("autonomyBound")
        write_text("\{rig.launch_dir()}/state.json", saved.stringify())
        let legacy = launch_in(
          parent,
          launch_args(launch, extra=autonomy_options),
        )
        let legacy_shown = show_request_state_in(parent, launch)

        assert_eq(@jsonio.field(legacy, "autonomyBound"), bound)
        assert_eq(@jsonio.field(legacy_shown, "autonomyBound"), bound)
        assert_eq(rig.calls.length(), 1)
      },
    )
  }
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
      let shown = show_request_state_in(parent, launch)

      assert_eq(@jsonio.field(shown, "autonomyBound"), Json::boolean(true))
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
test "retry guidance is only for confirmed refused autonomous creations" {
  for reason in [Json::null(), Json::string("directory_unknown")] {
    let pending : Map[String, Json] = {
      "status": Json::string("refused"),
      "tool": Json::string("create_thread"),
      "threadId": Json::string("child"),
      "reason": reason,
      "autonomyGeneration": Json::string("first"),
      "request": Json::object({}),
      "answer": Json::object({ "outcome": Json::string("first_turn_refused") }),
    }
    let refused = pending_send_message(pending)

    assert_true(refused.contains("resolve --not-sent"))
    assert_true(refused.contains("verify the first turn did not run"))

    pending["status"] = Json::string("unknown")
    let unknown = pending_send_message(pending)

    assert_true(unknown.contains("never resend"))
    assert_false(unknown.contains("--retry-refused"))

    pending["status"] = Json::string("refused")
    pending.remove("autonomyGeneration")
    let manual = pending_send_message(pending)
    pending["autonomyGeneration"] = Json::string("first")
    pending.remove("request")
    pending["candidate"] = Json::object({})
    let reviewer = pending_send_message(pending)

    assert_false(manual.contains("--retry-refused"))
    assert_true(reviewer.contains("--retry-refused"))
  }
}

///|
async test "an archived first-turn refusal requires an explicit retry and preserves the request" {
  with_rig(
    "retry-launch",
    [
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"first_turn_refused\",\"threadId\":\"refused\",\"reason\":\"directory_unknown\"}",
        ),
      ),
      done("child"),
    ],
    rig => {
      let parent = rig.context([])
      let path = rig.write_launch_file()
      ignore(
        @apptestkit.failure_of(() => {
          ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
        }),
      )
      ignore(
        resolve_in(parent, { request: path, sent: false, thread_id: None, }),
      )

      let blocked = @apptestkit.failure_of(() => {
        ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
      })

      assert_true(blocked.contains("--retry-refused"))

      let manual = @apptestkit.failure_of(() => {
        ignore(launch_in(parent, launch_args(path)))
      })

      assert_false(manual.is_empty())
      assert_eq(rig.calls.length(), 1)
      let result = launch_in(
        parent,
        launch_args(path, extra=autonomy_options + ["--retry-refused"]),
      )

      assert_eq(@jsonio.field(result, "threadId"), Json::string("child"))
      assert_eq(rig.calls.length(), 2)
      assert_eq(
        value_of(rig.calls[1].2, "eventId"),
        Json::string(launch_event_id("project\nTR1") + "-retry-1"),
      )
      ignore(
        launch_in(
          parent,
          launch_args(path, extra=autonomy_options + ["--retry-refused"]),
        ),
      )

      assert_eq(rig.calls.length(), 2)
    },
  )
}

///|
async test "an autonomous review retries a refused first turn at the same head" {
  with_rig(
    "retry-review",
    [
      done("child"),
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"first_turn_refused\",\"threadId\":\"refused\",\"reason\":\"directory_unknown\"}",
        ),
      ),
      done("reviewer"),
    ],
    rig => {
      let parent = rig.context([])
      let path = rig.review_child(parent)
      let worker = rig.context([("CODEX_THREAD_ID", "child")])
      ignore(
        @apptestkit.failure_of(() => ignore(review_autonomously(worker, path))),
      )
      ignore(
        resolve_in(worker, { request: path, sent: false, thread_id: None, }),
      )

      let manual = @apptestkit.failure_of(() => {
        ignore(review_autonomously(worker, path, options=[]))
      })

      assert_false(manual.is_empty())
      assert_eq(rig.calls.length(), 2)
      let refused_prompt = @jsonio.field(
        value_of(rig.calls[1].2, "arguments"),
        "prompt",
      )
      rig.base.val = HEAD_1
      rig.head.val = HEAD_2

      let changed = @apptestkit.failure_of(() => {
        ignore(
          review_autonomously(
            worker,
            path,
            options=autonomy_options + ["--retry-refused"],
          ),
        )
      })

      assert_true(changed.contains("original request and head"))
      assert_eq(rig.calls.length(), 2)
      rig.head.val = HEAD_1
      ignore(
        review_autonomously(
          worker,
          path,
          options=autonomy_options + ["--retry-refused"],
        ),
      )

      assert_eq(rig.calls.length(), 3)
      let first = @jsonio.as_text(value_of(rig.calls[1].2, "eventId"))

      assert_eq(
        value_of(rig.calls[2].2, "eventId"),
        Json::string(first + "-retry-1"),
      )
      let retried = recorded_return_event(rig)
      let retried_prompt = @jsonio.as_text(
        @jsonio.field(value_of(rig.calls[2].2, "arguments"), "prompt"),
      )

      assert_true(retried_prompt.contains("\"\{retried}\""))
      assert_false(@jsonio.as_text(refused_prompt).contains(retried))
      let shown = show_request_state_in(worker, path)

      assert_eq(@jsonio.field(shown, "head"), Json::string(HEAD_1))
      assert_eq(@jsonio.field(shown, "base"), Json::string(BASE))
    },
  )
}

///|
async test "a waiting resolve cannot delete the next unknown attempt" {
  with_rig(
    "resolve-changed-pending",
    [
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"first_turn_refused\",\"threadId\":\"refused\"}",
        ),
      ),
    ],
    rig => {
      let parent = rig.context([])
      let path = rig.write_launch_file()
      ignore(
        @apptestkit.failure_of(() => {
          ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
        }),
      )
      let lock_path = "\{rig.launch_dir()}/autonomy.lock"
      let token = @store.acquire(lock_path, "test")
      let mut failure = ""

      @async.with_task_group(group => {
        group.spawn_bg(() => {
          failure = @apptestkit.failure_of(() => {
            ignore(
              resolve_in(parent, {
                request: path,
                sent: false,
                thread_id: None,
              }),
            )
          })
        })

        @async.sleep(150)
        let current = read_state("\{rig.launch_dir()}/pending.json")
        write_text(
          "\{rig.launch_dir()}/history.json",
          Json::array([current]).stringify(),
        )
        guard current is Object(next) else { abort("missing pending") }
        next["status"] = Json::string("unknown")
        next["autonomyEventId"] = Json::string(
          launch_event_id("project\nTR1") + "-retry-1",
        )
        write_text("\{rig.launch_dir()}/pending.json", current.stringify())
        @store.release(lock_path, token)
      })

      assert_true(failure.contains("operation changed"))
      let shown = show_request_state_in(parent, path)

      assert_eq(@jsonio.field(shown, "pending"), Json::string("unknown"))
      assert_true(exists("\{rig.launch_dir()}/pending.json"))
      assert_eq(rig.calls.length(), 1)
    },
  )
}

///|
async test "a waiting launch uses the request that selected its lock" {
  with_rig("launch-locked-request", [done("child")], rig => {
    let parent = rig.context([])
    let path = rig.write_launch_file()
    let directory = rig.launch_dir()
    @store.prepare_directory(directory) catch {
      _ => abort("prepare failed")
    }
    let token = @store.acquire("\{directory}/autonomy.lock", "test")

    @async.with_task_group(group => {
      group.spawn_bg(() => {
        ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
      })

      @async.sleep(150)
      write_text(path, launch_request_text().replace(old="TR1", new="TR2"))
      @store.release("\{directory}/autonomy.lock", token)
    })

    let state = read_state("\{directory}/state.json")

    assert_eq(
      @jsonio.field(@jsonio.field(state, "request"), "taskId"),
      Json::string("TR1"),
    )
    assert_eq(rig.calls.length(), 1)
    assert_false(
      exists("\{rig.state_dir("launch", "project\nTR2")}/state.json"),
    )
  })
}

///|
async test "a waiting review uses the request that selected its lock" {
  with_rig("review-locked-request", [done("child"), done("reviewer")], rig => {
    let parent = rig.context([])
    let path = rig.review_child(parent)
    let worker = rig.context([("CODEX_THREAD_ID", "child")])
    let directory = rig.state_dir("review", "\{rig.checkout()}\nchild")
    @store.prepare_directory(directory) catch {
      _ => abort("prepare failed")
    }
    let token = @store.acquire("\{directory}/autonomy.lock", "test")

    @async.with_task_group(group => {
      group.spawn_bg(() => ignore(review_autonomously(worker, path)))
      @async.sleep(150)
      let input = read_state(path)
      guard input is Object(fields) else { abort("missing request") }
      fields["taskId"] = Json::string("TR2")
      write_text(path, input.stringify())
      @store.release("\{directory}/autonomy.lock", token)
    })

    let state = read_state("\{directory}/state.json")

    assert_eq(
      @jsonio.field(@jsonio.field(state, "candidate"), "taskId"),
      Json::string("TR1"),
    )
    assert_eq(rig.calls.length(), 2)
  })
}

///|
async test "concurrent explicit retries create only one worker" {
  with_rig(
    "retry-concurrent",
    [
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"first_turn_refused\",\"threadId\":\"refused\"}",
        ),
      ),
      done("child"),
    ],
    rig => {
      let parent = rig.context([])
      let path = rig.write_launch_file()
      ignore(
        @apptestkit.failure_of(() => {
          ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
        }),
      )
      ignore(
        resolve_in(parent, { request: path, sent: false, thread_id: None, }),
      )

      @async.with_task_group(group => {
        for _ in 0..<2 {
          group.spawn_bg(() => {
            ignore(
              launch_in(
                parent,
                launch_args(path, extra=autonomy_options + ["--retry-refused"]),
              ),
            )
          })
        }
      })

      assert_eq(rig.calls.length(), 2)
    },
  )
}

///|
async test "an unknown retry is never sent again" {
  with_rig(
    "retry-unknown",
    [
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"first_turn_refused\",\"threadId\":\"refused\"}",
        ),
      ),
      @bridge.CallAnswer::failed(Unknown, error="lost"),
    ],
    rig => {
      let parent = rig.context([])
      let path = rig.write_launch_file()
      ignore(
        @apptestkit.failure_of(() => {
          ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
        }),
      )
      ignore(
        resolve_in(parent, { request: path, sent: false, thread_id: None, }),
      )
      let args = launch_args(path, extra=autonomy_options + ["--retry-refused"])
      ignore(@apptestkit.failure_of(() => ignore(launch_in(parent, args))))
      let failure = @apptestkit.failure_of(() => ignore(launch_in(parent, args)))

      assert_true(failure.contains("never resend"))
      assert_eq(rig.calls.length(), 2)
    },
  )
}

///|
async test "resolving after history was saved retains one refusal and one retry" {
  with_rig(
    "retry-archive-interrupted",
    [
      bridge_answer(
        @jsonio.parse(
          "{\"outcome\":\"first_turn_refused\",\"threadId\":\"refused\"}",
        ),
      ),
      done("child"),
    ],
    rig => {
      let parent = rig.context([])
      let path = rig.write_launch_file()
      ignore(
        @apptestkit.failure_of(() => {
          ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
        }),
      )
      let pending = read_state("\{rig.launch_dir()}/pending.json")
      write_text(
        "\{rig.launch_dir()}/history.json",
        Json::array([pending]).stringify(),
      )
      ignore(
        resolve_in(parent, { request: path, sent: false, thread_id: None, }),
      )
      let history = read_state("\{rig.launch_dir()}/history.json")
      guard history is Array(entries) else { abort("missing history") }

      assert_eq(entries.length(), 1)
      ignore(
        launch_in(
          parent,
          launch_args(path, extra=autonomy_options + ["--retry-refused"]),
        ),
      )

      assert_eq(rig.calls.length(), 2)
      assert_eq(
        value_of(rig.calls[1].2, "eventId"),
        Json::string(launch_event_id("project\nTR1") + "-retry-1"),
      )
    },
  )
}
