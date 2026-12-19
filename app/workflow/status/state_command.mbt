///|
/// Every state file of the owned kinds, by path.
pub fn state_command(env : @environment.Env) -> Json raise @failure.TaskFailed {
  let listed : Array[(String, Json)] = []

  for path in list_state_paths(env.state_root()) {
    listed.push((path, @store.read_json_or_null(path)))
  }

  Json::object(Map::from_array(listed))
}

///|
pub async fn autonomy_state_command(
  env : @environment.Env,
  parent : String,
  generation : String,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  autonomy_state_in(env, parent, generation, asked => {
    @bridge.read_autonomy_history(env, which("harnexus"), asked)
  })
}

///|
async fn autonomy_state_in(
  env : @environment.Env,
  parent : String,
  generation : String,
  read_history : async (String) -> Json? noraise,
) -> Json raise @failure.TaskFailed {
  let sessions : Array[Json] = []
  let fetched : Ref[Json??] = Ref(None)

  // Every review of one parent shares its history, so the host is asked once.
  let receipts_of = async fn(asked : String) -> Json? noraise {
    match fetched.val {
      Some(receipts) => receipts
      None => {
        let receipts = read_history(asked)
        fetched.val = Some(receipts)
        receipts
      }
    }
  }

  for kind in ["launch", "review"] {
    for directory in list_subdirectories(@path.join([env.state_root(), kind])) {
      let records = @store.read_records(directory)
      let state = match records.state {
        Some(Object(m)) => m
        _ => {}
      }

      let pending = match records.pending {
        Some(Object(m)) => m
        _ => {}
      }

      let history = @store.read_json_or_null(
        @path.join([directory, "history.json"]),
      )

      let archived = match history {
        Null => {}
        Array(entries) if entries.length() > 0 =>
          match entries[entries.length() - 1] {
            Object(m) => m
            _ => {}
          }
        Array(_) => {}
        _ => @failure.fail("invalid refusal history in \{directory}")
      }

      let matches = fn(record : Map[String, Json]) -> Bool {
        record.get("parentThreadId") == Some(Json::string(parent)) &&
        record.get("autonomyGeneration") == Some(Json::string(generation))
      }

      if !matches(state) && !matches(pending) && !matches(archived) {
        continue
      }

      let using_archive = !matches(pending) && !matches(state)

      let selected = if matches(pending) {
        pending
      } else if matches(state) {
        state
      } else {
        archived
      }

      let conflict = !state.is_empty() &&
        !pending.is_empty() &&
        (
          state.get("parentThreadId") != pending.get("parentThreadId") ||
          state.get("autonomyGeneration") != pending.get("autonomyGeneration")
        )

      let status = if using_archive {
        Json::string("refusal_archived")
      } else {
        selected.get("status").unwrap_or(Json::null())
      }

      let bound = if matches(state) {
        @workflow.recorded_creation_binding(Json::object(state))
      } else if state.is_empty() && matches(pending) {
        @workflow.creation_answer_binding(pending)
      } else {
        Json::null()
      }

      let refusal_outcome = match selected.get("answer") {
        Some(Object(answer)) => answer.get("outcome").unwrap_or(Json::null())
        _ => Json::null()
      }

      let next = if conflict {
        "Records disagree; do not resend. Inspect both records, host history, and actual threads."
      } else {
        match status {
          String("refused") =>
            "Inspect the refusal and confirm the first turn did not run before resolving."
          String("refusal_archived") if refusal_outcome ==
            Json::string("first_turn_refused") =>
            "Confirm the first turn did not run and fix the cause before an explicit retry."
          String("refusal_archived") =>
            "Inspect the refusal and host history; this record does not permit an automatic retry."
          String(_) =>
            "Do not resend; inspect the pending record, host history, and actual thread."
          _ if bound == Json::boolean(false) =>
            "The creation was unbound; inspect the actual thread and current generation."
          _ if bound is Null =>
            "Creation binding is unknown; inspect the host history and actual thread."
          _ => "Check the current generation and actual thread."
        }
      }

      let candidate = match selected.get("candidate") {
        Some(Object(m)) => m
        _ => {}
      }

      let request = match selected.get("request") {
        Some(Object(m)) => m
        _ => {}
      }

      let shown : Map[String, Json] = {
        "kind": Json::string(kind),
        "taskId": if kind == "launch" {
          request.get("taskId").unwrap_or(Json::null())
        } else {
          candidate.get("taskId").unwrap_or(Json::null())
        },
        "threadId": if kind == "launch" {
          selected.get("threadId").unwrap_or(Json::null())
        } else {
          selected
          .get("reviewer")
          .unwrap_or(selected.get("threadId").unwrap_or(Json::null()))
        },
        "workerThreadId": candidate.get("workerChatId").unwrap_or(Json::null()),
        "base": candidate.get("base").unwrap_or(Json::null()),
        "head": candidate.get("head").unwrap_or(Json::null()),
        "pending": status,
        "reason": selected.get("reason").unwrap_or(Json::null()),
        "refusalOutcome": refusal_outcome,
        "autonomyBound": bound,
        "statePath": Json::string(records.state_path),
        "pendingPath": Json::string(records.pending_path),
        "next": Json::string(next),
      }

      if kind == "review" {
        shown["round"] = selected
          .get("autonomyReturnRound")
          .unwrap_or(Json::null())
        shown["prUrl"] = candidate.get("prUrl").unwrap_or(Json::null())
        shown["documentRefs"] = candidate
          .get("documentRefs")
          .unwrap_or(Json::null())
        shown["impact"] = candidate.get("impact").unwrap_or(Json::null())
        shown["returnDelivery"] = if using_archive {
          Json::object({
            "status": Json::string("not_applicable"),
            "reason": Json::string("refused_request"),
          })
        } else {
          @workflow.review_return_delivery(
            env,
            directory,
            Some(selected),
            (pending, state) => {
              match (pending, state) {
                (Some(record), _) if matches(record) => pending
                (_, Some(record)) if matches(record) => state
                _ => None
              }
            },
            receipts_of,
          )
        }
      }

      sessions.push(Json::object(shown))
    }
  }

  Json::object({
    "parentThreadId": Json::string(parent),
    "autonomyGeneration": Json::string(generation),
    "sessions": Json::array(sessions),
  })
}

///|
/// The kinds of state this CLI keeps; the watch directory beside them belongs to pr-wake and is never read.
let owned_kinds : Array[String] = ["cloud-review", "launch", "review"]

///|
fn list_state_paths(root : String) -> Array[String] raise @failure.TaskFailed {
  let paths : Array[String] = []

  for kind in owned_kinds {
    for key_path in list_subdirectories(@path.join([root, kind])) {
      for name in list_names(key_path) {
        if name.has_suffix(".json") {
          paths.push(@path.join([key_path, name]))
        }
      }
    }
  }

  paths.sort_by(String::lexical_compare)

  paths
}

///|
fn list_subdirectories(
  path : String,
) -> Array[String] raise @failure.TaskFailed {
  let subdirectories : Array[String] = []

  if @store.is_directory(path) {
    for name in list_names(path) {
      let child = @path.join([path, name])
      if @store.is_directory(child) {
        subdirectories.push(child)
      }
    }
  }

  subdirectories
}

///|
fn list_names(path : String) -> Array[String] raise @failure.TaskFailed {
  let names = @store.list_directory_if_exists(path) catch {
    failed => @failure.fail(failed.user_message())
  }

  names.unwrap_or([])
}
