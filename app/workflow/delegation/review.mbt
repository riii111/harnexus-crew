///|
/// Sends a worker's checkout to its reviewer, in a thread of its own the first time and to the same reviewer after.
/// Cloud reviews run in a separate Codex CLI session and return their result to the worker.
pub async fn review(
  args : @workflow.ReviewInput,
  env : @environment.Env,
  which~ : (String) -> String?,
  cloud~ : async (@workflow.ReviewInput) -> Json raise @failure.TaskFailed,
) -> Json raise @failure.TaskFailed {
  review_in(Context::of_env(env, which~), args, cloud)
}

///|
/// A review session keeps the members named, so a request that differs in one of them is refused.
pub fn check_kept(
  previous : Json,
  current : Json,
  keys : Array[String],
) -> Unit raise @failure.TaskFailed {
  for key in keys {
    if resolve_session_value(previous, key) !=
      resolve_session_value(current, key) {
      @failure.fail("review session must keep the original \{key}")
    }
  }
}

///|
/// The members an app review session keeps when a review is asked for again.
let app_session_keys : Array[String] = [
  "taskId", "workerAI", "workerChatId", "projectId", "checkout",
]

///|
async fn review_in(
  ctx : Context,
  args : @workflow.ReviewInput,
  cloud : async (@workflow.ReviewInput) -> Json raise @failure.TaskFailed,
) -> Json raise @failure.TaskFailed {
  if args.replace_return is Some(_) && args.autonomy_generation is None {
    @failure.fail("--replace-return requires --autonomy-generation")
  }

  if args.retry_refused && args.autonomy_generation is None {
    @failure.fail("--retry-refused requires --autonomy-generation")
  }

  check_autonomy_host(ctx.env, args.autonomy_generation)

  if @environment.parse_declared_environment(ctx.env)
    is Some(
      { environment: Cloud, runner: InCloud(Some(ClaudeCloud | CodexCloud)), }
    ) {
    return cloud(args)
  }

  @workflow.refuse_in_cloud(ctx.env, "review")

  if args.ask is Some(_) {
    @failure.fail("--ask applies to review only in a cloud session")
  }

  if args.discard_pending {
    @failure.fail("--recover applies to review only in a cloud session")
  }

  let request = read_review_request(ctx, args.request)
  let caller = @request.read_caller_id(ctx.env)

  if args.autonomy_generation is None {
    open_review_session(ctx.env, ctx.ports, request, caller).check_idle()
  }

  let directory = review_directory(ctx.env, request, caller)

  @store.with_lock(directory, "autonomy", () => {
    review_locked(ctx, args, request, caller)
  })
}

