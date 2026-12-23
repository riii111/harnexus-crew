///|
priv enum FindingDecision {
  Accepted
  Rejected
  Deferred
  DecisionUnknown
}

///|
priv enum FindingResolution {
  Resolved
  Unresolved
  ResolutionUnknown
}

///|
fn decision_of(value : String) -> FindingDecision raise @failure.TaskFailed {
  match value {
    "accepted" => Accepted
    "rejected" => Rejected
    "deferred" => Deferred
    "unknown" => DecisionUnknown
    _ =>
      @failure.fail("decision must be accepted, rejected, deferred or unknown")
  }
}

///|
fn resolution_of(value : String) -> FindingResolution raise @failure.TaskFailed {
  match value {
    "resolved" => Resolved
    "unresolved" => Unresolved
    "unknown" => ResolutionUnknown
    _ => @failure.fail("resolution must be resolved, unresolved or unknown")
  }
}

///|
fn FindingDecision::name(self : FindingDecision) -> String {
  match self {
    Accepted => "accepted"
    Rejected => "rejected"
    Deferred => "deferred"
    DecisionUnknown => "unknown"
  }
}

///|
fn FindingResolution::name(self : FindingResolution) -> String {
  match self {
    Resolved => "resolved"
    Unresolved => "unresolved"
    ResolutionUnknown => "unknown"
  }
}

///|
fn valid_record_id(value : String) -> Bool {
  let units = value.code_units()
  units.length() > 0 &&
  units.length() <= 128 &&
  units
  .iter()
  .all(c => {
    (c >= 'a' && c <= 'z') ||
    (c >= 'A' && c <= 'Z') ||
    (c >= '0' && c <= '9') ||
    c == '-' ||
    c == '_' ||
    c == '.'
  })
}

///|
fn valid_host_id(value : String) -> Bool {
  !value.trim().is_empty() &&
  value.trim() == value &&
  value.code_units().length() <= 256
}

///|
fn valid_review_head(value : String) -> Bool {
  let units = value.code_units()
  units.length() == 40 &&
  units.iter().all(c => (c >= 'a' && c <= 'f') || (c >= '0' && c <= '9'))
}

///|
pub async fn record_review_finding(
  args : @workflow.ReviewRecordInput,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  record_review_finding_in(Context::of_env(env, which~), args)
}

