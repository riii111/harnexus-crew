///|
let autonomy_options : Array[String] = ["--autonomy-generation", "first"]

///|
async test "a delegated worker cannot start an ordinary review before or after its launch record" {
  with_rig("origin-first-review", [done("child"), done("reviewer")], rig => {
    let review = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
    let worker = rig.context([("CODEX_THREAD_ID", "child")])
    let delegated = { ..worker, origin: _ => true, }

    let no_record = @apptestkit.failure_of(() => {
      review_autonomously(delegated, review, options=[])
    })

    assert_true(no_record.contains("original autonomy generation"))

    let pending = @apptestkit.failure_of(() => {
      review_autonomously(delegated, review)
    })

    assert_true(pending.contains("confirmed launch"))
    assert_eq(rig.calls.length(), 0)
    let parent = rig.context([])
    ignore(rig.review_child(parent))

    let omitted = @apptestkit.failure_of(() => {
      review_autonomously(delegated, review, options=[])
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
      review_in(ctx, review_args(review), rig.review_cloud())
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
        review_autonomously(worker, review)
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
        review_autonomously(ctx, review, options=flags)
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
        review_autonomously(worker, review)
      })

      assert_false(failure.is_empty())
      let shown = show_request_state_in(parent, review)

      assert_eq(@jsonio.field(shown, "workerThreadId"), "child")
      assert_eq(@jsonio.field(shown, "pending"), "unknown")
      assert_eq(@jsonio.field(shown, "pendingHead"), Json::string(HEAD_1))
      let resolved = resolve_in(parent, {
        request: review,
        sent: false,
        thread_id: None,
      })

      assert_eq(@jsonio.field(resolved, "status"), "unknown")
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
          review_in(parent, review_args(review), rig.review_cloud())
        }),
      )
      ignore(@apptestkit.failure_of(() => review_autonomously(worker, review)))

      let ambiguous = @apptestkit.failure_of(() => {
        resolve_in(parent, { request: review, sent: false, thread_id: None, })
      })

      assert_true(ambiguous.contains("set workerChatId"))
      let wrong = rig.write_review_file(extra=",\"workerChatId\":\"reviewer\"")

      let wrong_state = @apptestkit.failure_of(() => {
        show_request_state_in(parent, wrong)
      })

      let wrong_resolve = @apptestkit.failure_of(() => {
        resolve_in(parent, { request: wrong, sent: false, thread_id: None, })
      })

      assert_true(wrong_state.contains("workerChatId"))
      assert_true(wrong_resolve.contains("workerChatId"))
      let own = rig.write_review_file(extra=",\"workerChatId\":\"w1\"")
      let own_state = show_request_state_in(parent, own)

      assert_eq(@jsonio.field(own_state, "pending"), "unknown")
      ignore(
        resolve_in(parent, { request: own, sent: false, thread_id: None, }),
      )
      let child = rig.write_review_file(extra=",\"workerChatId\":\"child\"")
      let shown = show_request_state_in(parent, child)

      assert_eq(@jsonio.field(shown, "pending"), "unknown")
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
        review_autonomously(worker, review)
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
    ("generation", "first"),
    ("bound", true),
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
async test "a report is prepared only after the autonomous worker is bound" {
  for bound in [true, false] {
    with_rig(
      "autonomy-launch-report",
      [
        @bridge.CallAnswer::new(Done, [
          ("threadId", "child"),
          ("bound", Json::boolean(bound)),
        ]),
      ],
      rig => {
        let path = rig.write_launch_file()
        let request = @jsonio.parse(launch_request_text())
        guard request is Object(fields) else { abort("fixture") }
        fields["report"] = {
          "title": "Investigation",
          "goal": "Choose an approach",
          "target": "research",
          "expectedPullRequests": [],
        }
        write_text(path, request.stringify())
        let result = launch_in(
          rig.context([]),
          launch_args(path, extra=autonomy_options),
        )

        if bound {
          assert_true(
            @jsonio.field(result, "reportRegistrationInput")
            is {
              "parentThreadId": "w1",
              "generation": "first",
              "taskId": "TR1",
              "workerThreadId": "child",
              "expectedRevision": 0,
              "payload": {
                "goal": "Choose an approach",
                "target": "research",
                ..
              },
              ..
            },
          )
        } else {
          assert_eq(
            @jsonio.field(result, "reportRegistration"),
            "not_attempted_unbound",
          )
        }

        let existing = launch_in(
          rig.context([]),
          launch_args(path, extra=autonomy_options),
        )

        assert_eq(
          @jsonio.field(existing, "reportRegistration"),
          "not_attempted",
        )
        assert_eq(rig.calls.length(), 1)
      },
    )
  }
}

