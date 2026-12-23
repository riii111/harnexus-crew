///|
pub async fn work_reports(
  parent : String?,
  generation : String?,
  task : String?,
  selection : String?,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let run : Query = (argv, payload) => run_command(env, argv, payload, which~)
  work_reports_in(
    parent,
    generation,
    task,
    selection,
    run,
    (p, g) => @status.autonomy_state_command(env, p, g, which~),
    () => @status.state_command(env),
    input => review_status(input, env, which~),
    load_reports=(p, g) => {
      if report_protocol(env, which~) == 0 {
        None
      } else {
        let response = run(
          ["harnexus", "autonomy", "report-list"],
          Some({
            "parentThreadId": Json::string(p),
            "generation": Json::string(g),
          }),
        )
        guard response is { "records": Array(records), .. } else {
          @failure.fail("saved reports unavailable")
        }
        Some(records)
      }
    },
  )
}

///|
async fn work_reports_in(
  parent : String?,
  generation : String?,
  task : String?,
  selection : String?,
  run : Query,
  read_sessions : async (String, String) -> Json raise @failure.TaskFailed,
  read_states : () -> Json raise @failure.TaskFailed,
  read_review : async (ReviewStatusInput) -> Json raise @failure.TaskFailed,
  load_reports~ : async (String, String) -> Array[Json]? raise @failure.TaskFailed = (
    _,
    _,
  ) => None,
) -> Json raise @failure.TaskFailed {
  guard parent is Some(parent) && generation is Some(generation) else {
    let registrations = run(["harnexus", "autonomy", "list"], None)
    guard registrations is Array(parents) &&
      parents.all(p => {
        p
        is {
          "threadId": String(id),
          "generation": String(g),
          "active": True,
          ..
        } &&
        !id.is_empty() &&
        !g.is_empty()
      }) else {
      @failure.fail("autonomy list unavailable")
    }
    let sorted = parents.copy()

    sorted.sort_by((a, b) => {
      String::lexical_compare(
        @jsonio.as_text(@jsonio.field(a, "threadId")),
        @jsonio.as_text(@jsonio.field(b, "threadId")),
      )
    })

    return {
      "parents": Json::array(sorted),
      "scope": "active",
      "tasks": "not_collected",
    }
  }

  let registration = run(["harnexus", "autonomy", "status", parent], None)
  guard registration
    is {
      "threadId": String(id),
      "generation": String(g),
      "active": True
      | False,
      ..
    } &&
    id == parent &&
    g == generation &&
    !id.is_empty() &&
    !g.is_empty() else {
    @failure.fail("parent or generation unavailable or changed")
  }

  let repos = match @jsonio.field(registration, "repositories") {
    Array(items) if items.all(i => i is String(_)) => items.map(@jsonio.as_text)
    _ => @failure.fail("authorized repositories unavailable")
  }

  let state = read_sessions(parent, generation)
  guard state
    is {
      "parentThreadId": String(actual_parent),
      "autonomyGeneration": String(actual_generation),
      "sessions": Array(sessions),
      ..
    } &&
    actual_parent == parent &&
    actual_generation == generation else {
    @failure.fail("crew sessions unavailable")
  }
  let raw = read_states()
  let stored = load_reports(parent, generation)
  let stored_by_task : Map[String, Json] = Map([])
  let stored_ids : Set[String] = Set([])

  if stored is Some(records) {
    for record in records {
      if task is Some(wanted) &&
        @jsonio.field(record, "taskId") is String(actual) &&
        wanted != actual {
        continue
      }

      guard record
        is {
          "taskId": String(id),
          "workerThreadId": worker,
          "revision": Number(revision, ..),
          "updatedAt": String(at),
          "parentPayload": parent_payload,
          "workerPayload": worker_payload,
          ..
        } &&
        !id.trim().is_empty() &&
        revision > 0 &&
        revision <= 2147483647 &&
        revision.to_int().to_double() == revision &&
        @timestamp.parse(at) is Some(_) &&
        (worker is Null || (worker is String(w) && !w.trim().is_empty())) &&
        report_parent_payload(parent_payload, repos, worker is Null) &&
        (
          worker_payload is Null ||
          (worker is String(_) && report_progress_fields(worker_payload, repos))
        ) &&
        !stored_ids.contains(id) else {
        @failure.fail("invalid or ambiguous saved report")
      }
      stored_ids.add(id)

      if task is None || task == Some(id) {
        stored_by_task[id] = record
      }
    }
  }

  let tasks : Array[Json] = []
  let groups : Map[String, Array[Json]] = Map([])
  let pr_observations : Map[String, Json] = Map([])

  for session in sessions {
    if @jsonio.field(session, "kind") != Json::string("launch") {
      continue
    }

    guard @jsonio.field(session, "taskId") is String(id) &&
      !id.trim().is_empty() else {
      @failure.fail("launch task identity unavailable")
    }

    if task is Some(wanted) && wanted != id {
      continue
    }

    if groups.get(id) is Some(group) {
      group.push(session)
    } else {
      groups[id] = [session]
    }
  }

  for id, record in stored_by_task {
    if !groups.contains(id) {
      if !(@jsonio.field(record, "workerThreadId") is Null) {
        @failure.fail("saved report worker launch unavailable")
      }

      if task is None || task == Some(id) {
        groups[id] = []
      }
    }
  }

  let ids = groups.keys().collect()
  ids.sort()

  for id in ids {
    let group = groups[id]

    group.sort_by((a, b) => {
      String::lexical_compare(
        @jsonio.as_text(@jsonio.field(a, "statePath")),
        @jsonio.as_text(@jsonio.field(b, "statePath")),
      )
    })

    let prs : Array[Json] = []
    let reviewed : Array[Json] = []
    let urls : Set[String] = Set([])
    let workers : Set[String] = Set([])
    let permissions : Array[Json] = []
    let mut title = id
    let mut refused = false
    let saved_report = stored_by_task.get(id).unwrap_or(Json::null())

    for session in group {
      let path = @jsonio.as_text(@jsonio.field(session, "statePath"))
      let pending_path = @jsonio.as_text(@jsonio.field(session, "pendingPath"))
      let saved = @jsonio.field(raw, path)
      let pending = @jsonio.field(raw, pending_path)
      let record = if pending is Object(_) {
        pending
      } else if saved is Object(_) {
        saved
      } else if @jsonio.field(session, "pending") ==
        Json::string("refusal_archived") &&
        path.has_suffix("/state.json") {
        refused = true
        let history_path = path[:path.length() - "/state.json".length()].to_owned() +
          "/history.json"

        match @jsonio.field(raw, history_path) {
          Array(entries) if entries.length() > 0 =>
            entries[entries.length() - 1]
          _ => Json::null()
        }
      } else {
        Json::null()
      }

      guard @jsonio.field(record, "parentThreadId") == Json::string(parent) &&
        @jsonio.field(record, "autonomyGeneration") == Json::string(generation) &&
        @jsonio.field(@jsonio.field(record, "request"), "taskId") ==
        Json::string(id) else {
        @failure.fail("launch record changed or unavailable")
      }
      let request = @jsonio.field(record, "request")
      let worker = @jsonio.field(session, "threadId")
      if worker is String(w) && !w.is_empty() {
        if workers.contains(w) {
          @failure.fail("ambiguous worker identity")
        }

        workers.add(w)
      }

      if group.length() == 1 &&
        @jsonio.field(request, "displayName") is String(name) &&
        !name.trim().is_empty() {
        title = name
      }

      permissions.push(@jsonio.field(request, "completionTarget"))

      if !(saved_report is Null) &&
        (
          !(@jsonio.field(session, "pending") is Null) ||
          !(@jsonio.field(session, "autonomyBound") is True) ||
          !(@jsonio.field(session, "recordConflict") is False) ||
          !report_target_allowed(
            @jsonio.field(
              @jsonio.field(saved_report, "parentPayload"),
              "target",
            ),
            request,
          )
        ) {
        @failure.fail("saved report contradicts worker launch")
      }

      let reviews = sessions.copy()

      reviews.sort_by((a, b) => {
        String::lexical_compare(
          @jsonio.as_text(@jsonio.field(a, "prUrl")),
          @jsonio.as_text(@jsonio.field(b, "prUrl")),
        )
      })

      for review in reviews {
        if @jsonio.field(review, "kind") != Json::string("review") ||
          @jsonio.field(review, "taskId") != Json::string(id) ||
          @jsonio.field(review, "workerThreadId") != worker {
          continue
        }

        if @jsonio.field(review, "prUrl") is String(original_url) &&
          !urls.contains(original_url.to_lower()) &&
          @pull_request.authorized_url(original_url, repos) {
          let url = original_url.to_lower()
          urls.add(url)

          let observation = match pr_observations.get(url) {
            Some(observed) => observed
            None => {
              let observed = @pull_request.report_observation(run, url, repos) catch {
                _ => Json::null()
              }
              pr_observations[url] = observed
              observed
            }
          }

          let facts = @jsonio.field(observation, "pr")
          prs.push({
            "url": Json::string(url),
            "snapshot": report_pr_snapshot(observation),
          })
          let review_workers : Set[String] = Set([])

          for candidate in sessions {
            if @jsonio.field(candidate, "kind") == Json::string("review") &&
              @jsonio.field(candidate, "taskId") == Json::string(id) &&
              @jsonio.as_text(@jsonio.field(candidate, "prUrl")).to_lower() ==
              url &&
              @jsonio.field(candidate, "workerThreadId") is String(author) {
              review_workers.add(author)
            }
          }

          if review_workers.length() == 1 &&
            worker is String(w) &&
            @jsonio.field(facts, "head") is String(head) &&
            commit_id(Json::string(head)) {
            let assessment = read_review({
              task: id,
              raw_id: true,
              worker: w,
              head,
              pr: Some(original_url),
            }) catch {
              _ => Json::null()
            }
            reviewed.push({
              "url": Json::string(url),
              "observation": observation,
              "review": assessment,
            })
          } else {
            reviewed.push({
              "url": Json::string(url),
              "observation": observation,
              "review": null,
            })
          }
        }
      }
    }

    if !(saved_report is Null) {
      let worker = @jsonio.field(saved_report, "workerThreadId")
      if (worker is Null && !group.is_empty()) ||
        (worker is String(w) && (group.length() != 1 || !workers.contains(w))) {
        @failure.fail("saved report worker does not match launch")
      }
    }

    let parent_payload = @jsonio.field(saved_report, "parentPayload")

    let progress_payload = if @jsonio.field(saved_report, "workerThreadId")
      is Null {
      @jsonio.field(parent_payload, "selfReport")
    } else {
      @jsonio.field(saved_report, "workerPayload")
    }

    if @jsonio.field(parent_payload, "title") is String(saved_title) {
      title = saved_title
    }

    if @jsonio.field(progress_payload, "pullRequests") is Array(claimed_prs) {
      for item in claimed_prs {
        let url = @jsonio.as_text(item).to_lower()
        if !urls.contains(url) {
          urls.add(url)

          let observation = match pr_observations.get(url) {
            Some(observed) => observed
            None => {
              let observed = @pull_request.report_observation(run, url, repos) catch {
                _ => Json::null()
              }
              pr_observations[url] = observed
              observed
            }
          }

          prs.push({
            "url": Json::string(url),
            "snapshot": report_pr_snapshot(observation),
          })
          reviewed.push({
            "url": Json::string(url),
            "observation": observation,
            "review": null,
          })
        }
      }
    }

    let mut goal_observations = reviewed

    if @jsonio.field(parent_payload, "target") == Json::string("implementation") &&
      @jsonio.field(parent_payload, "implementationTarget")
      is { "pr": String(url), "head": String(head), .. } &&
      commit_id(Json::string(head)) {
      let fixed_checks = run(
        [
          "gh-loupe", "pr", "checks", url, "--required", "--wait", "--head", head,
          "--wait-timeout", "5",
        ],
        None,
      ) catch {
        _ => Json::null()
      }

      goal_observations = reviewed.map(item => {
        if @jsonio.as_text(@jsonio.field(item, "url")).to_lower() ==
          url.to_lower() &&
          item is Object(fields) {
          let copy = fields.copy()
          copy["fixedChecks"] = fixed_checks
          Json::object(copy)
        } else {
          item
        }
      })
    }

    let assessment = report_goal_assessment(
      parent_payload,
      progress_payload,
      @jsonio.field(saved_report, "workerThreadId"),
      goal_observations,
    )

    tasks.push({
      "identity": {
        "parentThreadId": Json::string(parent),
        "generation": Json::string(generation),
        "taskId": Json::string(id),
      },
      "title": Json::string(title),
      "group": Json::string(parent),
      "goal": report_value(parent_payload, "goal", "不明"),
      "progress": report_value(progress_payload, "progress", "不明"),
      "artifacts": report_value(progress_payload, "artifacts", []),
      "validation": report_value(progress_payload, "validation", []),
      "researchResult": @jsonio.field(progress_payload, "researchResult"),
      "blocker": if !(progress_payload is Null) {
        @jsonio.field(progress_payload, "blocker")
      } else if refused {
        "起動拒否の履歴あり。完了申告と根拠は未記録"
      } else {
        "完了申告と根拠は未記録"
      },
      "nextActor": report_value(progress_payload, "nextActor", "unknown"),
      "updatedAt": @jsonio.field(saved_report, "updatedAt"),
      "completion": {
        "target": report_value(parent_payload, "target", "unknown"),
        "claimed": report_value(progress_payload, "claimed", "不明"),
        "verified": @jsonio.field(assessment, "verified"),
        "reason": @jsonio.field(assessment, "reason"),
        "evidence": @jsonio.field(assessment, "evidence"),
      },
      "permittedTargets": Json::array(permissions),
      "questions": report_value(progress_payload, "questions", []),
      "pullRequests": Json::array(prs),
      "coverage": {
        "parentTasks": "unknown",
        "claims": if progress_payload is Null {
          "unavailable"
        } else {
          "reported"
        },
        "questions": if progress_payload is Null {
          "unavailable"
        } else {
          "reported"
        },
        "pullRequests": "incomplete",
      },
      "observations": Json::array(goal_observations),
    })
  }

  if task is Some(_) && tasks.is_empty() {
    @failure.fail(
      "task could not be found in available report and launch records",
    )
  }

  let (selected, unmatched) = report_selection(selection, tasks)

  let shown_tasks = if selection is Some(_) {
    tasks.filter(t => selected.any(id => id == @jsonio.field(t, "identity")))
  } else {
    tasks
  }

  let final_sessions = read_sessions(parent, generation)
  let final_raw = read_states()
  if report_scoped_snapshot(final_sessions, final_raw, task) !=
    report_scoped_snapshot(state, raw, task) {
    @failure.fail("crew sessions changed during collection")
  }

  if report_selected_records(load_reports(parent, generation), task) !=
    report_selected_records(stored, task) {
    @failure.fail("saved reports changed during collection")
  }

  let final_registration = run(["harnexus", "autonomy", "status", parent], None)
  if final_registration != registration {
    @failure.fail("parent or generation changed during collection")
  }

  {
    "version": 1,
    "tasks": Json::array(shown_tasks),
    "legacyMappings": [],
    "coverage": {
      "parentTasks": "unknown",
      "legacyUnmatched": Json::array(unmatched),
    },
  }
}

