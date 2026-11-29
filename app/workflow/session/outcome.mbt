///|
/// Stores evidence and parent decisions locally. Does not send to an App or schedule any work.
pub async fn outcome(
  args : @workflow.OutcomeInput,
  env : @environment.Env,
) -> Json raise @failure.TaskFailed {
  @workflow.refuse_in_cloud(env, "outcome")
  let launch = @request.LaunchRequest::from_json(
    @store.read_regular_json(args.request),
    @request.FileProbe::of_machine(),
  )
  let launch_dir = @store.state_directory(
    env.state_root(),
    "launch",
    launch.session_key(),
  )
  let ledger_dir = @store.state_directory(
    env.state_root(),
    "outcome",
    launch.session_key(),
  )
  let caller = @request.read_caller_id(env)

  let app = match @environment.app_of(env) {
    Codex => "codex"
    T3 => "t3"
  }

  let input = match args.input {
    Some(path) => @store.read_regular_json(path)
    None => Json::null()
  }

  if args.operation is Show {
    return run_outcome(
      launch_dir,
      ledger_dir,
      launch.to_json(),
      caller,
      app,
      Show,
      input,
    )
  }

  @store.with_lock(ledger_dir, "outcome", () => {
    run_outcome(
      launch_dir,
      ledger_dir,
      launch.to_json(),
      caller,
      app,
      args.operation,
      input,
    )
  })
}

///|
fn run_outcome(
  launch_dir : String,
  ledger_dir : String,
  request : Json,
  caller : String,
  app : String,
  operation : @workflow.OutcomeOperation,
  input : Json,
) -> Json raise @failure.TaskFailed {
  let launch = @store.read_records(launch_dir)
  if launch.pending is Some(_) {
    @failure.fail(
      "launch has an unresolved send; reconcile using state and resolve first",
    )
  }

  guard launch.state is Some(Object(state)) &&
    same_task(value_of(state, "request"), request) else {
    @failure.fail("outcome requires the matching confirmed launch request")
  }
  let worker = @request.check_chat_id(
    outcome_text(state, "threadId"),
    "threadId",
  )
  guard state.get("parentThreadId") is Some(String(parent)) else {
    @failure.fail(
      "outcome requires a launch with a recorded parent; existing launch remains unchanged",
    )
  }
  let parent = @request.check_chat_id(parent, "parentThreadId")
  let path = "\{ledger_dir}/state.json"
  let current = @store.read_json_or_null(path)
  let next = update_outcome(
    current, request, caller, app, parent, worker, operation, input,
  )
  let changed = current != next
  if changed {
    @store.save_json(path, next, exclusive=false)
  }

  Json::object({ "changed": Json::boolean(changed), "outcome": next })
}

///|
fn update_outcome(
  current : Json,
  request : Json,
  caller : String,
  app : String,
  parent : String,
  worker : String,
  operation : @workflow.OutcomeOperation,
  input : Json,
) -> Json raise @failure.TaskFailed {
  let keys = ["grantRef", "grantVersion", "planRef", "round", "candidate"]

  if current is Null {
    guard operation is Open && caller == parent && parent != worker else {
      @failure.fail("the parent must open the outcome ledger before use")
    }
    let opened = outcome_fields(input, keys, [])
    if outcome_text(opened, "grantRef") == outcome_text(opened, "planRef") {
      @failure.fail("grantRef and planRef must identify separate records")
    }

    let candidate = outcome_candidate(opened, "candidate")
    return Json::object({
      "version": Json::number(1),
      "taskId": @jsonio.field(request, "taskId"),
      "projectId": @jsonio.field(request, "projectId"),
      "completionTarget": @jsonio.field(request, "completionTarget"),
      "app": Json::string(app),
      "parentThreadId": Json::string(parent),
      "workerThreadId": Json::string(worker),
      "opened": input,
      "round": value_of(opened, "round"),
      "candidate": Json::string(candidate),
      "result": Json::null(),
      "decisions": Json::array([]),
    })
  }

  guard current is Object(fields) &&
    value_of(fields, "version") == Json::number(1) &&
    value_of(fields, "taskId") == @jsonio.field(request, "taskId") &&
    value_of(fields, "projectId") == @jsonio.field(request, "projectId") &&
    value_of(fields, "completionTarget") ==
    @jsonio.field(request, "completionTarget") &&
    value_of(fields, "app") == Json::string(app) &&
    value_of(fields, "workerThreadId") == Json::string(worker) &&
    value_of(fields, "parentThreadId") == Json::string(parent) else {
    @failure.fail("outcome does not match the confirmed task and host")
  }
  let parent_only = operation is Open || operation is Decide
  if (parent_only && caller != parent) ||
    (operation is Report && caller != worker) ||
    (operation is Show && caller != parent && caller != worker) {
    @failure.fail("the current thread cannot perform this outcome operation")
  }

  match operation {
    Open =>
      if input == value_of(fields, "opened") {
        current
      } else {
        @failure.fail(
          "outcome already opened; grant, parent and initial round cannot be replaced",
        )
      }
    Show => current
    Report => update_outcome_report(current, fields, input)
    Decide => update_outcome_decision(current, fields, input)
  }
}

