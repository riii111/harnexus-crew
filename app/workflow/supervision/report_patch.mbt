///|
pub async fn report_patch(
  input_path : String,
  retry : Bool,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let input = @store.read_regular_json(input_path)
  let journal_path = input_path + ".journal"
  let caller = match env.get_nonempty("CODEX_THREAD_ID") {
    Some(id) if !id.trim().is_empty() => id
    _ => @failure.fail("report writing requires a thread")
  }
  guard report_fields(input, [
      "parentThreadId", "generation", "taskId", "workerThreadId", "eventId", "changes",
      "handoff", "workerFinished",
    ]) &&
    input
    is {
      "parentThreadId": String(parent),
      "generation": String(generation),
      "taskId": String(task),
      "workerThreadId": worker,
      "eventId": String(event),
      "changes": Object(changes),
      ..
    } &&
    !parent.trim().is_empty() &&
    !generation.trim().is_empty() &&
    !task.trim().is_empty() &&
    !event.trim().is_empty() &&
    (worker is Null || (worker is String(w) && !w.trim().is_empty())) &&
    (caller == parent || worker == Json::string(caller)) &&
    report_fields(
      Json::object(changes),
      if caller == parent {
        [
          "title", "goal", "target", "expectedPullRequests", "selfReport", "researchAssessment",
          "implementationTarget", "expectedHeads",
        ]
      } else {
        [
          "progress", "artifacts", "validation", "blocker", "nextActor", "claimed",
          "complete", "questions", "pullRequests", "heads", "researchResult", "implementation",
        ]
      },
    ) &&
    @jsonio.field(input, "handoff") is (Null | True | False) &&
    @jsonio.field(input, "workerFinished") is (Null | True | False) else {
    @failure.fail("invalid report patch")
  }
  if @jsonio.field(input, "handoff") is True &&
    (caller == parent || changes.contains("nextActor")) {
    @failure.fail(
      "handoff requires a worker and cannot be combined with nextActor",
    )
  }
  if @jsonio.field(input, "workerFinished") is True &&
    !(@jsonio.field(input, "handoff") is True &&
    caller != parent &&
    !changes.contains("complete")) {
    @failure.fail(
      "workerFinished requires a worker handoff without a completion change",
    )
  }
  @store.with_lock(@path.dirname(journal_path), @path.basename(journal_path), () => {
    let mut cached : Json? = None
    let mut cached_launches : (Json, Json)? = None
    let existing = @store.read_private_json_if_exists(journal_path)
    let journal = match existing {
      Some(saved) if !retry => {
        guard @jsonio.field(saved, "input") == input else {
          @failure.fail("journal belongs to a different report patch")
        }
        saved
      }
      _ => {
        if retry &&
          !(existing is Some(saved) &&
          @jsonio.field(saved, "status") == Json::string("conflict")) {
          @failure.fail("retry requires a confirmed conflict in the journal")
        }
        let run : Query = (argv, payload) => {
          run_command(env, argv, payload, which~)
        }
        let listed = run(
          ["harnexus", "autonomy", "report-list"],
          Some({
            "parentThreadId": Json::string(parent),
            "generation": Json::string(generation),
          }),
        )
        cached = Some(listed)
        guard listed is { "records": Array(records), .. } else {
          @failure.fail("saved reports unavailable")
        }
        let found = records.filter(r => {
          @jsonio.field(r, "taskId") == Json::string(task)
        })
        guard found is [record] &&
          @jsonio.field(record, "workerThreadId") == worker &&
          @jsonio.field(record, "revision") is Number(_, ..) else {
          @failure.fail("saved report or worker unavailable")
        }
        if @jsonio.field(input, "workerFinished") is True &&
          @jsonio.field(@jsonio.field(record, "parentPayload"), "target") !=
          Json::string("merge") {
          @failure.fail("workerFinished requires a merge target")
        }
        let launch_data = @status.report_launches(env, parent, generation, task)
        let launch_snapshot = report_session_snapshot(
          launch_data.0,
          launch_data.1,
          task,
        )
        cached_launches = Some(launch_data)
        if retry {
          guard existing is Some(old) &&
            @jsonio.field(old, "launchSnapshot") == launch_snapshot &&
            report_patch_retry_allowed(
              @jsonio.field(old, "input"),
              input,
              @jsonio.field(old, "baseline"),
              record,
              caller == parent,
            ) else {
            @failure.fail("retry is unsafe or conflict is not confirmed")
          }
        }
        let progress = match
          @jsonio.field(
            record,
            if caller == parent {
              "parentPayload"
            } else {
              "workerPayload"
            },
          ) {
          Object(fields) => {
            let copy : Map[String, Json] = Map([])
            for key, value in fields {
              copy[key] = value
            }
            copy
          }
          Null if caller != parent =>
            Map([
              ("artifacts", []),
              ("validation", []),
              ("blocker", ""),
              ("nextActor", "unknown"),
              ("complete", false),
              ("questions", []),
              ("pullRequests", []),
              ("heads", {}),
            ])
          _ => @failure.fail("saved worker report unavailable")
        }
        for key, value in changes {
          progress[key] = value
        }
        if @jsonio.field(input, "workerFinished") is True &&
          progress.get("complete") != Some(Json::boolean(false)) {
          @failure.fail("workerFinished requires complete: false")
        }
        if @jsonio.field(input, "handoff") is True {
          progress["nextActor"] = "coordinator"
        }
        if caller != parent {
          // 担当が再び更新した後に古い終了申告を使わないため、引き継ぎ時だけ記録する。
          progress.remove("workerFinished") |> ignore
          if @jsonio.field(input, "workerFinished") is True {
            progress["workerFinished"] = true
          }
        }
        let prepared : Json = {
          "parentThreadId": Json::string(parent),
          "generation": Json::string(generation),
          "taskId": Json::string(task),
          "workerThreadId": worker,
          "eventId": Json::string(event),
          "expectedRevision": @jsonio.field(record, "revision"),
          "payload": Json::object(progress),
        }
        let created : Json = {
          "input": input,
          "baseline": record,
          "launchSnapshot": launch_snapshot,
          "prepared": prepared,
          "status": "prepared",
        }
        @store.save_json(journal_path, created, exclusive=existing is None)
        created
      }
    }
    match @jsonio.field(journal, "status") {
      String("written") => @jsonio.field(journal, "answer")
      String("conflict") =>
        { "status": "conflict", "journal": Json::string(journal_path) }
      String("saved_inconsistent") => @failure.fail(SAVED_INCONSISTENT)
      String("prepared") => {
        let launch_data = match cached_launches {
          Some(value) => value
          None => @status.report_launches(env, parent, generation, task)
        }
        if @jsonio.field(journal, "launchSnapshot") !=
          report_session_snapshot(launch_data.0, launch_data.1, task) {
          @failure.fail(
            "launch records changed; inspect the saved request before recovery",
          )
        }
        let result = report_write_result_env(
          @jsonio.field(journal, "prepared"),
          env,
          which~,
          listed=cached,
          launches=Some(launch_data),
        )
        let updated : Map[String, Json] = Map([
          ("input", input),
          ("baseline", @jsonio.field(journal, "baseline")),
          ("launchSnapshot", @jsonio.field(journal, "launchSnapshot")),
          ("prepared", @jsonio.field(journal, "prepared")),
        ])
        match result {
          Written(answer) => {
            updated["status"] = "written"
            updated["answer"] = answer
          }
          RevisionConflict => updated["status"] = "conflict"
          SavedInconsistent => updated["status"] = "saved_inconsistent"
        }
        @store.save_json(journal_path, Json::object(updated), exclusive=false)
        match result {
          Written(answer) => answer
          RevisionConflict =>
            { "status": "conflict", "journal": Json::string(journal_path) }
          SavedInconsistent => @failure.fail(SAVED_INCONSISTENT)
        }
      }
      _ => @failure.fail("invalid report patch journal")
    }
  })
}