///|
fn report_pr_snapshot(observation : Json) -> Json {
  let facts = @jsonio.field(observation, "pr")
  let snapshot : Map[String, Json] = Map([])

  for key in ["state", "head", "base"] {
    if @jsonio.field(facts, key) is String(value) {
      snapshot[key] = Json::string(value)
    }
  }

  if @jsonio.field(facts, "mergeState") is String(value) {
    snapshot["merge"] = Json::string(value)
  }

  let draft = @jsonio.field(facts, "draft")
  if draft is (True | False) {
    snapshot["draft"] = draft
  }

  if @jsonio.field(facts, "checks")
    is {
      "required": Number(required, ..),
      "failed": Number(failed, ..),
      "pending": Number(pending, ..),
      ..
    } {
    snapshot["ci"] = Json::string(
      if failed > 0 {
        "CI失敗"
      } else if pending > 0 {
        "CI待ち"
      } else if required > 0 {
        "CI成功"
      } else {
        "CI不明"
      },
    )
  }

  Json::object(snapshot)
}

///|
fn report_selected_records(
  records : Array[Json]?,
  task : String?,
) -> Array[Json]? {
  match (records, task) {
    (Some(items), Some(wanted)) =>
      Some(
        items.filter(item => {
          @jsonio.field(item, "taskId") == Json::string(wanted)
        }),
      )
    _ => records
  }
}