///|
fn update_outcome_report(
  current : Json,
  fields : Map[String, Json],
  input : Json,
) -> Json raise @failure.TaskFailed {
  let report = outcome_fields(
    input,
    ["round", "candidate", "status", "evidence"],
    [],
  )
  check_outcome_round(fields, report)

  match outcome_text(report, "status") {
    "ready" | "blocked" | "stopped" => ()
    _ => @failure.fail("report status must be ready, blocked, or stopped")
  }

  let recorded = value_of(fields, "result")
  if @jsonio.field(recorded, "report") == input {
    return current
  }

  if !(recorded is Null) || !(value_of(fields, "closed") is Null) {
    @failure.fail(
      "this round already has a result or is closed; inspect it instead",
    )
  }

  let next = copy_outcome_fields(fields)
  next["result"] = Json::object({
    "report": input,
    "delivery": Json::string("not_attempted"),
  })
  Json::object(next)
}

///|
fn update_outcome_decision(
  current : Json,
  fields : Map[String, Json],
  input : Json,
) -> Json raise @failure.TaskFailed {
  let decision = outcome_fields(
    input,
    ["round", "candidate", "verdict", "reason"],
    ["nextRound", "nextCandidate"],
  )
  let round = value_of(decision, "round")
  guard value_of(fields, "decisions") is Array(history) else {
    @failure.fail("outcome does not contain a decision history")
  }

  for saved in history {
    let previous = @jsonio.field(saved, "decision")
    if @jsonio.field(previous, "round") == round {
      if previous == input {
        return current
      }

      @failure.fail("this round already has a different decision")
    }
  }

  check_outcome_round(fields, decision)
  let result = value_of(fields, "result")
  if result is Null || !(value_of(fields, "closed") is Null) {
    @failure.fail(
      "read a result before deciding; closed outcomes do not advance",
    )
  }

  let verdict = outcome_text(decision, "verdict")
  let next = copy_outcome_fields(fields)

  match verdict {
    "revise" => {
      let next_round = Json::string(outcome_text(decision, "nextRound"))
      let next_candidate = outcome_candidate(decision, "nextCandidate")

      if next_round == round ||
        history
        .iter()
        .any(fn(saved) {
          @jsonio.field(@jsonio.field(saved, "decision"), "round") == next_round
        }) {
        @failure.fail("nextRound must be a new round")
      }

      next["round"] = next_round
      next["candidate"] = Json::string(next_candidate)
      next["result"] = Json::null()
    }
    "accept" | "stop" => {
      if decision.contains("nextRound") || decision.contains("nextCandidate") {
        @failure.fail("only revise accepts a next round and candidate")
      }

      if verdict == "accept" &&
        !(@jsonio.field(@jsonio.field(result, "report"), "status")
        is String("ready")) {
        @failure.fail("only a ready result can be accepted")
      }

      next["closed"] = Json::string(verdict)
    }
    _ => @failure.fail("decision verdict must be accept, revise, or stop")
  }

  let appended = history.copy()
  appended.push(Json::object({ "decision": input, "result": result }))
  next["decisions"] = Json::array(appended)
  Json::object(next)
}

///|
fn check_outcome_round(
  current : Map[String, Json],
  input : Map[String, Json],
) -> Unit raise @failure.TaskFailed {
  let candidate = outcome_candidate(input, "candidate")

  if value_of(input, "round") != value_of(current, "round") ||
    Json::string(candidate) != value_of(current, "candidate") {
    @failure.fail("round or candidate does not match the current outcome")
  }
}

///|
fn outcome_fields(
  value : Json,
  required : Array[String],
  optional : Array[String],
) -> Map[String, Json] raise @failure.TaskFailed {
  guard value is Object(fields) else {
    @failure.fail("outcome input must be an object")
  }

  for name in required {
    ignore(outcome_text(fields, name))
  }

  for name, _ in fields {
    if !required.contains(name) && !optional.contains(name) {
      @failure.fail("unexpected outcome field \{name}")
    }
  }

  fields
}

///|
fn outcome_text(
  fields : Map[String, Json],
  name : String,
) -> String raise @failure.TaskFailed {
  match value_of(fields, name) {
    String(text) => @request.check_single_line(text, name)
    _ => @failure.fail("\{name} must be a nonempty single-line string")
  }
}

///|
fn outcome_candidate(
  fields : Map[String, Json],
  name : String,
) -> String raise @failure.TaskFailed {
  let candidate = outcome_text(fields, name)
  if candidate.length() != 40 ||
    candidate
    .code_units()
    .iter()
    .any(fn(unit) {
      !(unit >= 48 && unit <= 57) && !(unit >= 97 && unit <= 102)
    }) {
    @failure.fail("\{name} must be a full lowercase Git SHA-1")
  }

  candidate
}

///|
fn copy_outcome_fields(fields : Map[String, Json]) -> Map[String, Json] {
  let next : Map[String, Json] = Map([])

  for key, value in fields {
    next[key] = value
  }

  next
}
