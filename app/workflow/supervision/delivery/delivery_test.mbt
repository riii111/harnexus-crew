///|
fn plan(
  state : Json,
  findings : Array[(String, String)],
  uncertain~ : Array[(String, String)] = [],
) -> (Json, Json?) raise {
  @delivery.prepare(
    state,
    parent="p",
    generation="g",
    findings~,
    uncertain_findings=uncertain,
    tasks=["team", "team:42"],
  )
}

///|
let first = "crew-wake-dd318660a1caf7e47e88ca971111be86c1e5d7254e4a3ce7d49fd497078f2a0f"

///|
let stall = ("launch:team:42:w:1", "stalled")

///|
test "Python event identity and sorted unique notification lines preserve task and subject" {
  let url = "https://github.com/a/b/pull/1"
  let pr = "pr:team:42:" + url
  let (_, event) = plan(Json::null(), [
    ("review:team:r", "failed"),
    (pr, "review_unresolved:" + url + ":t:1"),
    stall,
    (pr, "ci_failed:" + url + ":abc"),
    stall,
    (pr, "pr_closed:" + url),
  ])
  let prompt =
    #|- 進捗が60分以上確認できません: team:42（ワーカー: w:1）
    #|- 必須CIが失敗しました（対象版: abc）: team:42（PR: https://github.com/a/b/pull/1）
    #|- PRがクローズされました: team:42（PR: https://github.com/a/b/pull/1）
    #|- 未解決のレビュー指摘があります（指摘: t:1）: team:42（PR: https://github.com/a/b/pull/1）
    #|- turnが失敗しました: team（レビュアー: r）
    #|
    #|元の世代と対象を再確認してください。

  assert_eq(
    event,
    Some({
      "threadId": "p",
      "generation": "g",
      "eventId": first,
      "prompt": prompt,
    }),
  )
  let (_, escaped) = @delivery.prepare(
    Json::null(),
    parent="親🙂\"\n\u007f",
    generation="g",
    findings=[stall],
    uncertain_findings=[],
    tasks=[],
  )

  assert_true(
    escaped
    is Some(
      {
        "eventId": String(
          "crew-wake-a5ddfee8118ee0e9c584f7d4c365f5e0beae634b8e5fc58b129f0433af9966cd"
        ),
        ..
      }
    ),
  )
}

///|
test "reported findings survive missing observations and recur only after clearing" {
  let (state, _) = plan(Json::null(), [stall])
  let done = @delivery.settle(state, first, "done")
  let (waiting, event) = plan(done, [], uncertain=[stall])

  assert_eq(event, None)
  assert_eq(plan(waiting, [stall]).1, None)
  let (cleared, quiet) = plan(waiting, [])

  assert_eq(quiet, None)
  let (_, again) = plan(cleared, [stall])
  guard again is Some({ "eventId": String(id), .. }) else {
    fail("missing recurrence")
  }

  assert_not_eq(id, first)
}

///|
test "an unread batch retains its original ID and payload until it can retry" {
  let event : Json = {
    "threadId": "p",
    "generation": "g",
    "eventId": "legacy",
    "prompt": "original",
  }
  let old : Json = {
    "parent": "p",
    "generation": "g",
    "sequence": 7,
    "reported": [],
    "pending": [
      {
        "event": event,
        "outcome": "not_sent",
        "findings": [["launch:team:42:w:1", "stalled"], ["b", "failed"]],
      },
    ],
  }
  let b = ("b", "failed")
  let (held, none) = plan(old, [], uncertain=[stall, b])

  assert_eq(none, None)
  assert_eq(held, old)
  let (retry, same) = plan(held, [stall, b])

  assert_eq(same, Some(event))
  assert_eq(plan(retry, [stall, b]).1, None)
  let (replaced, new_event) = plan(held, [b])

  assert_true(replaced is { "sequence": Number(8, ..), "pending": [_], .. })
  guard new_event is Some({ "prompt": String(prompt), .. }) else {
    fail("missing replacement")
  }

  assert_eq(
    prompt, "- turnが失敗しました: b\n\n元の世代と対象を再確認してください。",
  )
}

///|
test "an unread task cannot block a confirmed failure in the same unsent batch" {
  let url = "https://github.com/a/b/pull/1"
  let ci = ("pr:team:" + url, "ci_failed:" + url + ":abc")
  let scope = ("scope:team:42", "unregistered")
  let (state, _) = plan(Json::null(), [ci, stall])
  let unsent = @delivery.settle(state, first, "not_sent")
  let (split, next) = plan(unsent, [ci, scope], uncertain=[stall])
  guard next is Some({ "eventId": String(id), "prompt": String(prompt), .. }) else {
    fail("missing CI failure")
  }

  assert_not_eq(id, first)
  assert_true(
    prompt.contains(
      "必須CIが失敗しました（対象版: abc）: team（PR: " +
      url +
      "）",
    ),
  )
  assert_true(
    prompt.contains(
      "監視対象を取得できません（unregistered）: team:42",
    ),
  )
  assert_false(prompt.contains("60分"))
  let done = @delivery.settle(split, id, "done")
  guard done
    is {
      "sequence": Number(3, ..),
      "pending": [{ "event": saved, "outcome": "not_sent", .. }],
      ..
    } else {
    fail("missing held event")
  }

  assert_eq(plan(done, [ci, scope], uncertain=[stall]).1, None)
  let (_, retry) = plan(done, [ci, stall])

  assert_eq(retry, Some(saved))
  assert_true(
    saved is { "prompt": String(line), .. } &&
    line.contains("team:42（ワーカー: w:1）"),
  )
}