///|
async test "merge worker launch points to finished handoff instructions" {
  for target in ["merge", "draft_pr"] {
    with_rig(
      "autonomy-launch-finished-handoff",
      [@bridge.CallAnswer::new(Done, [("threadId", "child"), ("bound", true)])],
      rig => {
        let path = rig.write_launch_file()
        let request = @jsonio.parse(launch_request_text())
        guard request is Object(fields) else { abort("fixture") }
        fields["completionTarget"] = "merge"
        fields["report"] = {
          "title": "Task",
          "goal": "Deliver",
          "target": Json::string(target),
          "expectedPullRequests": [],
        }
        write_text(path, request.stringify())
        ignore(
          launch_in(rig.context([]), launch_args(path, extra=autonomy_options)),
        )
        let prompt = @jsonio.as_text(
          @jsonio.field(value_of(rig.calls[0].2, "arguments"), "prompt"),
        )
        assert_eq(
          prompt.contains("docs/work-reports.md の workerFinished"),
          target == "merge",
        )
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
        launch_in(parent, launch_args(launch, extra=autonomy_options))
      })

      assert_false(failure.is_empty())

      let unrelated = rig.context([("CODEX_THREAD_ID", "unrelated")])

      let wrong_caller = @apptestkit.failure_of(() => {
        resolve_child(unrelated, launch, "child")
      })

      assert_false(wrong_caller.is_empty())
      let pending = read_state(pending_path)
      if pending is Object(record) {
        record.remove("autonomyGeneration")
        write_text(pending_path, pending.stringify())

        let denied = @apptestkit.failure_of(() => {
          resolve_child(parent, launch, "child")
        })

        assert_false(denied.is_empty())
        assert_eq(read_state(pending_path), pending)
        record["autonomyGeneration"] = "first"
        write_text(pending_path, pending.stringify())
      }

      assert_eq(rig.calls.length(), 1)
      let result = resolve_child(parent, launch, "child")
      let (caller, tool, fields) = rig.calls[1]

      assert_eq(rig.calls.length(), 2)
      assert_eq((caller, tool), ("w1", "autonomy_recover"))
      assert_eq(value_of(fields, "threadId"), "child")
      assert_eq(value_of(fields, "eventId"), Json::string(id))
      assert_eq(value_of(fields, "verified"), true)
      assert_eq(@jsonio.field(result, "autonomyBound"), true)
      assert_eq(@jsonio.field(result, "threadId"), "child")
      let shown = show_request_state_in(parent, launch)

      assert_eq(@jsonio.field(shown, "autonomyBound"), true)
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
        review_autonomously(worker, review)
      })

      let sent = @apptestkit.failure_of(() => {
        resolve_child(worker, review, "reviewer")
      })

      assert_false(unknown.is_empty())
      assert_false(sent.is_empty())
      assert_eq(rig.calls[2].1, "autonomy_recover")
      assert_eq(value_of(rig.calls[2].2, "parentThreadId"), "w1")
      assert_eq(
        value_of(rig.calls[1].2, "eventId"),
        value_of(rig.calls[2].2, "eventId"),
      )
      let status = show_request_state_in(ctx, review)

      assert_eq(@jsonio.field(status, "pending"), "unknown")
    },
  )
}