///|
fn report_patch_retry_allowed(
  old_input : Json,
  input : Json,
  baseline : Json,
  latest : Json,
  parent : Bool,
) -> Bool {
  guard old_input is Object(old_fields) &&
    input is Object(fields) &&
    @jsonio.field(old_input, "eventId") != @jsonio.field(input, "eventId") &&
    old_fields
    .keys()
    .all(key => key == "eventId" || fields.get(key) == old_fields.get(key)) &&
    fields
    .keys()
    .all(key => key == "eventId" || fields.get(key) == old_fields.get(key)) &&
    @jsonio.field(baseline, "workerThreadId") ==
    @jsonio.field(latest, "workerThreadId") else {
    return false
  }
  let other = if parent { "workerPayload" } else { "parentPayload" }
  if @jsonio.field(baseline, other) != @jsonio.field(latest, other) {
    return false
  }
  let selected = if parent { "parentPayload" } else { "workerPayload" }
  let old = @jsonio.field(baseline, selected)
  let current = @jsonio.field(latest, selected)
  if old is Null || current is Null {
    return old == current
  }
  guard @jsonio.field(input, "changes") is Object(changes) else { return false }
  if parent ||
    changes.length() != 1 ||
    !changes.contains("progress") ||
    @jsonio.field(input, "handoff") is True {
    return old == current
  }
  let required = [
    "progress", "blocker", "nextActor", "claimed", "complete", "questions", "pullRequests",
    "heads", "researchResult", "implementation", "workerFinished",
  ]
  required.all(key => @jsonio.field(old, key) == @jsonio.field(current, key)) &&
  changes
  .keys()
  .all(key => @jsonio.field(old, key) == @jsonio.field(current, key))
}
