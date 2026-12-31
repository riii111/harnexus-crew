///|
type Query = async (Array[String], Json?) -> Json raise @failure.TaskFailed

///|
type Finding = (String, String)

///|
priv struct Monitor {
  parent : String
  generation : String
  observer : String
  tasks : Json
  run : Query
  clock : () -> Double
}

///|
fn identity(manifest : Json) -> (String, String) raise @failure.TaskFailed {
  guard manifest
    is { "parent": String(parent), "generation": String(generation), .. } else {
    @failure.fail("invalid monitor manifest")
  }
  (parent, generation)
}

///|
fn Monitor::new(
  manifest : Json,
  state : Json,
  run : Query,
  clock : () -> Double,
) -> Monitor raise @failure.TaskFailed {
  let (parent, generation) = identity(manifest)
  guard @jsonio.field(state, "parent") == Json::string(parent) &&
    @jsonio.field(state, "generation") == Json::string(generation) else {
    @failure.fail("state belongs to another parent or generation")
  }
  guard manifest is { "tasks": Object(_) as tasks, .. } else {
    @failure.fail("invalid tasks")
  }
  guard manifest is { "historyReconciled": _, "resolvedEvents": _, .. } else {
    @failure.fail("missing history settings")
  }

  let observer = match @jsonio.field(manifest, "observer") {
    String(name) => name
    _ => ""
  }

  { parent, generation, observer, tasks, run, clock, }
}

///|
async fn Monitor::repositories(
  self : Monitor,
) -> Json raise @failure.TaskFailed {
  guard self.observer != "" else { @failure.fail("observer is not configured") }
  let registration = @observation.require_parent(
    self.run,
    self.observer,
    self.parent,
    self.generation,
  )
  @jsonio.field(registration, "repositories")
}

///|
priv struct Report {
  survey : @decision.Survey
  collection_error : String?
  history : Json
  delivery : Json
  uncertain : Array[Finding]
  board : Json
  rows : Array[Json]
}

///|
fn array_field(value : Json, name : String) -> Array[Json] {
  match @jsonio.field(value, name) {
    Array(items) => items
    _ => []
  }
}

///|
fn known_findings(delivery : Json) -> Array[Finding] raise @failure.TaskFailed {
  let items = array_field(delivery, "reported").copy()

  for pending in array_field(delivery, "pending") {
    items.append(array_field(pending, "findings"))
  }

  @json.from_json(Json::array(items)) catch {
    _ => @failure.fail("invalid delivery findings")
  }
}

///|
async fn Monitor::sample(
  self : Monitor,
  manifest : Json,
  state : Json,
  listing : Bool,
) -> Result[Json, String] raise @failure.TaskFailed {
  if listing {
    ignore(self.repositories())
  }

  let automatic = match manifest {
    { "automaticReviewReturn": True, .. } => true
    { "automaticReviewReturn": False, .. } => false
    { "automaticReviewReturn": _, .. } =>
      @failure.fail("invalid automatic review return setting")
    _ => false
  }

  Ok(
    @observation.collect(
      self.run,
      observer=self.observer,
      parent=self.parent,
      generation=self.generation,
      tasks=self.tasks,
      acceptances=match @jsonio.field(state, "acceptances") {
        Null => {}
        value => value
      },
      automatic~,
      include_reviews=listing,
      clock=self.clock,
    ),
  ) catch {
    @failure.TaskFailed(message) => {
      ignore(self.repositories())
      Err(message)
    }
  }
}