///|
test "retry guidance is only for confirmed refused autonomous creations" {
  for reason in [Json::null(), "directory_unknown"] {
    let pending : Map[String, Json] = {
      "status": "refused",
      "tool": "create_thread",
      "threadId": "child",
      "reason": reason,
      "autonomyGeneration": "first",
      "request": {},
      "answer": { "outcome": "first_turn_refused" },
    }
    let refused = pending_send_message(pending)

    assert_true(refused.contains("resolve --not-sent"))
    assert_true(refused.contains("verify the first turn did not run"))

    pending["status"] = "unknown"
    let unknown = pending_send_message(pending)

    assert_true(unknown.contains("never resend"))
    assert_false(unknown.contains("--retry-refused"))

    pending["status"] = "refused"
    pending.remove("autonomyGeneration")
    let manual = pending_send_message(pending)
    pending["autonomyGeneration"] = "first"
    pending.remove("request")
    pending["candidate"] = {}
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
          launch_in(parent, launch_args(path, extra=autonomy_options))
        }),
      )
      ignore(
        resolve_in(parent, { request: path, sent: false, thread_id: None, }),
      )

      let blocked = @apptestkit.failure_of(() => {
        launch_in(parent, launch_args(path, extra=autonomy_options))
      })

      assert_true(blocked.contains("--retry-refused"))

      let manual = @apptestkit.failure_of(() => {
        launch_in(parent, launch_args(path))
      })

      assert_false(manual.is_empty())
      assert_eq(rig.calls.length(), 1)
      let result = launch_in(
        parent,
        launch_args(path, extra=autonomy_options + ["--retry-refused"]),
      )

      assert_eq(@jsonio.field(result, "threadId"), "child")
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
      ignore(@apptestkit.failure_of(() => review_autonomously(worker, path)))
      ignore(
        resolve_in(worker, { request: path, sent: false, thread_id: None, }),
      )

      let manual = @apptestkit.failure_of(() => {
        review_autonomously(worker, path, options=[])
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
        review_autonomously(
          worker,
          path,
          options=autonomy_options + ["--retry-refused"],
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

      assert_true(@jsonio.as_text(value_of(rig.calls[2].2, "eventId")) != first)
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
  check_waiting_resolve([])
  check_waiting_resolve(autonomy_options)
}

///|
async fn check_waiting_resolve(extra : Array[String]) -> Unit {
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
          launch_in(parent, launch_args(path, extra~))
        }),
      )
      let mut failure = ""

      @async.with_task_group(group => {
        @store.with_lock(rig.launch_dir(), "autonomy", () => {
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

          if !extra.is_empty() {
            next["autonomyEventId"] = Json::string(
              launch_event_id("project\nTR1") + "-retry-1",
            )
          }

          write_text("\{rig.launch_dir()}/pending.json", current.stringify())
        })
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

    @async.with_task_group(group => {
      @store.with_lock(directory, "autonomy", () => {
        group.spawn_bg(() => {
          ignore(launch_in(parent, launch_args(path, extra=autonomy_options)))
        })

        @async.sleep(150)
        write_text(path, launch_request_text().replace(old="TR1", new="TR2"))
      })
    })

    let state = read_state("\{directory}/state.json")

    assert_eq(@jsonio.field(@jsonio.field(state, "request"), "taskId"), "TR1")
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

    @async.with_task_group(group => {
      @store.with_lock(directory, "autonomy", () => {
        group.spawn_bg(() => ignore(review_autonomously(worker, path)))
        @async.sleep(150)
        let input = read_state(path)
        guard input is Object(fields) else { abort("missing request") }
        fields["taskId"] = "TR2"
        write_text(path, input.stringify())
      })
    })

    let state = read_state("\{directory}/state.json")

    assert_eq(@jsonio.field(@jsonio.field(state, "candidate"), "taskId"), "TR1")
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
          launch_in(parent, launch_args(path, extra=autonomy_options))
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
          launch_in(parent, launch_args(path, extra=autonomy_options))
        }),
      )
      ignore(
        resolve_in(parent, { request: path, sent: false, thread_id: None, }),
      )
      let args = launch_args(path, extra=autonomy_options + ["--retry-refused"])
      ignore(@apptestkit.failure_of(() => launch_in(parent, args)))
      let failure = @apptestkit.failure_of(() => launch_in(parent, args))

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
          launch_in(parent, launch_args(path, extra=autonomy_options))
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

