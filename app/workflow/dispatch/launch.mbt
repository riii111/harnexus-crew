///|
fn repository(repo : StringView) -> Bool {
  repo.split("/").collect() is [owner, project] &&
  name_part(owner, extended=true) &&
  name_part(project, extended=true)
}

///|
fn task_id(key : String) -> String raise @failure.TaskFailed {
  if key.strip_prefix("gh:") is Some(task) &&
    task.split_once("#") is Some((repo, n)) &&
    repository(repo) &&
    positive(n) {
    return task.to_owned()
  }

  if key.strip_prefix("manual:") is Some(id) &&
    name_part(id, extended=false) &&
    key == key.to_lower() {
    return "manual/\{id}"
  }

  @failure.fail("invalid item key")
}

///|
fn Item::request(
  self : Item,
  facts : Json,
  memo : String,
  skills : String,
) -> Json raise @failure.TaskFailed {
  let task = task_id(self.get("key"))
  let refs = []

  if task.contains("#") {
    refs.push("https://github.com/" + task.replace(old="#", new="/issues/"))
  }

  let umbrella = required(facts, "umbrella")
  if umbrella != "" && task_id("gh:" + umbrella) != task {
    refs.push("https://github.com/" + umbrella.replace(old="#", new="/issues/"))
  }

  let kind = self.get("kind", fallback="implementation")
  let target = self.get("completion_target", fallback="draft_pr")
  guard (kind == "research" || kind == "implementation") &&
    (target == "draft_pr" || target == "implementation") else {
    @failure.fail("invalid kind or completion target")
  }
  let data : Map[String, Json] = {
    "taskId": Json(task),
    "projectId": Json(line(facts, "project_id")),
    "displayName": Json(line(facts, "display_name")),
    "completionTarget": Json(
      if kind == "research" {
        "implementation"
      } else {
        target
      },
    ),
  }
  let planned = self.last_note("planned")

  let stack = tokens(planned).filter_map(word => {
    word.strip_prefix("積み先=").map(n => n.to_owned())
  })

  let handoff = facts is { "handoff": true, .. }
  if handoff {
    let pr = self.get("pr")
    guard stack.is_empty() &&
      planned.contains("引き継ぎ") &&
      pr.strip_prefix("https://github.com/") is Some(rest) &&
      rest.split_once("/pull/") is Some((repo, n)) &&
      repository(repo) &&
      positive(n) else {
      @failure.fail("invalid handoff")
    }
    refs.push(pr)
  } else if !stack.is_empty() {
    let implementation = self.get("implementation_repo")
    let repo = if implementation != "" {
      implementation
    } else {
      match task.split_once("#") {
        Some((name, _)) => name.to_owned()
        None => ""
      }
    }

    let n = stack[0].strip_prefix("#").unwrap_or(stack[0][:])
    guard stack.length() == 1 && repository(repo[:]) && positive(n) else {
      @failure.fail("ambiguous stacking target")
    }
    let stack_url = "https://github.com/\{repo}/pull/\{n}"
    refs.push(stack_url)
    data["stackPullRequest"] = Json(stack_url)
  }

  if handoff || !stack.is_empty() {
    data["startingBranch"] = Json(line(facts, "starting_branch"))
  } else if fields(facts).contains("starting_branch") {
    @failure.fail("unexpected starting branch")
  }

  if fields(facts).contains("stackPullRequest") {
    guard fields(facts)["stackPullRequest"] is Null &&
      !handoff &&
      stack.is_empty() else {
      @failure.fail(
        "stackPullRequest must be null only when no stack or handoff was specified",
      )
    }
    data["stackPullRequest"] = Json::null()
  }

  guard data
    .values()
    .all(v => v is Null || (v is String(s) && !s.contains("\r"))) else {
    @failure.fail("invalid launch field")
  }

  if memo != "" {
    refs.push(memo)
  }

  guard !refs.is_empty() else { @failure.fail("missing task reference") }

  if kind == "research" {
    refs.push("\{skills}/task-worker/references/research.md")
  }

  if @request.parse_launch_report(
      fields(facts).get("report"),
      @jsonio.as_text(data["completionTarget"]),
      refs,
    )
    is Some(report) {
    data["report"] = report
  }

  data["documentRefs"] = Json(refs)
  Json::object(data)
}

///|
fn tokens(s : String) -> Array[String] {
  let out = []
  let mut start = 0

  for i in 0..<s.length() {
    if @text.is_space(s[i].to_int()) {
      if i > start {
        out.push(s[start:i].to_owned())
      }

      start = i + 1
    }
  }

  if start < s.length() {
    out.push(s[start:].to_owned())
  }

  out
}
