///|
priv struct Item {
  data : Map[String, Json]
  rows : Array[Json]
  now : String
}

///|
fn Item::new(value : Json, now : String) -> Item raise @failure.TaskFailed {
  ignore(required(value, "status"))
  guard timestamp(now) is Some(_) else {
    @failure.fail("expected timestamp with offset")
  }
  let data = fields(value)
  { data, rows: array(data.get("attempts").unwrap_or([])), now, }
}

///|
fn Item::get(
  self : Item,
  key : String,
  fallback~ : String = "",
) -> String raise @failure.TaskFailed {
  match self.data.get(key) {
    None => fallback
    Some(Null) if fallback == "" => ""
    Some(value) => string(value)
  }
}

///|
fn Item::attempt(self : Item, result : String, note~ : String = "") -> Unit {
  let row : Map[String, Json] = {
    "date": Json(self.now),
    "result": Json(result),
  }

  if note != "" {
    row["note"] = Json(note)
  }

  self.rows.push(Json::object(row))
  self.data["attempts"] = Json::array(self.rows)
}

///|
fn Item::transition(
  self : Item,
  target : String,
  reason : String,
) -> Unit raise @failure.TaskFailed {
  let current = self.get("status")
  if current != target {
    self.data["status"] = Json(target)
    self.attempt("status", note="\{current}→\{target}: \{reason}")
  }
}

///|
fn note(row : Json) -> String raise @failure.TaskFailed {
  string(fields(row).get("note").unwrap_or(""))
}

///|
fn Item::approval(self : Item) -> Json raise @failure.TaskFailed {
  let mut planned = false
  let mut approved = false

  for row in self.rows {
    match required(row, "result") {
      "planned" => planned = true
      "launch_requested" | "plan_cancelled" | "failed" => planned = false
      "approved" => approved = true
      "approval_revoked" => approved = false
      "status" => {
        let entry = note(row)
        guard entry.split_once("→") is Some((old, rest)) &&
          !old.is_empty() &&
          rest.to_owned().replace(old="：", new=":").split_once(":")
          is Some((target, _)) &&
          !target.is_empty() else {
          @failure.fail("invalid status history")
        }

        if target.trim() != "ready" {
          approved = false
        }
      }
      _ => ()
    }
  }

  { "unused_plan": Json(planned), "approved": Json(approved) }
}

///|
fn Item::last_note(
  self : Item,
  result : String,
) -> String raise @failure.TaskFailed {
  for row in self.rows.rev_iter() {
    if required(row, "result") == result {
      return note(row)
    }
  }

  ""
}

///|
fn Item::launch(self : Item, facts : Json) -> Json raise @failure.TaskFailed {
  guard facts is { "autonomy_clear": true, "checks_passed": true, .. } else {
    @failure.fail("launch checks or autonomy lookup unavailable")
  }
  guard self.approval() is { "unused_plan": true, "approved": true, .. } else {
    @failure.fail("unused plan and valid approval required")
  }

  let expected = if facts is { "handoff": true, .. } {
    "review_ready"
  } else {
    "ready"
  }

  guard self.get("status") == expected && self.get("worker_thread") == "" else {
    @failure.fail("item cannot be launched")
  }
  self.data["status"] = "running"
  self.attempt("launch_requested")
  "prepared"
}

///|
fn Item::denied(self : Item, facts : Json) -> Json raise @failure.TaskFailed {
  guard self.get("status") == "running" &&
    self.get("worker_thread") == "" &&
    self.rows.last()
    is Some({ "result": "launch_requested", "date": String(date), .. }) &&
    date == required(facts, "requested_at") else {
    @failure.fail("no matching launch request")
  }
  self.attempt(
    "failed",
    note="起動：サンドボックス外の実行が未承認",
  )
  self.data["next_action"] = "Appで起動結果と承認状況を確認する"

  if self.last_note("approved") == "返事なし" {
    self.data["question"] = "起動が未承認です。Appで未起動と承認状況を確認後、改めて起動を依頼しますか？ 未確認なら保留を推奨します。"
  }

  self.transition("needs_decision", "起動未承認")
  "needs_decision"
}

///|
fn handoff(facts : Json) -> Json raise @failure.TaskFailed {
  let request = required(facts, "request", allowed=[
    "explicit", "automatic", "cancelled", "unknown",
  ])
  let current = required(facts, "current", allowed=[
    "blocked", "active", "resolved", "unknown",
  ])
  guard @jsonio.field(facts, "included_today") is (True | False) else {
    @failure.fail("today's report membership is unavailable")
  }

  if facts is { "included_today": true, .. } ||
    request == "automatic" ||
    request == "cancelled" ||
    current == "active" ||
    current == "resolved" {
    return { "include": false }
  }

  {
    "include": true,
    "uncertain": Json(request == "unknown" || current == "unknown"),
    "actor": Json(line(facts, "actor")),
    "action": Json(line(facts, "action")),
  }
}

///|
fn Item::apply(
  self : Item,
  op : String,
  facts : Json,
  request_path : String,
  response : Map[String, Json],
) -> Json raise @failure.TaskFailed {
  match op {
    "approval" => self.approval()
    "exclude" => {
      guard facts is { "delegated": true, .. } else {
        @failure.fail("delegation must be confirmed")
      }
      let state = self.approval()
      if state is { "unused_plan": true, .. } {
        self.attempt("plan_cancelled", note="自律委任")
      }

      if state is { "approved": true, .. } {
        self.attempt("approval_revoked", note="自律委任")
      }

      state
    }
    "handoff" => handoff(facts)
    "prepare_launch" => self.launch(facts)
    "launch_denied" => self.denied(facts)
    "reconcile" => self.reconcile(facts)
    "continue" | "preview_continue" | "prepare_continue" =>
      self.continuation(op, facts, request_path, response)
    _ => @failure.fail("unknown operation")
  }
}