///|
fn receipt(
  id : String,
  outcome : String,
  generation~ : String = "g",
  caller~ : String = "observer:o",
) -> Json {
  {
    "caller": caller,
    "generation": generation,
    "eventId": id,
    "kind": "event",
    "outcome": outcome,
  }
}

///|
test "only matching receipts or explicit resolutions settle unknown deliveries" {
  let (sending, event) = plan(Json::null(), [stall])

  assert_eq(plan(sending, [stall]).1, None)
  let unknown = @delivery.settle(sending, first, "pending")
  let wrong : Json = [
    receipt(first, "done", generation="other"),
    receipt(first, "not_sent", caller="other"),
  ]

  assert_eq(@delivery.reconcile(unknown, wrong, "o", []), unknown)
  assert_eq(plan(unknown, [stall]).1, None)
  let retryable = @delivery.reconcile(
    unknown,
    [receipt(first, "not_sent")],
    "o",
    [],
  )

  assert_eq(plan(retryable, [stall]).1, event)
  let (both, second) = plan(unknown, [stall, ("worker", "ci_failed")])
  guard second is Some({ "prompt": String(prompt), .. }) else {
    fail("missing independent event")
  }

  assert_eq(
    prompt, "- 必須CIが失敗しました: worker\n\n元の世代と対象を再確認してください。",
  )
  let done = @delivery.reconcile(
    both,
    [receipt(first, "not_sent"), receipt(first, "done")],
    "o",
    [],
  )

  assert_true(
    done
    is {
      "pending": [{ "event": _, .. }],
      "reported": [[String("launch:team:42:w:1"), String("stalled")]],
      ..
    },
  )
  assert_eq(
    done,
    @delivery.reconcile(both, [], "o", [["observer:o", "event", first]]),
  )
}

///|
test "different parent or generation cannot inherit delivery" {
  let (state, _) = plan(Json::null(), [stall])

  for pair in [("other", "g"), ("p", "new")] {
    let result = Some(
      @delivery.prepare(
        state,
        parent=pair.0,
        generation=pair.1,
        findings=[],
        uncertain_findings=[],
        tasks=[],
      ),
    ) catch {
      _ => None
    }
    assert_true(result is None)
  }
}

///|
fn observe(
  state : Json,
  items : Array[Json],
  reconciled~ : String = "checked",
  resolved~ : Json = [],
) -> (Json, Array[(String, String)]) raise {
  @delivery.observe(
    state,
    Json::array(items),
    generation="g",
    reconciled~,
    resolved~,
  )
}

///|
test "the bounded receipt window retains unknowns and a gap until separately resolved" {
  let (state, _) = observe(Json::null(), [
    receipt("z", "pending"),
    receipt("aa", "unknown"),
  ])
  let items = Array::makei(199, fn(i) { receipt(i.to_string(), "done") })
  let expected = [
    ("receipt:observer:o:event:aa", "delivery_unknown"),
    ("receipt:observer:o:event:z", "delivery_unknown"),
  ]

  assert_eq(observe(state, items).1, expected)
  assert_eq(observe(state, items + [receipt("z", "done")]).1, [expected[0]])
  let (gap, findings) = observe(
    state,
    items + [receipt("z", "done", generation="old")],
  )

  assert_eq(findings, expected + [("history", "coverage_unknown")])
  let (cleared, remaining) = observe(gap, [receipt("aa", "not_sent")], resolved=[
    ["observer:o", "event", "z"],
  ])

  assert_eq(remaining, [("history", "coverage_unknown")])
  assert_eq(observe(cleared, [], reconciled="again").1, [])
}

///|
test "invalid active receipts cannot silently clear observations" {
  let result = Some(
    observe(Json::null(), [{ "generation": "g", "kind": "event" }]),
  ) catch {
    _ => None
  }

  assert_true(result is None)
}

///|
test "an unconfirmed not_sent reservation waits without losing the original id" {
  let (state, event) = plan(Json::null(), [stall])
  let retryable = @delivery.settle(state, first, "not_sent")
  let (held, none) = plan(retryable, [], uncertain=[stall])

  assert_eq(none, None)
  assert_eq(plan(held, [stall]).1, event)
  guard held is Object(fields) else { fail("missing state") }
  fields["parent"] = "other"
  let result = Some(
    @delivery.prepare(
      held,
      parent="other",
      generation="g",
      findings=[stall],
      uncertain_findings=[],
      tasks=[],
    ),
  ) catch {
    _ => None
  }

  assert_eq(result, None)
}
