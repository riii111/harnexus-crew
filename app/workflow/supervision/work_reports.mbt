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
) -> Json raise @failure.TaskFailed {
  let registrations = run(["harnexus", "autonomy", "list"], None)
  guard registrations is Array(parents) &&
    parents.all(p => {
      p
      is { "threadId": String(id), "generation": String(g), "active": True, .. } &&
      !id.is_empty() &&
      !g.is_empty()
    }) else {
    @failure.fail("autonomy list unavailable")
  }
  guard parent is Some(parent) && generation is Some(generation) else {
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

  guard parents.filter(p => {
      @jsonio.field(p, "threadId") == Json::string(parent) &&
      @jsonio.field(p, "generation") == Json::string(generation)
    })
    is [registration] else {
    @failure.fail("parent or generation is not active")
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

        if @jsonio.field(review, "prUrl") is String(url) &&
          !urls.contains(url) &&
          @pull_request.authorized_url(url, repos) {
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
          let snapshot : Map[String, Json] = Map([])

          if @jsonio.field(facts, "state") is String(s) {
            snapshot["state"] = Json::string(s)
          }

          if @jsonio.field(facts, "head") is String(h) {
            snapshot["head"] = Json::string(h)
          }

          if @jsonio.field(facts, "base") is String(base) {
            snapshot["base"] = Json::string(base)
          }

          if @jsonio.field(facts, "mergeState") is String(merge) {
            snapshot["merge"] = Json::string(merge)
          }

          let draft = @jsonio.field(facts, "draft")
          if draft is (True | False) {
            snapshot["draft"] = draft
          }

          let checks = @jsonio.field(facts, "checks")
          if checks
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

          prs.push({
            "url": Json::string(url),
            "snapshot": Json::object(snapshot),
          })
          let review_workers : Set[String] = Set([])

          for candidate in sessions {
            if @jsonio.field(candidate, "kind") == Json::string("review") &&
              @jsonio.field(candidate, "taskId") == Json::string(id) &&
              @jsonio.field(candidate, "prUrl") == Json::string(url) &&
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
              pr: Some(url),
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

    tasks.push({
      "identity": {
        "parentThreadId": Json::string(parent),
        "generation": Json::string(generation),
        "taskId": Json::string(id),
      },
      "title": Json::string(title),
      "group": Json::string(parent),
      "goal": "不明",
      "progress": "不明",
      "artifacts": [],
      "validation": [],
      "blocker": if refused {
        "起動拒否の履歴あり。完了申告と根拠は未記録"
      } else {
        "完了申告と根拠は未記録"
      },
      "nextActor": "unknown",
      "updatedAt": null,
      "completion": {
        "target": "unknown",
        "claimed": "不明",
        "verified": false,
      },
      "permittedTargets": Json::array(permissions),
      "questions": [],
      "pullRequests": Json::array(prs),
      "coverage": {
        "parentTasks": "unknown",
        "claims": "unavailable",
        "questions": "unavailable",
        "pullRequests": "incomplete",
      },
      "observations": Json::array(reviewed),
    })
  }

  if task is Some(_) && tasks.is_empty() {
    @failure.fail(
      "task not found in launch records; parent-only tasks are not recorded",
    )
  }

  let (selected, unmatched) = report_selection(selection, tasks)

  let shown_tasks = if selection is Some(_) {
    tasks.filter(t => selected.any(id => id == @jsonio.field(t, "identity")))
  } else {
    tasks
  }

  if read_sessions(parent, generation) != state {
    @failure.fail("crew sessions changed during collection")
  }

  let final_list = run(["harnexus", "autonomy", "list"], None)
  if !(final_list is Array(current) && current.contains(registration)) {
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
