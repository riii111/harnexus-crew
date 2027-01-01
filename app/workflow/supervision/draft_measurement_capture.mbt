///|
pub async fn observe_draft_worker(
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Unit {
  guard env.get_nonempty("CODEX_THREAD_ID") is Some(worker) &&
    !worker.trim().is_empty() else {
    return
  }
  let run : Query = (argv, payload) => {
    measurement_command(env, argv, payload, which~)
  }
  @async.with_timeout(5000, () => observe_draft_worker_in(env, worker, run)) catch {
    _ => ()
  }
}

///|
async fn measurement_command(
  env : @environment.Env,
  argv : Array[String],
  payload : Json?,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let (program, args) = match argv {
    ["harnexus-crew", "watch", "--status"] => {
      let binary = match env.get_nonempty("HARNEXUS_CREW_PR_WAKE") {
        Some(path) if @path.is_absolute(path) => Some(path)
        Some(_) => None
        None => which("pr-wake")
      }
      (binary, ["watch", "status", "--json"])
    }
    ["harnexus", .. rest] => (which("harnexus"), rest.to_owned())
    ["gh", .. rest] => (which("gh"), rest.to_owned())
    _ => @failure.fail("unsupported measurement query")
  }
  guard program is Some(binary) else {
    @failure.fail("measurement source unavailable")
  }
  let result = @process.run_process(
    binary,
    args[:],
    payload.map(fn(value) { value.stringify() }).unwrap_or(""),
    cwd=".",
    env=env.to_map(),
    timeout_ms=5000,
    kill_grace_ms=0,
  ) catch {
    _ => @failure.fail("measurement source unavailable")
  }
  guard result.ended is Exit && result.status == 0 else {
    @failure.fail("measurement source unavailable")
  }
  @jsonio.parse(result.stdout, preserve_number_repr=true) catch {
    _ => @failure.fail("measurement source unavailable")
  }
}

///|
async fn observe_draft_worker_in(
  env : @environment.Env,
  worker : String,
  run : Query,
) -> Unit raise @failure.TaskFailed {
  let own : Array[Json] = []
  for record in @status.launch_states(env) {
    if @jsonio.field(record, "threadId") == Json::string(worker) &&
      @jsonio.field(record, "draftMeasurementVersion") == Json::number(2) {
      own.push(record)
    }
  }
  guard own
    is [
      {
        "parentThreadId": String(parent),
        "autonomyGeneration": String(generation),
        "request": { "taskId": String(task), .. },
        "draftMeasurementStartedAt": Number(start, ..),
        ..
      },
    ] &&
    start > 0 else {
    return
  }
  let sessions = @status.autonomy_state_in(env, parent, generation, _ => None)
  guard @jsonio.field(sessions, "sessions") is Array(items) else { return }
  let launches = items.filter(s => {
    s is { "kind": "launch", "taskId": String(t), "autonomyBound": True, .. } &&
    t == task
  })
  guard launches
    is [{ "threadId": String(w), "pending": Null, "recordConflict": False, .. }] &&
    w == worker else {
    return
  }
  if !items.any(item => {
      item
      is {
        "kind": "review",
        "taskId": String(t),
        "workerThreadId": String(w),
        "head": String(head),
        "pending": Null,
        "autonomyBound": True,
        "recordConflict": False,
        ..
      } &&
      t == task &&
      w == worker &&
      commit_id(Json::string(head))
    }) {
    return
  }
  let registration = run(["harnexus", "autonomy", "status", parent], None)
  guard registration
    is {
      "active": True,
      "threadId": String(p),
      "generation": String(g),
      "repositories": Array(repos),
      ..
    } &&
    p == parent &&
    g == generation &&
    repos.all(r => r is String(_)) else {
    return
  }
  let watches = run(["harnexus-crew", "watch", "--status"], None)
  guard watches is { "prs": Array(entries), .. } &&
    entries.all(e => {
      e is { "pr": String(_), "worker": String(_), "status": String(_), .. }
    }) else {
    return
  }
  let eligible = entries.filter(entry => {
    entry
    is {
      "pr": String(url),
      "worker": String(w),
      "status": String("watching" | "draft"),
      "handingOver": False,
      ..
    } &&
    w == worker &&
    @pull_request.authorized_url(url, repos.map(@jsonio.as_text)) &&
    entries
    .filter(e => {
      @jsonio.as_text(@jsonio.field(e, "pr")).to_lower() == url.to_lower()
    })
    .length() ==
    1
  })
  if eligible.is_empty() {
    return
  }
  let (_, raw) = @status.report_launches(env, parent, generation, task)
  for entry in eligible {
    guard entry is { "pr": String(url), .. } else { continue }
    let heads : Set[String] = Set([])
    for item in items {
      if item
        is {
          "kind": "review",
          "taskId": String(t),
          "workerThreadId": String(whose),
          "head": String(head),
          "pending": Null,
          "autonomyBound": True,
          "recordConflict": False,
          ..
        } &&
        t == task &&
        whose == worker &&
        commit_id(Json::string(head)) &&
        (
          @jsonio.field(item, "prUrl") is Null ||
          (
            @jsonio.field(item, "prUrl") is String(pr) &&
            pr.to_lower() == url.to_lower()
          )
        ) {
        heads.add(head)
      }
    }
    guard heads.to_array() is [head] &&
      candidate_review_problem(items, task, worker, url, head).is_empty() else {
      continue
    }
    observe_draft_pr(
      env, run, parent, generation, task, worker, url, head, start, registration,
      sessions, raw, watches, launches,
    )
  }
}

///|
async fn observe_draft_pr(
  env : @environment.Env,
  run : Query,
  parent : String,
  generation : String,
  task : String,
  worker : String,
  url : String,
  head : String,
  start : Double,
  registration : Json,
  sessions : Json,
  raw : Json,
  watches : Json,
  launches : Array[Json],
) -> Unit raise @failure.TaskFailed {
  let operation_started = @env.now().to_double()
  let directory = measurement_directory(env, parent, generation, task)
  let key = @store.sha256_hex(url.to_lower() + "\n" + head)
  let probe_path = "\{directory}/probe-\{key}.json"
  let launch_snapshot = report_session_snapshot(sessions, raw, task)
  @store.with_lock(
    directory,
    "probe-\{key}",
    () => {
      if !(@store.read_json_or_null(probe_path) is Null) {
        return
      }
      let probe : Json = {
        "parent": Json::string(parent),
        "generation": Json::string(generation),
        "task": Json::string(task),
        "worker": Json::string(worker),
        "elapsedMs": null,
      }
      @store.save_json(probe_path, probe, exclusive=true)
      let before_query = run(
        ["harnexus", "autonomy", "report-list"],
        Some({
          "parentThreadId": Json::string(parent),
          "generation": Json::string(generation),
        }),
      ) catch {
        _ => Json::null()
      }
      let before_records = match @jsonio.field(before_query, "records") {
        Array(records) =>
          records.filter(r => @jsonio.field(r, "taskId") == Json::string(task))
        _ => []
      }
      let selection_before = match before_records {
        [
          {
            "workerThreadId": String(w),
            "revision": Number(r, ..),
            "parentPayload": { "expectedPullRequests": Array(selected), .. },
            ..
          },
        ] if w == worker && r > 0 && !selected.is_empty() => Json::number(r)
        _ => Json::null()
      }
      let started = @env.now().to_double()
      let fields = "url,state,isDraft,author,createdAt,headRefName,baseRefName,headRefOid,headRepository,headRepositoryOwner"
      let details = run(["gh", "pr", "view", url, "--json", fields], None) catch {
        _ => Json::null()
      }
      let elapsed = @env.now().to_double() - started
      @store.save_json(
        probe_path,
        {
          "parent": Json::string(parent),
          "generation": Json::string(generation),
          "task": Json::string(task),
          "worker": Json::string(worker),
          "elapsedMs": Json::number(if elapsed >= 0 { elapsed } else { 0 }),
        },
        exclusive=false,
      ) catch {
        _ => ()
      }
      let after_watches = run(["harnexus-crew", "watch", "--status"], None) catch {
        _ => Json::null()
      }
      let after_sessions = @status.autonomy_state_in(env, parent, generation, _ => {
        None
      }) catch {
        _ => Json::null()
      }
      let launch_unchanged = (fn() -> Bool raise @failure.TaskFailed {
        let (current, records) = @status.report_launches(
          env, parent, generation, task,
        )
        report_session_snapshot(current, records, task) == launch_snapshot
      })() catch {
        _ => false
      }
      let sources_stable = !(after_watches is Null) &&
        launch_unchanged &&
        candidate_watch_snapshot(watches, sessions, Some(task)) ==
        candidate_watch_snapshot(after_watches, after_sessions, Some(task)) &&
        @jsonio.field(after_sessions, "sessions") is Array(final_items) &&
        candidate_review_problem(final_items, task, worker, url, head).is_empty()
      let listed = run(
        ["harnexus", "autonomy", "report-list"],
        Some({
          "parentThreadId": Json::string(parent),
          "generation": Json::string(generation),
        }),
      ) catch {
        _ => Json::null()
      }
      let final_registration = run(
        ["harnexus", "autonomy", "status", parent],
        None,
      ) catch {
        _ => Json::null()
      }
      let sources_stable = sources_stable && final_registration == registration
      let reason = draft_observation_problem(
        details, url, head, start, sources_stable,
      )
      let found = match @jsonio.field(listed, "records") {
        Array(records) =>
          Some(
            records.filter(r => @jsonio.field(r, "taskId") == Json::string(task)),
          )
        _ => None
      }
      let (revision, before) = match found {
        Some([]) => (0.0, true)
        Some(
          [
            {
              "workerThreadId": String(w),
              "revision": Number(r, ..),
              "parentPayload": parent_payload,
              ..
            },
          ]
        ) if w == worker && r > 0 =>
          (r, @jsonio.field(parent_payload, "expectedPullRequests") is [])
        _ => (0.0, false)
      }
      let permission = if @jsonio.field(
          @jsonio.field(
            @jsonio.field(
              raw,
              @jsonio.as_text(@jsonio.field(launches[0], "statePath")),
            ),
            "request",
          ),
          "draftCandidate",
        )
        is Object(_) {
        if reason.is_empty() && sessions is { "sessions": Array(items), .. } {
          let checked = draft_candidates(
            (argv, _) => {
              if argv is ["gh", "pr", "view", requested, ..] &&
                requested.to_lower() == url.to_lower() {
                details
              } else {
                Json::null()
              }
            },
            registration,
            task,
            launches,
            items,
            raw,
            watches,
            { "expectedPullRequests": [] },
          )
          if checked
            is { "status": "unique", "candidates": Array(candidates), .. } &&
            candidates.any(c => {
              c is { "url": String(pr), "status": "candidate", .. } &&
              pr.to_lower() == url.to_lower()
            }) {
            "verified"
          } else {
            "unverified"
          }
        } else {
          "unverified"
        }
      } else {
        "absent"
      }
      let candidate : Json = {
        "parent": Json::string(parent),
        "generation": Json::string(generation),
        "task": Json::string(task),
        "worker": Json::string(worker),
        "revision": Json::number(revision),
        "url": Json::string(url.to_lower()),
        "head": Json::string(head),
        "status": if reason.is_empty() {
          "observed"
        } else {
          "unconfirmed"
        },
        "reason": Json::string(reason),
        "orderProven": Json::boolean(before && sources_stable),
        "selectionBeforeRevision": selection_before,
        "permission": Json::string(permission),
      }
      @store.save_json(
        "\{directory}/candidate-\{key}.json",
        candidate,
        exclusive=true,
      ) catch {
        _ => ()
      }
      let total = @env.now().to_double() - operation_started
      @store.save_json(
        probe_path,
        {
          "parent": Json::string(parent),
          "generation": Json::string(generation),
          "task": Json::string(task),
          "worker": Json::string(worker),
          "elapsedMs": Json::number(if elapsed >= 0 { elapsed } else { 0 }),
          "observationMs": Json::number(if total >= 0 { total } else { 0 }),
        },
        exclusive=false,
      ) catch {
        _ => ()
      }
    },
    wait_ms=0,
  )
}

///|
fn draft_observation_problem(
  details : Json,
  url : String,
  head : String,
  start : Double,
  stable : Bool,
) -> String {
  if !stable {
    return "sources_changed"
  }
  guard details
    is {
      "url": String(actual),
      "state": String(state),
      "isDraft": True
      | False as draft,
      "createdAt": String(created),
      "headRefOid": String(sha),
      ..
    } &&
    @timestamp.parse(created) is Some(at) else {
    return "pr_details_unavailable"
  }
  if actual.to_lower() != url.to_lower() ||
    state != "OPEN" ||
    !(draft is True) ||
    sha != head {
    return "pr_changed_or_not_draft"
  }
  if (at + 1) * 1000 <= start {
    return "created_before_launch"
  }
  if at * 1000 <= start {
    return "creation_time_precision"
  }
  ""
}