///|
async fn Monitor::history(
  self : Monitor,
  manifest : Json,
  state : Json,
  listing : Bool,
) -> (Json, Json, Array[Finding]) {
  let receipts = (self.run)(
    ["harnexus", "autonomy", "history", self.parent],
    None,
  )
  guard manifest
    is {
      "historyReconciled": String(reconciled),
      "resolvedEvents": resolved,
      ..
    } else {
    fail("missing history settings")
  }
  let (history, findings) = @delivery.observe(
    @jsonio.field(state, "history"),
    receipts,
    generation=self.generation,
    reconciled~,
    resolved~,
  )
  let prior = @jsonio.field(state, "delivery")

  if listing {
    return (history, prior, findings)
  }

  let own = Set([])

  for item in array_field(prior, "pending") {
    if item is { "event": { "eventId": String(id), .. }, .. } {
      own.add(
        ("receipt:observer:\{self.observer}:event:\{id}", "delivery_unknown"),
      )
    }
  }

  let delivery = @delivery.reconcile(prior, receipts, self.observer, resolved)
  (history, delivery, findings.filter(item => !own.contains(item)))
}

///|
async fn Monitor::report(
  self : Monitor,
  manifest : Json,
  state : Json,
  now : Double,
  listing~ : Bool,
) -> Report raise @failure.TaskFailed {
  let prior = @jsonio.field(state, "delivery")
  let known = known_findings(prior)
  let sample = self.sample(manifest, state, listing) catch {
    error => if listing { Err(error.message()) } else { raise error }
  }

  // Keep the diagnostic out of saved findings so a change of cause cannot repeat a notification.
  let (targets, effective_tasks, collection_error) = match sample {
    Ok({ "targets": targets, "tasks": tasks, .. }) =>
      (Some(targets), tasks, None)
    Ok(_) => @failure.fail("invalid collection")
    Err(message) => (None, self.tasks, Some(message))
  }

  let survey = @decision.survey(manifest, state, targets, now, known)
  let (history, delivery, extra) = self.history(manifest, state, listing) catch {
    _ => {
      for (key, _) in known {
        if key.has_prefix("receipt:") || key == "history" {
          survey.uncertain_targets[key] = None
        }
      }

      (@jsonio.field(state, "history"), prior, [("history", "unavailable")])
    }
  }
  survey.findings.append(extra)
  let uncertain = @decision.unconfirmed(known, survey.uncertain_targets)
  let board = @task_state.board(
    effective_tasks,
    survey.targets,
    survey.findings,
    @decision.carried(uncertain, survey.findings),
  )
  {
    survey,
    collection_error,
    history,
    delivery,
    uncertain,
    board,
    rows: array_field(board, "rows"),
  }
}

///|
fn Report::visible(
  self : Report,
  actor : String?,
  everything : Bool,
) -> Array[Json] {
  self.rows.filter(row => {
    let who = @jsonio.field(row, "actor")
    (everything || who != Json::string("none")) &&
    (match actor {
      Some(name) => who == Json::string(name)
      None => true
    })
  })
}

///|
fn next_action(step : Json, part : Json, actor : Json) -> String {
  if part is { "carried": true, .. } || part is { "status": "unobservable", .. } {
    return "restore_observation"
  }

  if actor is String("none") {
    return "none"
  }

  match step {
    String("handoff") => "verify_handoff"
    String("implementation" | "independent_review") if actor
      is String("orchestrator") => "check_progress"
    String("implementation") => "continue_work"
    String("independent_review") => "review"
    String("review_return") => "verify_return"
    String("review_threads") => "check_threads"
    String("conflict") => "resolve_conflict"
    String("ci") if actor is String("worker") => "fix_ci"
    String("ci") if actor is String("ci") => "wait_for_ci"
    String("ci") => "verify_required_checks"
    String("merge_condition" | "follow_up") => "check_condition"
    String("completion") => "verify_completion"
    _ => "inspect"
  }
}