///|
fn report_selection(
  path : String?,
  tasks : Array[Json],
) -> (Array[Json], Array[Json]) raise @failure.TaskFailed {
  let selected : Array[Json] = []
  let unmatched : Array[Json] = []
  guard path is Some(path) else { return (selected, unmatched) }
  let selection = @store.read_regular_json(path)
  guard selection
    is { "reportThread": String(thread), "items": Array(items), .. } &&
    !thread.trim().is_empty() else {
    @failure.fail("invalid legacy selection")
  }
  let seen : Set[String] = Set([])
  let targets : Set[String] = Set([])

  for item in items {
    guard item is { "item": String(key), .. } &&
      !key.trim().is_empty() &&
      !seen.contains(key) else {
      @failure.fail("invalid or duplicate legacy item")
    }
    seen.add(key)
    let identity = @jsonio.field(item, "identity")
    if !(identity is Null) {
      let identity_key = identity.stringify()
      guard tasks.any(t => @jsonio.field(t, "identity") == identity) &&
        !targets.contains(identity_key) else {
        @failure.fail("legacy identity missing or ambiguous")
      }
      targets.add(identity_key)
      selected.push(identity)
    }

    unmatched.push({
      "reportThread": Json::string(thread),
      "item": Json::string(key),
      "identity": identity,
    })
  }

  (selected, unmatched)
}
