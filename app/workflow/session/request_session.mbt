///|
/// Shows the session a request file belongs to, as flat fields.
pub async fn show_request_state(
  path : String,
  env : @environment.Env,
  which~ : (String) -> String?,
  compact~ : Bool = false,
) -> Json raise @failure.TaskFailed {
  show_request_state_in(Context::of_env(env, which~), path, compact~)
}

///|
/// Settles the send of a request that ended with a result nobody knows, as the user found it in the app.
pub async fn resolve(
  args : @workflow.ResolveInput,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  resolve_in(Context::of_env(env, which~), args)
}

///|
async fn show_request_state_in(
  ctx : Context,
  path : String,
  compact~ : Bool = false,
) -> Json raise @failure.TaskFailed {
  @workflow.refuse_in_cloud(ctx.env, "state --request")

  let session = open_requested_session(ctx, path)
  let shown = session.show(compact~)
  guard shown is Object(fields) &&
    fields.get("kind") == Some(Json::string("review")) else {
    return shown
  }
  fields["returnDelivery"] = @workflow.review_return_delivery(
    ctx.env,
    @path.dirname(session.state_path),
    if session.pending is Some(_) {
      session.pending
    } else {
      session.state
    },
    (pending, state) => if pending is Some(_) { pending } else { state },
    ctx.history,
  )
  Json::object(fields)
}

///|
async fn resolve_in(
  ctx : Context,
  args : @workflow.ResolveInput,
) -> Json raise @failure.TaskFailed {
  @workflow.refuse_in_cloud(ctx.env, "resolve")

  let thread = match @text.nonempty(args.thread_id) {
    Some(id) => Some(@request.check_chat_id(id, "--thread-id"))
    None => None
  }

  let session = open_requested_session(ctx, args.request)
  guard session.pending is Some(pending) else {
    @failure.fail("nothing is pending")
  }

  let directory = @path.dirname(session.pending_path)
  @store.with_lock_status(directory, "autonomy", waited => {
    let locked = open_requested_session(ctx, args.request)
    if locked.pending_path != session.pending_path ||
      state_json(locked.pending) != Json::object(pending) {
      @failure.fail(
        "the pending operation changed; inspect state before resolving",
      )
    }

    // A sender can die without updating the record, so a decision made while it was sending is stale.
    if waited && pending.get("status") == Some(Json::string("sending")) {
      @failure.fail(
        "the session was busy while sending; check the App before resolving again",
      )
    }

    if pending.contains("autonomyGeneration") ||
      pending.contains("autonomyEventId") {
      return resolve_autonomous(ctx, locked, args.sent, thread)
    }

    locked.resolve(args.sent, thread)
  })
}

///|
/// The session of a request file, which is a launch or a review by what the file asks for.
async fn open_requested_session(
  ctx : Context,
  path : String,
) -> Session raise @failure.TaskFailed {
  let raw = @store.read_regular_json(path)
  if raw is Object(members) && members.contains("completionTarget") {
    let request = @request.LaunchRequest::from_json(raw, ctx.probe)
    return open_launch_session(ctx.env, ctx.ports, request)
  }

  let request = @request.ReviewRequest::from_json(
    raw,
    Worktrees(ctx.host.worktrees),
    ctx.probe,
    ctx.git,
  )
  let caller = @request.read_caller_id(ctx.env)

  let worker = match request.worker_chat_id {
    Some(id) if id == caller => caller
    Some(id) if worker_launched_by(ctx, request, caller) == Some(id) => id
    Some(_) =>
      @failure.fail(
        "workerChatId must name the caller or a confirmed worker launched by the caller",
      )
    None =>
      match worker_launched_by(ctx, request, caller) {
        Some(id) => {
          let candidate = open_review_session(ctx.env, ctx.ports, request, id)
          let record = if candidate.pending is Some(pending) {
            pending
          } else {
            match candidate.state {
              Some(fields) => fields
              None => {}
            }
          }

          if record.get("parentThreadId") == Some(Json::string(caller)) {
            let own = open_review_session(ctx.env, ctx.ports, request, caller)
            if own.state is Some(_) || own.pending is Some(_) {
              @failure.fail(
                "both caller and worker have review sessions; set workerChatId to the intended thread",
              )
            }

            id
          } else {
            caller
          }
        }
        None => caller
      }
  }

  open_review_session(
    ctx.env,
    ctx.ports,
    request.with_worker_chat_id(worker),
    worker,
  )
}
