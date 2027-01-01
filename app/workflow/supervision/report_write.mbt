///|
pub async fn report_write(
  path : String,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let input = @store.read_regular_json(path)
  if @jsonio.field(@jsonio.field(input, "payload"), "workerFinished") is True {
    @failure.fail("workerFinished requires an explicit report-patch handoff")
  }
  report_write_value(report_write_result_env(input, env, which~))
}

///|
pub async fn report_write_for_launch(
  input : Json,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  match report_write_result_env(input, env, which~) {
    Written(answer) => { "status": "registered", "result": answer }
    RevisionConflict =>
      {
        "status": "unconfirmed",
        "reason": "report revision conflict",
        "input": input,
      }
    SavedInconsistent =>
      {
        "status": "saved_inconsistent",
        "reason": Json::string(SAVED_INCONSISTENT),
        "input": input,
      }
  }
}

///|
priv enum ReportWriteResult {
  Written(Json)
  RevisionConflict
  SavedInconsistent
}

///|
const SAVED_INCONSISTENT : String = "report saved but assignment is inconsistent or unavailable; inspect the saved report and launch before recovery; do not resend automatically"

///|
fn report_write_value(
  result : ReportWriteResult,
) -> Json raise @failure.TaskFailed {
  match result {
    Written(answer) => answer
    RevisionConflict =>
      @failure.fail("report revision conflict; no write occurred")
    SavedInconsistent => @failure.fail(SAVED_INCONSISTENT)
  }
}

///|
async fn report_write_result_env(
  input : Json,
  env : @environment.Env,
  which~ : (String) -> String?,
  listed~ : Json? = None,
  launches~ : (Json, Json)? = None,
) -> ReportWriteResult raise @failure.TaskFailed {
  if report_protocol(env, which~) != 1 {
    @failure.fail("report writing is unsupported by this host")
  }

  let caller = match env.get_nonempty("CODEX_THREAD_ID") {
    Some(id) if !id.trim().is_empty() => id
    _ => @failure.fail("report writing requires a thread")
  }

  let run : Query = (argv, payload) => {
    if argv is ["harnexus", "autonomy", "report-list"] && listed is Some(value) {
      value
    } else {
      run_command(env, argv, payload, which~)
    }
  }

  let mut initial_launches = launches
  let mut measurement_launches : (Json, Json)? = None
  let result = report_write_result_in(input, caller, run, (
    parent,
    generation,
    task,
  ) => {
    let value = match initial_launches {
      Some(value) => {
        initial_launches = None
        value
      }
      None => @status.report_launches(env, parent, generation, task)
    }
    if measurement_launches is None {
      measurement_launches = Some(value)
    }
    value
  })
  if result is Written(answer) && measurement_launches is Some(launch_data) {
    record_draft_measurement(input, answer, caller, env, launch_data) catch {
      _ => ()
    }
  }
  result
}

