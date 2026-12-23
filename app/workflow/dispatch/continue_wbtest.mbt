///|
fn reason() -> Json {
  {
    "reason": "resume",
    "ref": "one",
    "turn": "finished",
    "turn_ended_at": "2026-12-18T07:00:00+09:00",
    "max_continues": 2,
  }
}

///|
async test "without a request external workers may continue, but a mismatched request blocks sending" {
  with_ledger(running(), l => {
    let facts : Json = {
      "autonomy_clear": true,
      "eligible": true,
      "reasons": [reason()],
    }
    @store.prepare_directory(@path.dirname(l.request))
    @store.write_atomic(
      l.request,
      "{\"taskId\":\"manual/other\",\"documentRefs\":[\"note\"]}",
    )
    l.reject("prepare_continue", facts)
    @store.remove_file(l.request)

    assert_eq(l.run("prepare_continue", facts), {
      "result": ["send"],
      "last_kind": "implementation",
    })
    assert_eq(l.run("prepare_continue", facts), {
      "result": ["confirm_delivery"],
      "last_kind": "implementation",
    })
    assert_true(
      l.read() is { "attempts": [{ "result": "continue_sent", .. }], .. },
    )
    let later = reason()
    fields(later)["turn_ended_at"] = "2026-12-17T23:01Z"

    assert_eq(l.run("preview_continue", later), {
      "result": "no_progress",
      "last_kind": "implementation",
    })
  })
}

///|
async test "continuation requires a clear autonomy lookup and preserves unresolved delivery history" {
  let item = running()
  fields(item)["kind"] = "research"
  fields(item)["attempts"] = [
    { "result": "launched", "date": "2026-12-17T08:00:00+09:00" },
    {
      "result": "continue_sent",
      "date": "2026-12-17T09:00:00+09:00",
      "note": "resume ref=old 種類=research",
    },
  ]

  with_ledger(item, l => {
    @store.prepare_directory(@path.dirname(l.request))
    @store.write_atomic(
      l.request,
      "{\"taskId\":\"manual/sample\",\"documentRefs\":[\"/example/task.md\"]}",
    )
    let old = reason()
    fields(old)["ref"] = "old"
    fields(old)["turn_ended_at"] = "2026-12-17T08:30:00+09:00"
    let before = @store.read_regular_text(l.path)

    assert_eq(l.run("preview_continue", old), {
      "result": "confirm_delivery",
      "last_kind": "research",
    })
    l.reject("prepare_continue", {
      "autonomy_clear": false,
      "eligible": true,
      "reasons": [old],
    })

    assert_eq(@store.read_regular_text(l.path), before)
  })
}

///|
async test "a failed batch keeps both send records but does not change the delivered kind" {
  let item = running()
  fields(item)["kind"] = "research"

  with_ledger(item, l => {
    let stopped = reason()
    fields(stopped)["reason"] = "stopped"
    fields(stopped)["ref"] = ""
    let facts : Json = {
      "autonomy_clear": true,
      "eligible": true,
      "reasons": [reason(), stopped],
    }
    l.reject("prepare_continue", {
      "autonomy_clear": true,
      "eligible": true,
      "reasons": [reason(), reason()],
    })

    assert_eq(l.run("prepare_continue", facts), {
      "result": ["send", "send"],
      "last_kind": "implementation",
    })
    assert_eq(l.run("prepare_continue", facts), {
      "result": ["confirm_delivery", "confirm_delivery"],
      "last_kind": "research",
    })
    assert_eq(l.run("preview_continue", reason()), {
      "result": "confirm_delivery",
      "last_kind": "research",
    })
    let current = l.read()
    let failure : Json = { "result": "failed", "date": Json(NOW) }
    array(fields(current)["attempts"]).push(failure)
    @store.write_atomic(l.path, current.stringify())

    assert_eq(l.run("preview_continue", reason()), {
      "result": "confirm_delivery",
      "last_kind": "implementation",
    })
    fields(failure)["note"] = "照合：PRを取得できない"
    @store.write_atomic(l.path, current.stringify())
    let another = reason()
    fields(another)["ref"] = "two"

    assert_eq(l.run("preview_continue", another), {
      "result": "send",
      "last_kind": "research",
    })
  })
}

///|
async test "the per-reason limit pauses a finished turn while active turns wait" {
  let item = running()
  fields(item)["attempts"] = [
    { "result": "launched", "date": "2026-12-18T06:00:00+09:00" },
    {
      "result": "continue_sent",
      "date": "2026-12-18T06:30:00+09:00",
      "note": "resume ref=one",
    },
  ]

  with_ledger(item, l => {
    let facts = reason()
    fields(facts)["ref"] = "two"
    fields(facts)["max_continues"] = 1
    fields(facts)["detail"] = "繰り返し停止"

    assert_eq(l.run("continue", facts), {
      "result": "limit",
      "last_kind": "implementation",
    })
    assert_true(
      l.read()
      is { "status": "needs_decision", "next_action": "繰り返し停止", .. },
    )
    fields(facts)["turn"] = "active"

    assert_eq(l.run("continue", facts), { "result": "wait" })
  })
}

///|
async test "handoff includes unresolved blockers once and distinguishes unknown state" {
  with_ledger(running(), l => {
    let before = @store.read_regular_text(l.path)
    let facts : Json = {
      "request": "explicit",
      "current": "blocked",
      "included_today": false,
      "actor": "本人",
      "action": "確認",
    }

    assert_eq(l.run("handoff", facts), {
      "result": {
        "include": true,
        "uncertain": false,
        "actor": "本人",
        "action": "確認",
      },
    })
    let updates : Array[(String, Json)] = [
      ("current", "resolved"),
      ("current", "active"),
      ("request", "cancelled"),
      ("request", "automatic"),
      ("included_today", true),
    ]

    for (key, value) in updates {
      let copy = fields(facts).copy()
      copy[key] = value
      assert_eq(l.run("handoff", Json::object(copy)), {
        "result": { "include": false },
      })
    }

    fields(facts)["current"] = "unknown"

    assert_eq(l.run("handoff", facts), {
      "result": {
        "include": true,
        "uncertain": true,
        "actor": "本人",
        "action": "確認",
      },
    })

    for key in ["action", "included_today"] {
      let copy = fields(facts).copy()
      copy.remove(key)
      l.reject("handoff", Json::object(copy))
    }

    assert_eq(@store.read_regular_text(l.path), before)
  })
}
