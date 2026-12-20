///|
async test "records only explicit finding states, deduplicates retries and rejects conflicting event IDs" {
  with_rig("finding-record", [], rig => {
    let request = rig.write_review_file()
    @store.save_json(
      "\{rig.launch_dir()}/state.json",
      { "threadId": "w1" },
      exclusive=false,
    )
    @store.save_json(
      "\{rig.review_dir()}/state.json",
      {
        "reviewer": "r1",
        "candidate": {
          "taskId": "TR1",
          "workerChatId": "w1",
          "base": Json(BASE),
          "head": Json(HEAD_1),
        },
      },
      exclusive=false,
    )
    let args : @workflow.ReviewRecordInput = {
      request,
      event: "event-1",
      finding: "B1",
      base: BASE,
      head: HEAD_1,
      decision: "accepted",
      resolution: "unknown",
    }
    let ctx = rig.context([])
    let first = record_review_finding_in(ctx, args)

    assert_eq(@jsonio.field(first, "recorded"), Json::boolean(true))
    let again = record_review_finding_in(ctx, args)

    assert_eq(@jsonio.field(again, "recorded"), Json::boolean(false))
    let path = @jsonio.as_text(@jsonio.field(first, "path"))
    let saved = match read_state(path) {
      Array(items) => items[0]
      _ => abort("expected finding events")
    }

    assert_eq(@jsonio.field(saved, "decision"), Json::string("accepted"))
    assert_eq(@jsonio.field(saved, "resolution"), Json::string("unknown"))
    assert_true(
      @apptestkit.failure_of(() => {
        record_review_finding_in(ctx, { ..args, resolution: "resolved", })
      }).contains("different fields"),
    )
    assert_true(
      @apptestkit.failure_of(() => {
        record_review_finding_in(ctx, { ..args, event: "bad/secret", })
      }).contains("event and finding"),
    )
    assert_true(
      @apptestkit.failure_of(() => {
        record_review_finding_in(ctx, { ..args, decision: "maybe", })
      }).contains("decision must"),
    )
    assert_true(
      @apptestkit.failure_of(() => {
        record_review_finding_in(ctx, {
          ..args,
          event: "event-2",
          head: HEAD_2,
        })
      }).contains("base and head are not"),
    )
    @store.save_json(
      "\{rig.review_dir()}/state.json",
      {
        "reviewer": "r1",
        "candidate": {
          "taskId": "TR1",
          "workerChatId": "w1",
          "base": Json(BASE),
          "head": Json(HEAD_2),
        },
      },
      exclusive=false,
    )
    let resolved = record_review_finding_in(ctx, {
      ..args,
      event: "event-2",
      resolution: "resolved",
    })

    assert_eq(@jsonio.field(resolved, "recorded"), Json::boolean(true))
    @store.save_json(
      "\{rig.review_dir()}/state.json",
      {
        "reviewer": "r1",
        "candidate": {
          "taskId": "TR1",
          "workerChatId": "w1",
          "base": Json(HEAD_2),
          "head": Json(HEAD_1),
        },
      },
      exclusive=false,
    )
    let replay = record_review_finding_in(ctx, args)

    assert_eq(@jsonio.field(replay, "recorded"), Json::boolean(false))
    let newer = record_review_finding_in(ctx, {
      ..args,
      event: "event-3",
      base: HEAD_2,
    })

    assert_eq(@jsonio.field(newer, "recorded"), Json::boolean(true))

    let history = match read_state(path) {
      Array(items) => items
      _ => abort("expected finding events")
    }

    assert_eq(@jsonio.field(history[0], "base"), Json::string(BASE))
    assert_eq(@jsonio.field(history[2], "base"), Json::string(HEAD_2))
    assert_true(
      @apptestkit.failure_of(() => {
        record_review_finding_in(ctx, {
          ..args,
          event: "event-4",
          finding: "B2",
        })
      }).contains("base and head are not"),
    )
  })
}

///|
async test "requires the registered worker and a confirmed review" {
  with_rig("finding-owner", [], rig => {
    let request = rig.write_review_file()
    let args : @workflow.ReviewRecordInput = {
      request,
      event: "e",
      finding: "B1",
      base: BASE,
      head: HEAD_1,
      decision: "unknown",
      resolution: "unresolved",
    }
    let ctx = rig.context([])

    assert_true(
      @apptestkit.failure_of(() => record_review_finding_in(ctx, args)).contains(
        "registered by launch",
      ),
    )
    @store.save_json(
      "\{rig.launch_dir()}/state.json",
      { "threadId": "w1" },
      exclusive=false,
    )

    assert_true(
      @apptestkit.failure_of(() => record_review_finding_in(ctx, args)).contains(
        "no confirmed review",
      ),
    )
  })
}