///|
async fn review_locked(
  ctx : Context,
  args : @workflow.ReviewInput,
  request : @request.ReviewRequest,
  caller : String,
) -> Json raise @failure.TaskFailed {
  let autonomy = verify_review_caller(
    ctx,
    request,
    caller,
    args.autonomy_generation,
  )
  let request = request.with_worker_chat_id(caller)
  let session = open_review_session(ctx.env, ctx.ports, request, caller)
  session.check_idle()
  check_review_generation(session, request.task_id, autonomy)
  verify_previous_structured_findings(ctx, session, args.replace_return)

  let offered_protocol = match autonomy {
    Some(_) =>
      match (ctx.review_protocol)("review-capabilities", None) {
        Some({ "reviewProtocol": 0, .. }) => 0
        Some({ "reviewProtocol": 1, .. }) => 1
        _ =>
          @failure.fail(
            "review protocol capability unavailable; do not fall back",
          )
      }
    None => 0
  }

  if args.replace_return is Some(_) && offered_protocol != 1 {
    @failure.fail("structured review capability unavailable; do not fall back")
  }

  let protocol = if args.retry_refused {
    let original = refused_protocol(session, autonomy)
    if original == 1 && offered_protocol != 1 {
      @failure.fail(
        "structured review capability unavailable; do not fall back",
      )
    }

    original
  } else {
    offered_protocol
  }

  let (candidate, data) = resolve_review_candidate(
    ctx, request, session, args, autonomy, protocol,
  )
  let fields = candidate.build_reviewer_fields(
    request.worker_ai.name(),
    ctx.probe,
  )

  let returning = match autonomy {
    Some(launch) => {
      let round = next_return_round(session)
      let event = review_return_event_id(
        parent=launch.parent,
        generation=launch.generation,
        task=request.task_id,
        worker=caller,
        round~,
        base=candidate.base,
        head=candidate.head,
      )
      Some((launch, round, event))
    }
    None => None
  }

  let prompt = match returning {
    Some((launch, _, event)) =>
      reviewer_guidance(caller, launch.parent, launch.generation, event) +
      (if protocol == 1 {
        "返却イベントに review: {base, head, verdict, findingIds, evidence} を含める。verdict は lgtm・changes・pending のいずれか、findingIds は指摘がなければ空配列、evidence は空でない根拠の文字列とする。依頼配送の確定前に not_sent が返った場合は配送の照合後、同じ返却 ID と同じ入力で再試行する。\n"
      } else {
        ""
      }) +
      (ctx.prompt)(AutonomousReviewer, fields)
    None => (ctx.prompt)(Reviewer, fields)
  }

  let (tool, sent) = prepare_review_message(
    ctx, session, args, caller, prompt, data,
  )
  let records = [
    ("candidate", data),
    ("workspace", @jsonio.field(data, "checkout")),
  ]

  let session = match returning {
    Some((launch, round, event)) => {
      let key = request.session_key(caller)
      let initial = "crew-review-\{@store.sha256_hex("\{key}\n\{candidate.base}\n\{candidate.head}")}"

      let id = if protocol == 1 {
        if session.state is None {
          check_structured_refusal(
            session,
            launch.parent,
            launch.generation,
            data,
            args.retry_refused,
          )
        }

        "crew-review-\{@store.sha256_hex("\{event}\nrequest")}"
      } else {
        retry_event_id(
          session,
          initial,
          launch.generation,
          launch.parent,
          data,
          args.retry_refused,
        )
      }

      let protocol_marker = "\{review_directory(ctx.env, request, caller)}/protocol-\{event}.json"
      if protocol == 0 && !(@store.read_json_or_null(protocol_marker) is Null) {
        @failure.fail(
          "this request previously selected the structured review protocol; do not fall back",
        )
      }

      records.append(autonomy_metadata(launch.parent, launch.generation, id))

      records.push(("requestedAt", Json::number(@env.now().to_double())))
      records.push(("autonomyReturnEventId", Json::string(event)))
      records.push(("autonomyReturnRound", Json::number(round.to_double())))

      if protocol == 1 {
        records.push(("reviewProtocol", Json::number(1)))
      }

      let gated = gate_ports(
        ctx.ports,
        launch.generation,
        id,
        parent=launch.parent,
      )

      let registered = if protocol == 1 {
        let registration : Json = {
          "parentThreadId": Json::string(launch.parent),
          "generation": Json::string(launch.generation),
          "eventId": Json::string(event),
          "requestEventId": Json::string(id),
          "workerThreadId": Json::string(caller),
          "taskId": Json::string(request.task_id),
          "base": Json::string(candidate.base),
          "head": Json::string(candidate.head),
        }
        {
          ..gated,
          call: (from, operation, parameters) => {
            let marked = try {
              let prior = @store.read_json_or_null(protocol_marker)
              if prior is Null {
                @store.save_json(protocol_marker, registration, exclusive=true)
              } else if prior != registration {
                @failure.fail("review protocol marker conflicts with request")
              }

              true
            } catch {
              _ => false
            }

            if !marked {
              return @bridge.CallAnswer::failed(
                Unknown,
                error="review protocol state unavailable; inspect the original event",
              )
            }

            match (ctx.review_protocol)("review-register", Some(registration)) {
              Some({ "registered": true, .. }) =>
                (gated.call)(from, operation, parameters)
              _ =>
                @bridge.CallAnswer::failed(
                  Unknown,
                  error="review registration unconfirmed; inspect the original event",
                )
            }
          },
        }
      } else {
        gated
      }

      { ..session, ports: registered, }
    }
    None => session
  }

  session.send(caller, tool, sent, records)
}