///|
async test "structured reviews register before sending and repeat a head with a new request" {
  with_rig(
    "structured-review",
    [done("child"), done("reviewer"), done("reviewer")],
    rig => {
      let review = rig.review_child(rig.context([]))
      let worker = rig.context([("CODEX_THREAD_ID", "child")])
      let registrations : Array[Json] = []
      let findings : Ref[Json] = Ref([])
      let ctx = {
        ..worker,
        review_protocol: (operation, input) => {
          match operation {
            "review-capabilities" =>
              Some({ "reviewProtocol": 1, "sendProtocol": 1 })
            "review-register" => {
              registrations.push(input.unwrap())
              Some({ "registered": true })
            }
            "review-status" => {
              guard registrations[0] is Object(saved) else { return None }
              let returned = saved.copy()
              returned["reviewerThreadId"] = "reviewer"
              returned["findingIds"] = findings.val
              returned["deliveryOutcome"] = "done"
              returned["verdict"] = "lgtm"
              returned["evidence"] = "checked"
              Some(Json::object(returned))
            }
            _ => None
          }
        },
      }
      ignore(review_autonomously(ctx, review))
      findings.val = ["指摘1", "B:1"]

      assert_true(
        @apptestkit.failure_of(() => review_autonomously(ctx, review)).contains(
          "record each previous finding",
        ),
      )
      assert_eq(rig.calls.length(), 2)
      let return_id = @jsonio.as_text(
        @jsonio.field(registrations[0], "eventId"),
      )

      for (id, update) in [("指摘1", "update-jp"), ("B:1", "update-colon")] {
        ignore(
          record_review_finding_in(ctx, {
            request: review,
            event: update,
            review_event: Some(return_id),
            finding: id,
            base: BASE,
            head: HEAD_1,
            decision: "unknown",
            resolution: "unknown",
          }),
        )
      }

      ignore(review_autonomously(ctx, review))

      assert_eq(registrations.length(), 2)
      assert_eq(rig.calls.length(), 3)
      let first_prompt = @jsonio.as_text(
        @jsonio.field(value_of(rig.calls[1].2, "arguments"), "prompt"),
      )
      let second = rig.calls[2]
      let second_prompt = @jsonio.as_text(value_of(second.2, "prompt"))

      assert_eq(second.1, "autonomy_send")
      assert_eq(value_of(second.2, "generation"), "first")
      assert_eq(value_of(second.2, "threadId"), "reviewer")
      assert_eq(
        value_of(second.2, "eventId"),
        @jsonio.field(registrations[1], "requestEventId"),
      )
      assert_eq(value_of(second.2, "parentThreadId"), Json::null())
      assert_true(first_prompt.contains("\"reviewId\":\"\{return_id}\""))
      let second_return = @jsonio.as_text(
        @jsonio.field(registrations[1], "eventId"),
      )

      assert_true(second_prompt.contains("\"reviewId\":\"\{second_return}\""))
      assert_true(second_prompt.contains("autonomy_send"))
      assert_true(
        @jsonio.field(registrations[0], "head") ==
        @jsonio.field(registrations[1], "head"),
      )
      assert_true(
        @jsonio.field(registrations[0], "eventId") !=
        @jsonio.field(registrations[1], "eventId"),
      )
      assert_true(
        @jsonio.field(registrations[0], "requestEventId") !=
        @jsonio.field(registrations[1], "requestEventId"),
      )
    },
  )
}

///|
async test "unknown registration cannot fall back after the pending request is released" {
  with_rig("registration-unknown", [done("child"), done("reviewer")], rig => {
    let review = rig.review_child(rig.context([]))
    let worker = rig.context([("CODEX_THREAD_ID", "child")])
    let protocol : Ref[Int32] = Ref(1)
    let ctx = {
      ..worker,
      review_protocol: (operation, _) => {
        if operation == "review-capabilities" {
          Some({
            "reviewProtocol": Json::number(protocol.val.to_double()),
            "sendProtocol": 1,
          })
        } else {
          None
        }
      },
    }
    let failure = @apptestkit.failure_of(() => review_autonomously(ctx, review))

    assert_true(failure.contains("result is unknown"))
    assert_eq(rig.calls.length(), 1)
    ignore(resolve_in(ctx, { request: review, sent: false, thread_id: None, }))
    protocol.val = 0
    let fallback = @apptestkit.failure_of(() => review_autonomously(ctx, review))

    assert_true(fallback.contains("do not fall back"))
    assert_eq(rig.calls.length(), 1)
  })
}

