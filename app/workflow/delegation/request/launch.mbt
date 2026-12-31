///|
pub struct LaunchRequest {
  task_id : String
  priv display_name : OptionalText
  project_id : String
  starting_branch : OptionalText
  priv document_refs : Array[String]
  priv completion_target : CompletionTarget
  report : Json?
  stack_pull_request : Json?
  draft_candidate : Json?
}

///|
pub async fn LaunchRequest::from_json(
  json : Json,
  probe : FileProbe,
) -> LaunchRequest raise @failure.TaskFailed {
  let members = read_request(
    json,
    ["taskId", "documentRefs", "completionTarget", "projectId"],
    [
      "startingBranch", "displayName", "report", "stackPullRequest", "draftCandidate",
    ],
  )
  let task_id = parse_task_id(members.get("taskId"))
  let display_name = parse_display_name(members.get("displayName"))
  let project_id = parse_project_id(members.get("projectId"))
  let starting_branch = parse_starting_branch(members.get("startingBranch"))
  let document_refs = parse_document_refs(members.get("documentRefs"), probe)
  let completion_target = parse_completion_target(
    members.get("completionTarget"),
  )
  let report = parse_launch_report(
    members.get("report"),
    completion_target.name(),
    document_refs,
  )

  let draft_candidate = match members.get("draftCandidate") {
    None => None
    Some(value) => {
      let fields = read_request(
        value,
        ["repository", "author", "headBranch", "baseBranch"],
        [],
      )
      let repository = parse_single_line(
        fields.get("repository"),
        "draftCandidate.repository",
      )
      let author = parse_single_line(
        fields.get("author"),
        "draftCandidate.author",
      )
      let head = parse_single_line(
        fields.get("headBranch"),
        "draftCandidate.headBranch",
      )
      let base = parse_single_line(
        fields.get("baseBranch"),
        "draftCandidate.baseBranch",
      )
      guard repository.split("/").collect() is [owner, repo] &&
        !owner.is_empty() &&
        !repo.is_empty() &&
        !@text.has_space(repository) &&
        !@text.has_space(author) &&
        is_branch_name(head) &&
        is_branch_name(base) &&
        completion_target is (DraftPr | Merge) &&
        report
        is Some(
          { "expectedPullRequests": [], "target": "draft_pr" | "merge", .. }
        ) else {
        @failure.fail(
          "draftCandidate requires a repository, author, branches, draft permission and an empty expected PR list",
        )
      }
      Some(value)
    }
  }

  let stack_pull_request = match members.get("stackPullRequest") {
    None => None
    Some(Null) => Some(Json::null())
    Some(String(url)) if url.has_prefix("https://github.com/") &&
      is_pull_request_url(url) &&
      !url.has_suffix("/") &&
      document_refs.contains(url) &&
      starting_branch is Text(_) => Some(Json::string(url))
    _ =>
      @failure.fail(
        "stackPullRequest requires a matching PR reference and startingBranch",
      )
  }

  {
    task_id,
    display_name,
    project_id,
    starting_branch,
    document_refs,
    completion_target,
    report,
    stack_pull_request,
    draft_candidate,
  }
}

///|
/// The request as it is saved, with the members it had: a name or branch that was null stays null and one that was absent stays absent.
pub fn LaunchRequest::to_json(self : LaunchRequest) -> Json {
  let members : Map[String, Json] = {
    "taskId": Json::string(self.task_id),
    "documentRefs": Json::array(
      self.document_refs.map(fn(reference) { Json::string(reference) }),
    ),
    "completionTarget": Json::string(self.completion_target.name()),
    "projectId": Json::string(self.project_id),
  }
  add_optional(members, "startingBranch", self.starting_branch)
  add_optional(members, "displayName", self.display_name)

  if self.report is Some(report) {
    members["report"] = report
  }

  if self.stack_pull_request is Some(value) {
    members["stackPullRequest"] = value
  }
  if self.draft_candidate is Some(value) {
    members["draftCandidate"] = value
  }

  Json::object(members)
}

///|
pub fn parse_launch_report(
  value : Json?,
  permission : String,
  refs : Array[String],
) -> Json? raise @failure.TaskFailed {
  guard value is Some(report) else { return None }
  let fields = read_request(
    report,
    ["title", "goal", "target", "expectedPullRequests"],
    [],
  )
  guard fields.get("title") is Some(String(title)) &&
    !title.trim().is_empty() &&
    fields.get("goal") is Some(String(goal)) &&
    !goal.trim().is_empty() else {
    @failure.fail("report title and goal must be nonempty strings")
  }
  let target = parse_single_line(fields.get("target"), "report.target")
  let launch : Json = {
    "completionTarget": Json::string(permission),
    "documentRefs": Json::array(refs.map(Json::string)),
  }
  guard ["research", "implementation", "draft_pr", "merge"].contains(target) &&
    @workflow.report_target_allowed(Json::string(target), launch) &&
    fields.get("expectedPullRequests") is Some(Array(prs)) &&
    prs.all(pr => {
      pr is String(url) &&
      url.has_prefix("https://github.com/") &&
      !url.has_suffix("/") &&
      is_pull_request_url(url)
    }) else {
    @failure.fail("invalid report target or expected PRs")
  }
  let seen : Set[String] = Set([])

  for pr in prs {
    guard pr is String(url) && !seen.contains(url.to_lower()) else {
      @failure.fail("duplicate expected PR")
    }
    seen.add(url.to_lower())
  }

  Some(report)
}

///|
/// What names the saved session of a request, before it is hashed: the same task in the same project is the same session.
pub fn LaunchRequest::session_key(self : LaunchRequest) -> String {
  "\{self.project_id}\n\{self.task_id}"
}

///|
fn parse_completion_target(
  value : Json?,
) -> CompletionTarget raise @failure.TaskFailed {
  match value {
    Some(String("implementation")) => Implementation
    Some(String("draft_pr")) => DraftPr
    Some(String("merge")) => Merge
    _ =>
      @failure.fail(
        "completionTarget must be implementation, draft_pr, or merge",
      )
  }
}