///|
async fn verify_review_caller(
  ctx : Context,
  request : @request.ReviewRequest,
  caller : String,
  generation : String?,
) -> AutonomousLaunch? raise @failure.TaskFailed {
  if request.worker_chat_id is Some(id) && id != caller {
    @failure.fail("workerChatId in the request must equal CODEX_THREAD_ID")
  }

  let delegated = (ctx.origin)(caller)
  if delegated && generation is None {
    @failure.fail(
      "an autonomous worker must supply its original autonomy generation",
    )
  }

  if !delegated && generation is Some(_) {
    @failure.fail("autonomous review requires a delegated caller")
  }

  match generation {
    Some(generation) =>
      match autonomous_launch(ctx, request) {
        Some(launch) if launch.worker == caller &&
          launch.generation == generation => Some(launch)
        _ =>
          @failure.fail(
            "autonomous review requires the registered worker of a confirmed launch in the same generation",
          )
      }
    None => None
  }
}

///|
fn check_review_generation(
  session : Session,
  task_id : String,
  autonomy : AutonomousLaunch?,
) -> Unit raise @failure.TaskFailed {
  if autonomy is None {
    refuse_manual_after_autonomous_history(session, task_id~)
  }

  if session.state is Some(kept) {
    let generation = kept.get("autonomyGeneration")

    let valid = match autonomy {
      None => generation is None
      Some(launch) =>
        generation == Some(Json::string(launch.generation)) &&
        kept.get("parentThreadId") == Some(Json::string(launch.parent))
    }

    if !valid {
      @failure.fail(
        "review session belongs to a different caller or autonomy generation",
      )
    }
  }
}

///|
async fn resolve_review_candidate(
  ctx : Context,
  request : @request.ReviewRequest,
  session : Session,
  args : @workflow.ReviewInput,
  autonomy : AutonomousLaunch?,
  protocol : Int32,
) -> (@request.ReviewCandidate, Json) raise @failure.TaskFailed {
  let state = state_json(session.state)
  let recorded = @jsonio.field(state, "candidate")
  if truthy(recorded) && !(recorded is Object(_)) {
    @failure.fail("\{session.state_path} holds an invalid candidate")
  }

  let previous = match recorded {
    Object(members) if !members.is_empty() => Some(members)
    _ => None
  }

  let refused = if args.retry_refused {
    if previous is Some(_) || args.update_base {
      @failure.fail(
        "a refused first review must retain its original base and have no confirmed reviewer",
      )
    }

    Some(refused_review_candidate(session, autonomy))
  } else {
    None
  }

  let candidate = request.resolve_candidate(
    if refused is Some(_) {
      refused
    } else {
      previous
    },
    args.update_base,
    ctx.git,
  )
  let data = candidate.to_json()

  if refused is Some(recorded) && data != Json::object(recorded) {
    @failure.fail(
      "refused review retry must keep the original request and head",
    )
  }

  if previous is Some(previous) {
    check_kept(Json::object(previous), data, app_session_keys)

    if protocol != 1 &&
      value_of(previous, "head") == @jsonio.field(data, "head") {
      @failure.fail(
        "head \{@jsonio.as_text(@jsonio.field(data, "head"))} was already sent to reviewer \{@jsonio.as_text(@jsonio.field(state, "reviewer"))}; wait for its result",
      )
    }
  }

  (candidate, data)
}

///|
async fn prepare_review_message(
  ctx : Context,
  session : Session,
  args : @workflow.ReviewInput,
  caller : String,
  prompt : String,
  data : Json,
) -> (String, Map[String, Json]) raise @failure.TaskFailed {
  let sent : Map[String, Json] = { "prompt": Json::string(prompt) }

  let tool = if session.state is Some(kept) {
    sent["threadId"] = value_of(kept, "reviewer")

    if args.model is Some(model) {
      sent["model"] = Json::string(model)
    }

    if args.thinking is Some(thinking) {
      sent["thinking"] = Json::string(thinking)
    }

    "send_message_to_thread"
  } else {
    let project = (ctx.review_project)(caller)

    sent["target"] = Json::object({
      "type": Json::string("project"),
      "projectId": Json::string(project),
      "environment": Json::object({ "type": Json::string("local") }),
    })
    sent["title"] = Json::string(thread_title("Review", data))
    apply_model_settings(ctx, sent, ReviewerModel, args.model, args.thinking)

    "create_thread"
  }

  (tool, sent)
}

