///|
pub fn report_launches(
  env : @environment.Env,
  parent : String,
  generation : String,
  task : String,
) -> (Json, Json) raise @failure.TaskFailed {
  let query : AutonomyQuery = { parent, generation, }
  let sessions : Array[Json] = []
  let raw : Map[String, Json] = Map([])

  // Launch keys include the project, which report requests do not supply.
  for directory in list_subdirectories(@path.join([env.state_root(), "launch"])) {
    let records = @store.read_records(directory)
    guard query.select(records, directory) is Some(selection) else { continue }
    let shown = show_session("launch", records, selection)
    guard shown.get("taskId") == Some(Json::string(task)) else { continue }

    sessions.push(Json::object(shown))

    for name in list_names(directory) {
      if name.has_suffix(".json") {
        let path = @path.join([directory, name])
        raw[path] = @store.read_json_or_null(path)
      }
    }
  }

  (
    {
      "parentThreadId": Json::string(parent),
      "autonomyGeneration": Json::string(generation),
      "sessions": Json::array(sessions),
    },
    Json::object(raw),
  )
}

///|
pub fn launch_records_for_task(
  sessions : Json,
  task : String,
) -> Json raise @failure.TaskFailed {
  guard @jsonio.field(sessions, "sessions") is Array(items) else {
    @failure.fail("launch records unavailable")
  }
  let raw : Map[String, Json] = Map([])
  for item in items {
    guard item
      is {
        "kind": "launch",
        "taskId": String(id),
        "statePath": String(path),
        ..
      } &&
      id == task else {
      continue
    }
    let directory = @path.dirname(path)
    for name in list_names(directory) {
      if name.has_suffix(".json") {
        let record_path = @path.join([directory, name])
        raw[record_path] = @store.read_json_or_null(record_path)
      }
    }
  }
  Json::object(raw)
}

///|
pub fn issue_state(
  env : @environment.Env,
  issue : String,
) -> Json raise @failure.TaskFailed {
  guard @dispatch.issue_key(issue, []) is Some(key) && key.has_prefix("gh:") else {
    @failure.fail("--issue requires OWNER/REPO#123")
  }
  let number = key.split("#").collect()[1].to_owned()
  let candidates : Array[Json] = []
  let directories = list_subdirectories(
    @path.join([env.state_root(), "launch"]),
  )
  directories.sort_by(String::lexical_compare)

  for directory in directories {
    let records = @store.read_records(directory)
    for
      (source, value) in [
        ("state", records.state),
        ("pending", records.pending),
      ] {
      guard value is Some(record) && record is { "request": request, .. } else {
        continue
      }
      let task = @jsonio.field(request, "taskId")

      let refs = match @jsonio.field(request, "documentRefs") {
        Array(items) => items
        _ => []
      }

      let evidence : Array[Json] = []
      let unqualified : Array[Json] = []
      let mut other_repo = false

      for i, reference in [task] + refs {
        guard reference is String(raw) else { continue }
        let field = if i == 0 { "taskId" } else { "documentRefs" }
        let reason : Json = { "field": Json::string(field), "value": reference }

        match @dispatch.issue_key(raw, []) {
          Some(found) if found == key => evidence.push(reason)
          Some(found) if found.has_suffix("#" + number) => other_repo = true
          _ if raw == number || raw == "#" + number => unqualified.push(reason)
          _ => ()
        }
      }

      let ambiguous = evidence.is_empty()
      if ambiguous {
        guard !unqualified.is_empty() && !other_repo else { continue }
      }

      let candidate : Map[String, Json] = {
        "source": Json::string(source),
        "taskId": task,
        "projectId": @jsonio.field(request, "projectId"),
        "threadId": @jsonio.field(record, "threadId"),
        "parentThreadId": @jsonio.field(record, "parentThreadId"),
        "autonomyGeneration": @jsonio.field(record, "autonomyGeneration"),
        "ambiguous": Json::boolean(ambiguous),
        "evidence": Json::array(if ambiguous { unqualified } else { evidence }),
      }

      if @jsonio.field(record, "status") is String(status) {
        candidate["status"] = Json::string(status)
      }

      candidates.push(Json::object(candidate))
    }
  }

  { "issue": Json::string(key), "candidates": Json::array(candidates) }
}