///|
fn Report::session_problem(self : Report, key : Json, target : Json) -> String {
  if key is Null || target is Null || @jsonio.field(target, "progress") is Null {
    return "unobservable"
  }
  let issues = array_field(target, "issues")
  if issues.contains("crew_pending") || issues.contains("binding_unconfirmed") {
    return "unobservable"
  }
  for row in self.rows {
    for part in array_field(row, "breakdown") {
      if array_field(part, "refs").any(item => {
          @jsonio.field(item, "session") == key
        }) {
        if part is { "carried": true, .. } {
          return "unobservable"
        }
        match @jsonio.field(part, "status") {
          String("stalled" | "failed" | "interrupted" | "unobservable") as status =>
            return @jsonio.as_text(status)
          _ => ()
        }
      }
    }
  }
  ""
}

///|
fn Report::review_progress(self : Report, now : Double) -> Json {
  let progress : Map[String, Json] = Map([])
  if self.survey.targets is Some(Object(targets)) {
    for key, target in targets {
      if target is { "review": _, "request": request, .. } {
        let elapsed = match @jsonio.field(request, "firstRequestedAt") {
          Number(ms, ..) if ms > 0 && ms.floor() == ms && ms <= now * 1000 =>
            Json::number(((now * 1000 - ms) / 1000).floor())
          _ => Json::null()
        }
        let worker = @jsonio.field(request, "worker")
        let worker_key = match (@task_state.subject(key), worker) {
          (Session(task, IndependentReview, _), String(id)) =>
            Json::string("launch:\{task}:\{id}")
          _ => Json::null()
        }
        let worker_target = match worker_key {
          String(id) => targets.get(id).unwrap_or(Json::null())
          _ => Json::null()
        }
        let worker_turn = @jsonio.field(worker_target, "turn")
        let review = @jsonio.field(target, "review")
        let delivery = @jsonio.field(review, "return")
        let reviewer_turn = @jsonio.field(target, "turn")
        let evidence : Array[Json] = []
        for pr in array_field(self.board, "evidence") {
          for entry in array_field(pr, "independentReviews") {
            if @jsonio.field(entry, "session") == Json::string(key) {
              evidence.push({
                "pr": @jsonio.field(pr, "pr"),
                "currentHead": @jsonio.field(pr, "head"),
                "reviewedHead": @jsonio.field(entry, "head"),
                "matchesHead": @jsonio.field(entry, "matchesHead"),
                "verdict": @jsonio.field(entry, "verdict"),
                "source": @jsonio.field(entry, "source"),
              })
            }
          }
        }
        let request_confirmed = @jsonio.field(request, "requestConfirmed")
          is True
        let reviewer_problem = self.session_problem(Json::string(key), target)
        let worker_problem = self.session_problem(worker_key, worker_target)
        let return_confirmed = @jsonio.field(review, "basis") is String(_)
        let (actor, action, reason) = match (delivery, worker_turn) {
          _ if !request_confirmed =>
            ("orchestrator", "verify_return", "request_unconfirmed")
          _ if reviewer_problem == "unobservable" =>
            ("orchestrator", "restore_observation", "reviewer_unobservable")
          _ if reviewer_problem != "" =>
            ("orchestrator", "check_reviewer", reviewer_problem)
          (String("no_record" | "not_applicable"), _) if reviewer_turn
            is String("inProgress") =>
            ("reviewer", "wait", "review_in_progress")
          (String("unverifiable"), _) if reviewer_turn is String("inProgress") &&
            @jsonio.field(review, "reason") ==
            Json::string("verdict_unavailable") =>
            ("reviewer", "wait", "review_in_progress")
          (String("pending"), _) if reviewer_turn is String("inProgress") =>
            ("reviewer", "wait", "return_pending")
          _ if return_confirmed && worker_problem == "unobservable" =>
            ("orchestrator", "restore_observation", "worker_unobservable")
          _ if return_confirmed && worker_problem != "" =>
            ("orchestrator", "check_worker", worker_problem)
          (_, String("inProgress")) if return_confirmed =>
            ("worker", "wait", "worker_in_progress")
          (_, String("completed")) if return_confirmed =>
            ("unknown", "wait", "worker_turn_completed")
          _ => ("orchestrator", "verify_return", "return_unconfirmed")
        }
        progress[key] = {
          "round": @jsonio.field(request, "round"),
          "elapsedSeconds": elapsed,
          "turn": @jsonio.field(target, "turn"),
          "workerTurn": worker_turn,
          "return": delivery,
          "returnBasis": @jsonio.field(review, "basis"),
          "reviewedBase": @jsonio.field(
            @jsonio.field(target, "version"),
            "base",
          ),
          "reviewedHead": @jsonio.field(
            @jsonio.field(target, "version"),
            "head",
          ),
          "next": { "actor": actor, "action": action, "reason": reason },
          "reviewEvidence": Json::array(evidence),
        }
      }
    }
  }
  Json::object(progress)
}