///|
async test "a structured first-turn refusal requires an explicit retry" {
  with_rig(
    "structured-refusal",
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
      let review = rig.review_child(rig.context([]))
      let registrations : Array[Json] = []
      let ctx = {
        ..rig.context([("CODEX_THREAD_ID", "child")]),
        review_protocol: (op, payload) => {
          match op {
            "review-capabilities" =>
              Some({ "reviewProtocol": 1, "sendProtocol": 1 })
            "review-register" => {
              registrations.push(payload.unwrap())
              Some({ "registered": true })
            }
            _ => None
          }
        },
      }
      ignore(@apptestkit.failure_of(() => review_autonomously(ctx, review)))
      ignore(
        resolve_in(ctx, { request: review, sent: false, thread_id: None, }),
      )

      let blocked = @apptestkit.failure_of(() => {
        review_autonomously(ctx, review)
      })

      assert_true(blocked.contains("--retry-refused"))
      assert_eq(registrations.length(), 1)
      assert_eq(rig.calls.length(), 2)
      ignore(
        review_autonomously(
          ctx,
          review,
          options=autonomy_options + ["--retry-refused"],
        ),
      )

      assert_eq(registrations.length(), 2)
      assert_true(
        @jsonio.field(registrations[0], "eventId") !=
        @jsonio.field(registrations[1], "eventId"),
      )
    },
  )
}

///|
async test "a mismatched returned event can only be replaced after delivery is reconciled" {
  with_rig(
    "structured-mismatched-return",
    [done("child"), done("reviewer"), done("reviewer")],
    rig => {
      let review = rig.review_child(rig.context([]))
      let registrations : Array[Json] = []
      let delivery : Ref[String] = Ref("unknown")
      let ctx = {
        ..rig.context([("CODEX_THREAD_ID", "child")]),
        review_protocol: (op, payload) => {
          match op {
            "review-capabilities" =>
              Some({ "reviewProtocol": 1, "sendProtocol": 1 })
            "review-register" => {
              registrations.push(payload.unwrap())
              Some({ "registered": true })
            }
            "review-status" => {
              guard registrations[registrations.length() - 1] is Object(saved) else {
                return None
              }
              let returned = saved.copy()
              returned["verdict"] = "not_recorded"
              returned["deliveryOutcome"] = Json::null()
              Some(Json::object(returned))
            }
            _ => None
          }
        },
        history: _ => {
          let first = registrations[0]
          let original_request : Json = {
            "generation": "first",
            "eventId": @jsonio.field(first, "requestEventId"),
            "caller": "child",
            "kind": "delegate",
            "outcome": "done",
          }
          let wrong : Json = {
            "generation": "first",
            "eventId": "wrong-event",
            "caller": "reviewer",
            "kind": "event",
            "outcome": Json::string(delivery.val),
          }

          if registrations.length() == 1 {
            Some([wrong, original_request])
          } else {
            let latest = registrations[registrations.length() - 1]
            let latest_request : Json = {
              "generation": "first",
              "eventId": @jsonio.field(latest, "requestEventId"),
              "caller": "child",
              "kind": "continue",
              "outcome": "done",
            }
            Some([latest_request, wrong, original_request])
          }
        },
      }
      ignore(review_autonomously(ctx, review))

      let missing = @apptestkit.failure_of(() => {
        review_autonomously(ctx, review)
      })

      assert_true(missing.contains("return is unconfirmed"))

      let unconfirmed = @apptestkit.failure_of(() => {
        review_autonomously(
          ctx,
          review,
          options=autonomy_options + ["--replace-return", "wrong-event"],
        )
      })

      assert_true(unconfirmed.contains("delivery is unconfirmed"))
      assert_eq(registrations.length(), 1)
      delivery.val = "done"
      ignore(
        review_autonomously(
          ctx,
          review,
          options=autonomy_options + ["--replace-return", "wrong-event"],
        ),
      )

      assert_eq(registrations.length(), 2)
      assert_true(
        @jsonio.field(registrations[0], "eventId") !=
        @jsonio.field(registrations[1], "eventId"),
      )

      let stale = @apptestkit.failure_of(() => {
        review_autonomously(
          ctx,
          review,
          options=autonomy_options + ["--replace-return", "wrong-event"],
        )
      })

      assert_true(stale.contains("delivery is unconfirmed"))
      assert_eq(registrations.length(), 2)
      assert_eq(rig.calls.length(), 3)
    },
  )
}