///|
fn refused_review_candidate(
  session : Session,
  autonomy : AutonomousLaunch?,
) -> Map[String, Json] raise @failure.TaskFailed {
  guard autonomy is Some(launch) else {
    @failure.fail(
      "a refused review retry requires its original autonomous launch",
    )
  }
  let history = @store.read_json_or_null(session.history_path)
  guard history is Array(entries) else {
    @failure.fail("no confirmed first-turn refusal to retry")
  }

  for i = entries.length() - 1; i >= 0; i = i - 1 {
    guard entries[i] is Object(record) else {
      @failure.fail("invalid refusal history; inspect it before retrying")
    }

    if value_of(record, "parentThreadId") == Json::string(launch.parent) &&
      value_of(record, "autonomyGeneration") == Json::string(launch.generation) {
      guard value_of(record, "status") == Json::string("refused") &&
        value_of(record, "tool") == Json::string("create_thread") &&
        @jsonio.field(value_of(record, "answer"), "outcome") ==
        Json::string("first_turn_refused") &&
        value_of(record, "candidate") is Object(candidate) else {
        @failure.fail(
          "refusal history does not prove the first review was refused",
        )
      }
      return candidate
    }
  }

  @failure.fail("no confirmed first-turn refusal to retry")
}

///|
async fn read_review_request(
  ctx : Context,
  path : String,
) -> @request.ReviewRequest raise @failure.TaskFailed {
  @request.ReviewRequest::from_json(
    @store.read_regular_json(path),
    Worktrees(ctx.env.worktrees()),
    ctx.probe,
    ctx.git,
  )
}

///|
fn review_directory(
  env : @environment.Env,
  request : @request.ReviewRequest,
  worker : String,
) -> String {
  @store.state_directory(
    env.state_root(),
    "review",
    request.session_key(worker),
  )
}

///|
fn open_review_session(
  env : @environment.Env,
  ports : Ports,
  request : @request.ReviewRequest,
  worker : String,
) -> Session raise @failure.TaskFailed {
  let directory = review_directory(env, request, worker)
  Session::open(
    directory,
    ports,
    confirmed=(thread, pending, sent, state) => {
      if state is Some(kept) &&
        !(value_of(kept, "reviewer") is String(reviewer) && reviewer == thread) {
        @failure.fail("review session must keep the same reviewer")
      }

      let candidate = value_of(pending, "candidate")
      if @jsonio.field(candidate, "workerChatId") is String(id) && id == thread {
        @failure.fail("a worker cannot review itself")
      }

      let previous = state_json(state)
      let settings = [
        sent_settings(sent),
        @jsonio.field(previous, "settings"),
        sent_settings(@jsonio.field(previous, "sent")),
      ]

      let confirmed = {
        "reviewer": Json::string(thread),
        "candidate": candidate,
        "sent": sent,
        "settings": first_set(settings),
      }

      keep_autonomy(pending, confirmed)

      if pending.get("autonomyGeneration") is Some(String(_)) {
        confirmed["autonomyBound"] = binding_value(
          first_set([
            value_of(pending, "autonomyBound"),
            if @jsonio.field(sent, "tool") == Json::string("create_thread") {
              @jsonio.field(@jsonio.field(sent, "answer"), "bound")
            } else {
              Json::null()
            },
            recorded_creation_binding(previous),
          ]),
        )
      }

      confirmed
    },
    summarize=(state, pending) => {
      let candidate = @jsonio.field(state_json(state), "candidate")

      {
        "kind": Json::string("review"),
        "reviewerThreadId": @jsonio.field(state_json(state), "reviewer"),
        "workerThreadId": first_set([
          @jsonio.field(candidate, "workerChatId"),
          Json::string(worker),
        ]),
        "base": @jsonio.field(candidate, "base"),
        "head": @jsonio.field(candidate, "head"),
        "baseBranch": @jsonio.field(candidate, "baseBranch"),
        "prUrl": @jsonio.field(candidate, "prUrl"),
        "pendingHead": @jsonio.field(
          @jsonio.field(state_json(pending), "candidate"),
          "head",
        ),
      }
    },
  )
}

