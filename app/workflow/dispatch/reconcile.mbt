///|
fn Item::reconcile(self : Item, facts : Json) -> Json raise @failure.TaskFailed {
  let current = self.get("status")
  if current == "done" {
    return "unchanged"
  }

  let issue = required(facts, "issue", allowed=["open", "closed", "none"])
  let discover = current == "running" || current == "needs_decision"
  if discover && self.get("pr") == "" {
    let found = required(facts, "discovered_pr")
    if found != "" {
      self.data["pr"] = Json(found)
    }
  }

  if issue == "closed" {
    self.transition("done", "Issue close")
    return "changed"
  }

  let pr = required(facts, "pr", allowed=["open", "closed", "merged", "none"])

  if facts is { "scheduled_parent_active": value, .. } &&
    !(value is (True | False)) {
    @failure.fail("invalid scheduled parent observation")
  }

  let url = self.get("pr")
  guard (url == "") == (pr == "none") else {
    @failure.fail("PR observation does not match ledger")
  }

  if pr == "merged" {
    self.transition("done", "PR merge")
  } else if (current == "running" || current == "review_ready") &&
    pr == "closed" {
    self.transition("needs_decision", "PR close")
  } else if discover && pr == "open" {
    self.transition("review_ready", "PR \{url}")
  } else if facts is { "scheduled_parent_active": true, .. } {
    return "changed"
  } else if current == "running" && self.get("worker_thread") == "" {
    match required(facts, "launch_state") {
      "launched" => {
        let thread = required(facts, "worker_thread")
        guard thread != "" else {
          @failure.fail("worker thread is unavailable")
        }
        self.data["worker_thread"] = Json(thread)
        self.attempt("launched", note=thread)
      }
      "pending" => {
        self.data["next_action"] = "Appで起動結果を確認する"
        self.transition("needs_decision", "起動結果不明")
      }
      "absent" => self.transition("ready", "起動記録なし")
      _ => @failure.fail("invalid launch state")
    }
  } else if current == "running" {
    let turn = required(facts, "turn")
    match turn {
      "active" => ()
      "stopped" => return "stopped"
      "research" | "question" | "implementation" | "notification" => {
        if turn == "research" && self.get("kind") != "research" {
          @failure.fail("research result for implementation item")
        }

        if turn == "implementation" &&
          self.get("completion_target") != "implementation" {
          @failure.fail("implementation completion target required")
        }

        let key = if turn == "question" { "question" } else { "next_action" }
        self.data[key] = Json(line(facts, "detail"))
        self.transition("needs_decision", turn)
      }
      _ => @failure.fail("invalid turn")
    }
  } else if current == "needs_decision" &&
    self.get("worker_thread") != "" &&
    required(facts, "resumed", allowed=["yes", "no"]) == "yes" {
    self.transition("running", "本人の回答で再開")
  }

  "changed"
}