///|
test "return recovery rejects missing history and competing receipts" {
  let request : Json = {
    "generation": "g",
    "eventId": "request",
    "caller": "worker",
    "kind": "continue",
    "outcome": "done",
  }
  let wrong : Json = {
    "generation": "g",
    "eventId": "wrong",
    "caller": "reviewer",
    "kind": "event",
    "outcome": "done",
  }
  let original : Json = {
    "generation": "g",
    "eventId": "original",
    "caller": "reviewer",
    "kind": "event",
    "outcome": "unknown",
  }
  let check = fn(entries : Array[Json]) {
    recoverable_return(
      entries, "g", "request", "original", "wrong", "worker", "reviewer",
    )
  }

  assert_true(check([wrong, request]))
  assert_false(check([request, wrong]))
  assert_false(check([wrong]))
  assert_false(check([wrong, request, original]))
  assert_false(check([wrong, wrong, request]))
}

///|
async test "autonomous launch and review require the send capability" {
  for
    capability in [
      Json::null(),
      { "reviewProtocol": 1 },
      { "reviewProtocol": 0, "sendProtocol": 1 },
    ] {
    with_rig("send-capability", [done("child"), done("reviewer")], rig => {
      let parent = rig.context([])
      let launch = rig.write_launch_file()
      let unsupported = {
        ..parent,
        review_protocol: (_, _) => Some(capability),
      }

      let failed = @apptestkit.failure_of(() => {
        launch_in(unsupported, launch_args(launch, extra=autonomy_options))
      })

      assert_true(failed.contains("capability unavailable"))
      assert_eq(rig.calls.length(), 0)

      let review = rig.review_child(parent)
      let worker = rig.context([("CODEX_THREAD_ID", "child")])
      let unsupported_worker = {
        ..worker,
        review_protocol: (_, _) => Some(capability),
      }

      let failed = @apptestkit.failure_of(() => {
        review_autonomously(unsupported_worker, review)
      })

      assert_true(failed.contains("capability unavailable"))
      assert_eq(rig.calls.length(), 1)
    })
  }
}

///|
async test "an autonomous draft permission keeps its original request time on repeated launch" {
  with_rig("draft-candidate-launch", [done("child")], rig => {
    let path = "\{rig.root}/draft-launch.json"
    write_text(
      path, "{\"taskId\":\"TR1\",\"projectId\":\"project\",\"completionTarget\":\"merge\",\"documentRefs\":[\"https://example.com/task\"],\"report\":{\"title\":\"Draft\",\"goal\":\"Draft\",\"target\":\"draft_pr\",\"expectedPullRequests\":[]},\"draftCandidate\":{\"repository\":\"a/b\",\"author\":\"alice\",\"headBranch\":\"feature\",\"baseBranch\":\"main\"}}",
    )
    let parent = rig.context([])
    let args = launch_args(path, extra=autonomy_options)
    ignore(launch_in(parent, args))
    let first = @store.read_records(rig.launch_dir()).loaded
    assert_true(@jsonio.field(first, "draftCandidateRequestedAt") is Number(_))
    assert_eq(@jsonio.field(first, "draftMeasurementVersion"), Json::number(1))
    ignore(launch_in(parent, args))
    let again = @store.read_records(rig.launch_dir()).loaded
    assert_eq(
      @jsonio.field(first, "draftCandidateRequestedAt"),
      @jsonio.field(again, "draftCandidateRequestedAt"),
    )
    assert_eq(rig.calls.length(), 1)
  })
}

///|
async test "new draft measurement does not require candidate permission" {
  with_rig("unpermitted-draft-measurement", [done("child")], rig => {
    let path = "\{rig.root}/draft-launch.json"
    write_text(
      path, "{\"taskId\":\"TR1\",\"projectId\":\"project\",\"completionTarget\":\"merge\",\"documentRefs\":[\"https://example.com/task\"],\"report\":{\"title\":\"Draft\",\"goal\":\"Draft\",\"target\":\"merge\",\"expectedPullRequests\":[]}}",
    )
    ignore(
      launch_in(rig.context([]), launch_args(path, extra=autonomy_options)),
    )
    let state = @store.read_records(rig.launch_dir()).loaded
    assert_eq(@jsonio.field(state, "draftMeasurementVersion"), Json::number(1))
    assert_true(@jsonio.field(state, "draftCandidateRequestedAt") is Null)
  })
}