///|
/// A member of a request as the session compares it: the checkout by its real path.
fn resolve_session_value(request : Json, key : String) -> Json {
  let value = @jsonio.field(request, key)
  if key == "checkout" && truthy(value) {
    Json::string(@store.resolve_real_path_or_self(@jsonio.as_text(value)))
  } else {
    value
  }
}

///|
fn first_set(values : Array[Json]) -> Json {
  for value in values {
    if !(value is Null) {
      return value
    }
  }

  Json::null()
}

///|
async fn verify_previous_structured_findings(
  ctx : Context,
  session : Session,
  replace_return : String?,
) -> Unit raise @failure.TaskFailed {
  let state = state_json(session.state)
  if @jsonio.field(state, "reviewProtocol") is Null {
    if replace_return is Some(_) {
      @failure.fail("--replace-return requires a previous structured review")
    }

    return
  }

  guard state
    is {
      "reviewProtocol": 1,
      "parentThreadId": String(parent),
      "autonomyGeneration": String(generation),
      "autonomyReturnEventId": String(event),
      "autonomyEventId": String(request_event),
      "reviewer": String(reviewer),
      "candidate": {
        "workerChatId": String(worker),
        "taskId": String(task),
        "base": String(base),
        "head": String(head),
        ..
      },
      ..
    } else {
    @failure.fail("previous structured review is invalid")
  }
  let result = (ctx.review_protocol)(
    "review-status",
    Some({
      "parentThreadId": Json::string(parent),
      "generation": Json::string(generation),
      "eventId": Json::string(event),
    }),
  )

  if replace_return is Some(other) {
    if !valid_host_id(other) {
      @failure.fail("replacement return event ID is invalid")
    }

    guard other != event &&
      result is Some(returned) &&
      @jsonio.field(returned, "parentThreadId") == Json::string(parent) &&
      @jsonio.field(returned, "generation") == Json::string(generation) &&
      @jsonio.field(returned, "eventId") == Json::string(event) &&
      @jsonio.field(returned, "verdict") == Json::string("not_recorded") &&
      @jsonio.field(returned, "deliveryOutcome") is Null else {
      @failure.fail("original structured return is not confirmed missing")
    }
    guard (ctx.history)(parent) is Some(Array(history)) &&
      recoverable_return(
        history, generation, request_event, event, other, worker, reviewer,
      ) else {
      @failure.fail("return mismatch or delivery is unconfirmed; do not retry")
    }
    return
  }

  guard result is Some(returned) &&
    @jsonio.field(returned, "parentThreadId") == Json::string(parent) &&
    @jsonio.field(returned, "generation") == Json::string(generation) &&
    @jsonio.field(returned, "eventId") == Json::string(event) &&
    @jsonio.field(returned, "requestEventId") == Json::string(request_event) &&
    @jsonio.field(returned, "workerThreadId") == Json::string(worker) &&
    @jsonio.field(returned, "reviewerThreadId") == Json::string(reviewer) &&
    @jsonio.field(returned, "taskId") == Json::string(task) &&
    @jsonio.field(returned, "base") == Json::string(base) &&
    @jsonio.field(returned, "head") == Json::string(head) &&
    @jsonio.field(returned, "deliveryOutcome") == Json::string("done") &&
    @jsonio.field(returned, "verdict") is String("lgtm" | "changes" | "pending") &&
    @jsonio.field(returned, "evidence") is String(evidence) &&
    !evidence.trim().is_empty() &&
    @jsonio.field(returned, "findingIds") is Array(ids) else {
    @failure.fail("previous structured review return is unconfirmed")
  }
  let path = session.state_path[:session.state_path.rev_find("/").unwrap()].to_owned() +
    "/findings.json"

  let findings = match @store.read_json_or_null(path) {
    Null => []
    Array(items) => items
    _ => @failure.fail("previous review findings are invalid")
  }

  let seen : Set[String] = Set([])

  for id in ids {
    guard id is String(id) && !id.trim().is_empty() && !seen.contains(id) else {
      @failure.fail("previous review finding IDs are invalid")
    }
    seen.add(id)

    if !findings.any(item => {
        @jsonio.field(item, "reviewEventId") == Json::string(event) &&
        @jsonio.field(item, "finding") == Json::string(id) &&
        @jsonio.field(item, "taskId") == Json::string(task) &&
        @jsonio.field(item, "worker") == Json::string(worker) &&
        @jsonio.field(item, "reviewer") == Json::string(reviewer) &&
        @jsonio.field(item, "base") == Json::string(base) &&
        @jsonio.field(item, "head") == Json::string(head)
      }) {
      @failure.fail(
        "record each previous finding before requesting another review",
      )
    }
  }
}