///|
async fn report_write_result_in(
  input : Json,
  caller : String,
  run : Query,
  read_launches : async (String, String, String) -> (Json, Json) raise @failure.TaskFailed,
) -> ReportWriteResult raise @failure.TaskFailed {
  guard report_fields(input, [
      "parentThreadId", "generation", "taskId", "eventId", "expectedRevision", "workerThreadId",
      "payload",
    ]) &&
    input
    is {
      "parentThreadId": String(parent),
      "generation": String(generation),
      "taskId": String(task),
      "eventId": String(event),
      "expectedRevision": Number(revision, ..),
      "workerThreadId": worker,
      "payload": payload,
      ..
    } &&
    !parent.trim().is_empty() &&
    !generation.trim().is_empty() &&
    !task.trim().is_empty() &&
    !event.trim().is_empty() &&
    revision >= 0 &&
    revision <= 2147483647 &&
    revision.to_int().to_double() == revision &&
    (worker is Null || (worker is String(w) && !w.trim().is_empty())) else {
    @failure.fail("invalid report request")
  }
  guard run(["harnexus", "autonomy", "list"], None) is Array(parents) &&
    parents.filter(p => {
      @jsonio.field(p, "threadId") == Json::string(parent) &&
      @jsonio.field(p, "generation") == Json::string(generation) &&
      @jsonio.field(p, "active") is True
    })
    is [registration] &&
    @jsonio.field(registration, "repositories") is Array(repos) &&
    repos.all(r => r is String(_)) else {
    @failure.fail("parent or generation unavailable")
  }
  let repositories = repos.map(@jsonio.as_text)
  let parent_only = worker is Null

  if caller == parent {
    if !report_parent_payload(payload, repositories, parent_only) {
      @failure.fail("invalid parent report payload")
    }
  } else if !(worker == Json::string(caller) &&
    report_progress_fields(payload, repositories)) {
    @failure.fail("invalid worker report payload or caller")
  }

  let (sessions, raw) = read_launches(parent, generation, task)
  guard sessions
    is {
      "parentThreadId": String(p),
      "autonomyGeneration": String(g),
      "sessions": Array(items),
      ..
    } &&
    p == parent &&
    g == generation else {
    @failure.fail("launch records unavailable")
  }

  let launches = items.filter(item => {
    @jsonio.field(item, "kind") == Json::string("launch") &&
    @jsonio.field(item, "taskId") == Json::string(task)
  })

  async fn snapshot() -> Json raise @failure.TaskFailed {
    let (current, records) = read_launches(parent, generation, task)
    report_session_snapshot(current, records, task)
  }

  let initial = report_session_snapshot(sessions, raw, task)
  let mut launch_request = Json::null()

  if parent_only {
    if !launches.is_empty() {
      @failure.fail("task has a worker launch")
    }
  } else {
    guard launches is [launch] &&
      @jsonio.field(launch, "threadId") == worker &&
      @jsonio.field(launch, "pending") is Null &&
      @jsonio.field(launch, "autonomyBound") is True &&
      @jsonio.field(launch, "recordConflict") is False &&
      @jsonio.field(launch, "statePath") is String(path) else {
      @failure.fail("worker launch is missing or ambiguous")
    }
    let record = @jsonio.field(raw, path)
    guard @jsonio.field(record, "parentThreadId") == Json::string(parent) &&
      @jsonio.field(record, "autonomyGeneration") == Json::string(generation) &&
      @jsonio.field(@jsonio.field(record, "request"), "taskId") ==
      Json::string(task) else {
      @failure.fail("worker launch changed")
    }
    launch_request = @jsonio.field(record, "request")

    if caller == parent {
      let target = @jsonio.field(payload, "target")
      if !report_target_allowed(target, launch_request) {
        @failure.fail("target contradicts launch permission")
      }
    }
  }

  let listed = run(
    ["harnexus", "autonomy", "report-list"],
    Some({
      "parentThreadId": Json::string(parent),
      "generation": Json::string(generation),
    }),
  )
  guard listed is { "records": Array(records), .. } else {
    @failure.fail("saved reports unavailable")
  }

  let previous = records.filter(r => {
    @jsonio.field(r, "taskId") == Json::string(task)
  })

  if previous.length() > 1 {
    @failure.fail("ambiguous saved report")
  }

  if previous is [record] {
    if @jsonio.field(record, "workerThreadId") != worker {
      @failure.fail("report worker changed")
    }

    let prior = @jsonio.field(record, "parentPayload")

    if caller == parent &&
      !(prior is Null) &&
      (
        @jsonio.field(prior, "goal") != @jsonio.field(payload, "goal") ||
        @jsonio.field(prior, "target") != @jsonio.field(payload, "target")
      ) {
      @failure.fail("report goal or target changed")
    }

    if caller != parent &&
      (
        !report_parent_payload(prior, repositories, false) ||
        !report_target_allowed(@jsonio.field(prior, "target"), launch_request)
      ) {
      @failure.fail("parent goal unavailable")
    }
  } else if caller != parent {
    @failure.fail("parent must register the task first")
  }

  if snapshot() != initial {
    @failure.fail("launch records changed")
  }

  let answer = run(["harnexus", "autonomy", "report-write"], Some(input)) catch {
    _ =>
      @failure.fail(
        "report write outcome unknown; retry the same event and input",
      )
  }
  if answer
    is { "outcome": "rejected", "reason": "report_revision_conflict", .. } {
    return RevisionConflict
  }
  guard report_valid_write_answer(answer, revision) else {
    @failure.fail(
      "report write failed or outcome unknown; retry the same event",
    )
  }
  let after = Some(snapshot()) catch { _ => None }

  if after != Some(initial) {
    return SavedInconsistent
  }

  Written(answer)
}

///|
fn report_valid_write_answer(answer : Json, previous : Double) -> Bool {
  answer is { "revision": Number(next, repr~), "updatedAt": String(at), .. } &&
  next == previous + 1 &&
  (
    repr is None ||
    (
      repr is Some(text) &&
      !text.contains(".") &&
      !text.contains("e") &&
      !text.contains("E")
    )
  ) &&
  @timestamp.parse(at) is Some(_)
}

///|
fn report_session_snapshot(
  sessions : Json,
  raw : Json,
  task : String,
  launch_only~ : Bool = true,
) -> Json raise @failure.TaskFailed {
  report_scoped_snapshot(sessions, raw, Some(task), launch_only~)
}

///|
fn report_scoped_snapshot(
  sessions : Json,
  raw : Json,
  task : String?,
  launch_only~ : Bool = false,
) -> Json raise @failure.TaskFailed {
  guard sessions is { "sessions": Array(items), .. } && raw is Object(records) else {
    @failure.fail("launch records unavailable")
  }
  let selected : Array[Json] = []

  for item in items {
    if (
        task is None ||
        (task is Some(id) && @jsonio.field(item, "taskId") == Json::string(id))
      ) &&
      (!launch_only || @jsonio.field(item, "kind") == Json::string("launch")) {
      let path = @jsonio.field(item, "statePath")
      let pending = @jsonio.field(item, "pendingPath")

      let prefix = match path {
        String(name) if name.has_suffix("/state.json") =>
          name[:name.length() - "state.json".length()].to_owned()
        _ => ""
      }

      let related : Map[String, Json] = Map([])

      for name, value in records {
        if Json::string(name) == path ||
          Json::string(name) == pending ||
          (!prefix.is_empty() && name.has_prefix(prefix)) {
          related[name] = value
        }
      }

      selected.push({ "session": item, "records": Json::object(related) })
    }
  }

  selected.sort_by((a, b) => {
    String::lexical_compare(a.stringify(), b.stringify())
  })

  {
    "parentThreadId": @jsonio.field(sessions, "parentThreadId"),
    "autonomyGeneration": @jsonio.field(sessions, "autonomyGeneration"),
    "sessions": Json::array(selected),
  }
}