///|
async fn record_review_finding_in(
  ctx : Context,
  args : @workflow.ReviewRecordInput,
) -> Json raise @failure.TaskFailed {
  let env = ctx.env
  @workflow.refuse_in_cloud(env, "review-record")
  let decision = decision_of(args.decision)
  let resolution = resolution_of(args.resolution)

  if !valid_record_id(args.event) ||
    (args.review_event is Some(event) && !valid_record_id(event)) {
    @failure.fail(
      "event and finding must be 1 to 128 ASCII letters, digits, '.', '_' or '-'",
    )
  }

  if args.review_event is Some(_) {
    if !valid_host_id(args.finding) {
      @failure.fail(
        "finding must match a nonempty host finding ID of at most 256 characters",
      )
    }
  } else if !valid_record_id(args.finding) {
    @failure.fail(
      "event and finding must be 1 to 128 ASCII letters, digits, '.', '_' or '-'",
    )
  }

  if !valid_review_head(args.base) || !valid_review_head(args.head) {
    @failure.fail("base and head must be full lowercase 40-digit SHAs")
  }

  let request = read_review_request(ctx, args.request)
  let caller = @request.read_caller_id(env)
  let project = request.project_id.unwrap_or("")
  let launch = @store.read_records(
    @store.state_directory(
      env.state_root(),
      "launch",
      "\{project}\n\{request.task_id}",
    ),
  )

  if @jsonio.field(launch.state.unwrap_or(Json::null()), "threadId") !=
    Json::string(caller) {
    @failure.fail("review-record requires the worker registered by launch")
  }

  let directory = review_directory(env, request, caller)

  @store.with_lock(directory, "autonomy", () => {
    let records = @store.read_records(directory)
    if records.pending is Some(_) {
      @failure.fail(
        "review request is pending; resolve it before recording a finding",
      )
    }

    let state = records.state.unwrap_or(Json::null())
    let candidate = @jsonio.field(state, "candidate")
    guard @jsonio.field(state, "reviewer") is String(reviewer) &&
      @jsonio.field(candidate, "taskId") == Json::string(request.task_id) &&
      @jsonio.field(candidate, "workerChatId") == Json::string(caller) &&
      @jsonio.field(candidate, "base") is String(current_base) &&
      @jsonio.field(candidate, "head") is String(current_head) else {
      @failure.fail("no confirmed review for this worker and task")
    }
    let path = "\{directory}/findings.json"

    if args.review_event is Some(event) {
      let registered = @store.read_json_or_null(
        "\{directory}/protocol-\{event}.json",
      )

      if @jsonio.field(registered, "eventId") != Json::string(event) ||
        @jsonio.field(registered, "workerThreadId") != Json::string(caller) ||
        @jsonio.field(registered, "taskId") != Json::string(request.task_id) ||
        @jsonio.field(registered, "base") != Json::string(args.base) ||
        @jsonio.field(registered, "head") != Json::string(args.head) {
        @failure.fail(
          "review-event does not identify this worker and review version",
        )
      }

      guard registered
        is {
          "parentThreadId": String(parent),
          "generation": String(generation),
          "requestEventId": String(request_event),
          ..
        } else {
        @failure.fail("review-event registration is incomplete")
      }
      let result = (ctx.review_protocol)(
        "review-status",
        Some({
          "parentThreadId": Json::string(parent),
          "generation": Json::string(generation),
          "eventId": Json::string(event),
        }),
      )
      guard result is Some(returned) &&
        @jsonio.field(returned, "parentThreadId") == Json::string(parent) &&
        @jsonio.field(returned, "generation") == Json::string(generation) &&
        @jsonio.field(returned, "eventId") == Json::string(event) &&
        @jsonio.field(returned, "requestEventId") == Json::string(request_event) &&
        @jsonio.field(returned, "workerThreadId") == Json::string(caller) &&
        @jsonio.field(returned, "reviewerThreadId") == Json::string(reviewer) &&
        @jsonio.field(returned, "taskId") == Json::string(request.task_id) &&
        @jsonio.field(returned, "base") == Json::string(args.base) &&
        @jsonio.field(returned, "head") == Json::string(args.head) &&
        @jsonio.field(returned, "deliveryOutcome") == Json::string("done") &&
        @jsonio.field(returned, "verdict")
        is String("lgtm" | "changes" | "pending") &&
        @jsonio.field(returned, "evidence") is String(evidence) &&
        !evidence.trim().is_empty() &&
        @jsonio.field(returned, "findingIds") is Array(ids) &&
        ids.contains(Json::string(args.finding)) else {
        @failure.fail("review-event return or finding is unconfirmed")
      }
    }

    let expected : Map[String, Json] = {
      "event": Json::string(args.event),
      "finding": Json::string(args.finding),
      "base": Json::string(args.base),
      "head": Json::string(args.head),
      "decision": Json::string(decision.name()),
      "resolution": Json::string(resolution.name()),
      "taskId": Json::string(request.task_id),
      "worker": Json::string(caller),
      "reviewer": Json::string(reviewer),
    }

    if args.review_event is Some(event) {
      expected["reviewEventId"] = Json::string(event)
    }

    let events = match @store.read_json_or_null(path) {
      Null => []
      Array(items) => items.copy()
      _ => @failure.fail("findings record is not an array")
    }

    let mut prior = false

    for item in events {
      guard item is Object(old) &&
        old.get("event") is Some(String(event)) &&
        old.get("finding") is Some(String(finding)) &&
        old.get("head") is Some(String(head)) &&
        old.get("base") is Some(String(base)) &&
        old.get("at") is Some(String(_)) &&
        old.get("decision") is Some(String(_)) &&
        old.get("resolution") is Some(String(_)) &&
        old.get("taskId") is Some(String(_)) &&
        old.get("worker") is Some(String(_)) &&
        old.get("reviewer") is Some(String(named_reviewer)) else {
        @failure.fail("findings record contains an invalid event")
      }

      if event == args.event {
        if old.contains("reviewEventId") != expected.contains("reviewEventId") {
          @failure.fail("event already exists with different fields")
        }

        for key, value in expected {
          if old.get(key) != Some(value) {
            @failure.fail("event already exists with different fields")
          }
        }

        // A previous write may have reached the file but failed its directory sync, so a retry must make the retained list durable too.
        @store.save_json(path, Json::array(events), exclusive=false)
        return Json::object({
          "recorded": Json::boolean(false),
          "path": Json::string(path),
        })
      }

      if finding == args.finding &&
        head == args.head &&
        base == args.base &&
        named_reviewer == reviewer &&
        value_of(old, "reviewEventId") == value_of(expected, "reviewEventId") {
        prior = true
      }
    }

    if !prior &&
      args.review_event is None &&
      @jsonio.field(state, "reviewProtocol") == Json::number(1) {
      @failure.fail("--review-event is required for a structured review")
    }

    if !prior &&
      args.review_event is Some(event) &&
      @jsonio.field(state, "autonomyReturnEventId") != Json::string(event) {
      @failure.fail("an earlier review requires an existing finding record")
    }

    if !prior && !(args.head == current_head && args.base == current_base) {
      @failure.fail(
        "base and head are not the current review or a recorded finding",
      )
    }

    expected["at"] = Json::string(@store.now_iso())
    events.push(Json::object(expected))
    @store.save_json(path, Json::array(events), exclusive=false)
    Json::object({ "recorded": Json::boolean(true), "path": Json::string(path) })
  })
}