///|
fn compact_rows(
  rows : Array[Json],
  actor : String?,
  gaps : Array[Json],
) -> Unit {
  for row in rows {
    let who = @jsonio.field(row, "actor")
    let step = @jsonio.field(row, "step")

    for part in array_field(row, "breakdown") {
      if actor is Some(name) && who != Json::string(name) {
        if part is { "status": "unobservable", .. } {
          gaps.push({
            "scope": step,
            "task": @jsonio.field(row, "task"),
            "reason": @jsonio.field(part, "reason"),
            "refs": @jsonio.field(part, "refs"),
          })
        }
      } else if part is Object(fields) {
        fields["nextAction"] = Json::string(next_action(step, part, who))
      }
    }
  }
}

///|
async fn overview(
  manifest : Json,
  state : Json,
  run : Query,
  clock : () -> Double,
  actor : String?,
  everything : Bool,
  compact~ : Bool = false,
  recheck~ : async (String, String) -> Json raise @failure.TaskFailed = (_, _) => {
    Json::null()
  },
  metrics~ : Array[Json]? = Some([]),
  read_states~ : () -> Json = () => Json::null(),
) -> Json raise @failure.TaskFailed {
  let now = clock()
  let monitor = Monitor::new(manifest, state, run, clock)
  let files = read_states()
  let report = monitor.report(manifest, state, now, listing=true)
  let gaps : Array[Json] = []
  let previous = @jsonio.field(state, "decision")

  if report.collection_error is Some(detail) {
    gaps.push({
      "scope": "targets",
      "reason": "collection_unavailable",
      "detail": Json::string(detail),
    })
  } else if previous is Null {
    gaps.push({ "scope": "stall", "reason": "first_observation" })
  }

  for reason in ["coverage_unknown", "unavailable"] {
    if report.survey.findings.contains(("history", reason)) {
      gaps.push({ "scope": "history", "reason": Json::string(reason) })
    }
  }

  gaps.append(array_field(report.board, "gaps"))
  attach_verdicts(
    array_field(report.board, "evidence"),
    metrics,
    now * 1000,
    gaps,
    run,
    files,
    read_states,
    () => recheck(monitor.parent, monitor.generation),
  )
  let incomplete = !gaps.is_empty() ||
    report.rows.any(row => {
      array_field(row, "breakdown").any(part => {
        part is { "status": "unobservable", .. }
      })
    })
  let result : Map[String, Json] = {
    "parent": Json::string(monitor.parent),
    "generation": Json::string(monitor.generation),
    "observedAt": Json::number(now),
    "previousObservedAt": @jsonio.field(previous, "observed_at"),
    "coverage": if incomplete {
      "incomplete"
    } else {
      "observed"
    },
    "gaps": Json::array(gaps),
    "rows": Json::array(report.visible(actor, everything)),
  }

  if compact {
    compact_rows(report.rows, actor, gaps)
    result["reviewProgress"] = report.review_progress(now)
  } else {
    result["tasks"] = @jsonio.field(report.board, "tasks")
    result["evidence"] = @jsonio.field(report.board, "evidence")
  }

  Json::object(result)
}