///|
fn check_structured_refusal(
  session : Session,
  parent : String,
  generation : String,
  candidate : Json,
  retry : Bool,
) -> Unit raise @failure.TaskFailed {
  let history = match @store.read_json_or_null(session.history_path) {
    Null => []
    Array(entries) => entries
    _ => @failure.fail("invalid refusal history; inspect it before retrying")
  }

  let mut refused = false

  for item in history {
    guard item is Object(record) else {
      @failure.fail("invalid refusal history; inspect it before retrying")
    }

    if value_of(record, "candidate") != candidate {
      continue
    }

    guard value_of(record, "parentThreadId") == Json::string(parent) &&
      value_of(record, "autonomyGeneration") == Json::string(generation) &&
      value_of(record, "status") == Json::string("refused") &&
      value_of(record, "tool") == Json::string("create_thread") &&
      @jsonio.field(value_of(record, "answer"), "outcome") ==
      Json::string("first_turn_refused") &&
      value_of(record, "autonomyReturnEventId") is String(event) &&
      value_of(record, "autonomyEventId") ==
      Json::string("crew-review-\{@store.sha256_hex("\{event}\nrequest")}") else {
      @failure.fail("refusal history does not prove the first turn was refused")
    }
    refused = true
  }

  if refused && !retry {
    @failure.fail(
      "refusal archived; verify the first turn did not run and use --retry-refused",
    )
  }

  if !refused && retry {
    @failure.fail("no confirmed first-turn refusal to retry")
  }
}

///|
fn recoverable_return(
  history : Array[Json],
  generation : String,
  request : String,
  expected : String,
  other : String,
  worker : String,
  reviewer : String,
) -> Bool {
  let mut request_done = false
  let mut other_done = false

  for entry in history {
    guard entry
      is {
        "generation": String(recorded_generation),
        "eventId": String(id),
        "caller": String(caller),
        "kind": String(kind),
        "outcome": String(outcome),
        ..
      } else {
      return false
    }

    if recorded_generation != generation {
      continue
    }

    if id == expected {
      return false
    }

    if id == request {
      if request_done ||
        !other_done ||
        caller != worker ||
        !(kind == "delegate" || kind == "continue") ||
        !(outcome == "done" || outcome == "recovered") {
        return false
      }

      request_done = true
    }

    if id == other {
      if other_done ||
        caller != reviewer ||
        kind != "event" ||
        outcome != "done" {
        return false
      }

      other_done = true
    }
  }

  request_done && other_done
}

///|
fn refused_protocol(
  session : Session,
  autonomy : AutonomousLaunch?,
) -> Int32 raise @failure.TaskFailed {
  guard autonomy is Some(launch) &&
    @store.read_json_or_null(session.history_path) is Array(entries) else {
    @failure.fail("no confirmed first-turn refusal to retry")
  }

  for i = entries.length() - 1; i >= 0; i = i - 1 {
    let record = entries[i]
    if @jsonio.field(record, "parentThreadId") != Json::string(launch.parent) ||
      @jsonio.field(record, "autonomyGeneration") !=
      Json::string(launch.generation) {
      continue
    }

    return match @jsonio.field(record, "reviewProtocol") {
      Null => 0
      Number(1, ..) => 1
      _ => @failure.fail("invalid refusal protocol")
    }
  }

  @failure.fail("no confirmed first-turn refusal to retry")
}
