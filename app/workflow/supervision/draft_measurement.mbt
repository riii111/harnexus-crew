///|
fn measurement_directory(
  env : @environment.Env,
  parent : String,
  generation : String,
  task : String,
) -> String {
  @store.state_directory(
    env.state_root(),
    "draft-measurements",
    "\{parent}\n\{generation}\n\{task}",
  )
}

///|
fn record_draft_measurement(
  input : Json,
  answer : Json,
  caller : String,
  env : @environment.Env,
) -> Unit raise @failure.TaskFailed {
  let started = @env.now().to_double()
  guard input
    is {
      "parentThreadId": String(parent),
      "generation": String(generation),
      "taskId": String(task),
      "workerThreadId": String(worker),
      "payload": payload,
      ..
    } &&
    answer is { "revision": Number(revision, ..), .. } &&
    revision > 0 &&
    revision.to_int().to_double() == revision else {
    return
  }
  let (launches, raw) = @status.report_launches(env, parent, generation, task)
  guard @jsonio.field(launches, "sessions") is [launch] &&
    launch
    is {
      "threadId": String(w),
      "pending": Null,
      "autonomyBound": True,
      "recordConflict": False,
      "statePath": String(state_path),
      ..
    } &&
    w == worker &&
    @jsonio.field(@jsonio.field(raw, state_path), "draftMeasurementVersion") ==
    Json::number(1) else {
    return
  }
  let directory = measurement_directory(env, parent, generation, task)
  let event : Json = {
    "parent": Json::string(parent),
    "generation": Json::string(generation),
    "task": Json::string(task),
    "worker": Json::string(worker),
    "revision": Json::number(revision),
    "role": if caller == parent {
      "parent"
    } else {
      "worker"
    },
    "selection": if caller == parent {
      @jsonio.field(payload, "expectedPullRequests")
    } else {
      Json::null()
    },
    "target": if caller == parent {
      @jsonio.field(payload, "target")
    } else {
      Json::null()
    },
  }
  let path = "\{directory}/revision-\{revision.to_int()}.json"
  let previous = @store.read_json_or_null(path)
  if previous is Null {
    @store.save_json(path, event, exclusive=true) catch {
      _ => ()
    }
  } else if previous != event {
    @store.save_json(
      "\{directory}/conflict-\{revision.to_int()}.json",
      { "revision": Json::number(revision) },
      exclusive=true,
    ) catch {
      _ => ()
    }
  }
  let elapsed = @env.now().to_double() - started
  @store.save_json(
    "\{directory}/cost-\{revision.to_int()}.json",
    {
      "parent": Json::string(parent),
      "generation": Json::string(generation),
      "task": Json::string(task),
      "worker": Json::string(worker),
      "elapsedMs": Json::number(if elapsed >= 0 { elapsed } else { 0 }),
    },
    exclusive=true,
  ) catch {
    _ => ()
  }
}

///|
pub async fn draft_measurements(
  parent : String,
  generation : String,
  env : @environment.Env,
) -> Json raise @failure.TaskFailed {
  let sessions = @status.autonomy_state_in(env, parent, generation, _ => None)
  let raw = @status.state_command(env)
  guard @jsonio.field(sessions, "sessions") is Array(items) else {
    @failure.fail("launch records unavailable")
  }
  let launches = items.filter(s => {
    @jsonio.field(s, "kind") == Json::string("launch")
  })
  let tasks : Array[Json] = []
  let seen : Set[String] = Set([])
  let mut write_samples = 0.0
  let mut write_ms = 0.0
  let mut observations = 0.0
  for launch in launches {
    guard launch
      is {
        "taskId": String(task),
        "threadId": String(worker),
        "statePath": String(path),
        ..
      } else {
      continue
    }
    let record = @jsonio.field(raw, path)
    if @jsonio.field(record, "draftMeasurementVersion") != Json::number(1) {
      continue
    }
    if seen.contains(task) {
      continue
    }
    seen.add(task)
    let directory = measurement_directory(env, parent, generation, task)
    let names = @store.list_directory_if_exists(directory).unwrap_or([]) catch {
      _ => @failure.fail("measurement records unavailable")
    }
    let events : Array[Json] = []
    let candidates : Array[Json] = []
    let mut conflict = false
    for name in names {
      if name.has_prefix("conflict-") {
        conflict = true
        continue
      }
      if !(name.has_prefix("revision-") ||
        name.has_prefix("candidate-") ||
        name.has_prefix("cost-")) ||
        !name.has_suffix(".json") {
        continue
      }
      let value = @store.read_json_or_null("\{directory}/\{name}") catch {
        _ => Json::null()
      }
      if !(@jsonio.field(value, "parent") == Json::string(parent) &&
        @jsonio.field(value, "generation") == Json::string(generation) &&
        @jsonio.field(value, "task") == Json::string(task) &&
        @jsonio.field(value, "worker") == Json::string(worker)) {
        conflict = true
      } else if name.has_prefix("revision-") {
        events.push(value)
      } else if name.has_prefix("cost-") {
        if @jsonio.field(value, "elapsedMs") is Number(ms, ..) && ms >= 0 {
          write_samples += 1
          write_ms += ms
        }
      } else {
        candidates.push(value)
        observations += 1
      }
    }
    tasks.push(
      measurement_result(
        task,
        events,
        candidates,
        conflict ||
        launches
        .filter(s => @jsonio.field(s, "taskId") == Json::string(task))
        .length() !=
        1,
      ),
    )
  }
  let counts : Map[String, Json] = Map([])
  for
    key in [
      "match", "different", "unconfirmed", "unselected", "preauthorizedBefore", "noPermissionBefore",
      "permissionUnverifiedBefore", "afterOrUnknown", "notApplicable",
    ] {
    let count = tasks
      .filter(t => {
        if key is ("match" | "different" | "unconfirmed" | "unselected") {
          @jsonio.field(t, "comparison") == Json::string(key)
        } else {
          @jsonio.field(t, "timing") == Json::string(key)
        }
      })
      .length()
    counts[key] = Json::number(count.to_double())
  }
  let candidate_counts : Map[String, Json] = Map([])
  for key in ["unique", "multiple", "notObserved", "unavailable"] {
    candidate_counts[key] = Json::number(
      tasks
      .filter(t => @jsonio.field(t, "candidateStatus") == Json::string(key))
      .length()
      .to_double(),
    )
  }
  let selection_counts : Map[String, Json] = Map([])
  for key in ["observed", "notObserved", "ambiguous"] {
    selection_counts[key] = Json::number(
      tasks
      .filter(t => @jsonio.field(t, "selectionStatus") == Json::string(key))
      .length()
      .to_double(),
    )
  }
  let mut api_calls = 0.0
  let reasons : Map[String, Json] = Map([])
  for item in tasks {
    if @jsonio.field(item, "apiCalls") is Number(n, ..) {
      api_calls += n
    }
    if @jsonio.field(item, "reason") is String(reason) && !reason.is_empty() {
      let count = match reasons.get(reason) {
        Some(Number(n, ..)) => n
        _ => 0.0
      }
      reasons[reason] = Json::number(count + 1)
    }
  }
  let scan_dir = @store.state_directory(
    env.state_root(),
    "draft-measurement-scans",
    "\{parent}\n\{generation}",
  )
  let scan_names = @store.list_directory_if_exists(scan_dir).unwrap_or([]) catch {
    _ => @failure.fail("measurement costs unavailable")
  }
  let mut scan_samples = 0.0
  let mut scan_ms = 0.0
  let mut scan_reports = 0.0
  for name in scan_names {
    if !name.has_prefix("sample-") || !name.has_suffix(".json") {
      continue
    }
    let sample = @store.read_json_or_null("\{scan_dir}/\{name}") catch {
      _ => Json::null()
    }
    if sample
      is {
        "parent": String(p),
        "generation": String(g),
        "elapsedMs": Number(ms, ..),
        "reports": Number(n, ..),
        ..
      } &&
      p == parent &&
      g == generation &&
      ms >= 0 &&
      n >= 0 {
      scan_samples += 1
      scan_ms += ms
      scan_reports += n
    }
  }
  {
    "parent": Json::string(parent),
    "generation": Json::string(generation),
    "tasks": Json::array(tasks),
    "counts": Json::object(counts),
    "candidateCounts": Json::object(candidate_counts),
    "selectionCounts": Json::object(selection_counts),
    "reasons": Json::object(reasons),
    "cost": {
      "additionalApiCalls": Json::number(api_calls),
      "writeSamples": Json::number(write_samples),
      "writeSampleMs": Json::number(write_ms),
      "scanSamples": Json::number(scan_samples),
      "scanSampleMs": Json::number(scan_ms),
      "scannedReports": Json::number(scan_reports),
      "storedObservations": Json::number(observations),
    },
  }
}

///|
fn measurement_result(
  task : String,
  events : Array[Json],
  candidates : Array[Json],
  conflict : Bool,
) -> Json {
  let sorted = events.copy()
  sorted.sort_by((a, b) => {
    let x = match @jsonio.field(a, "revision") {
      Number(n, ..) => n
      _ => 0.0
    }
    let y = match @jsonio.field(b, "revision") {
      Number(n, ..) => n
      _ => 0.0
    }
    if x < y {
      -1
    } else if x > y {
      1
    } else {
      0
    }
  })
  let mut expected = 1.0
  let mut gap = conflict
  let mut selected : String? = None
  let mut selected_revision = 0.0
  let mut selection_gap = false
  let mut selection_invalid = false
  if !(sorted
    is [
      { "revision": Number(1, ..), "role": "parent", "selection": [], .. },
      ..,
    ]) {
    gap = true
  }
  for event in sorted {
    let revision = match @jsonio.field(event, "revision") {
      Number(n, ..) => n
      _ => 0.0
    }
    if revision <= 0 ||
      revision > 2147483647 ||
      revision.to_int().to_double() != revision ||
      !(@jsonio.field(event, "role") is String("parent" | "worker")) ||
      (
        @jsonio.field(event, "role") == Json::string("worker") &&
        !(@jsonio.field(event, "selection") is Null)
      ) {
      selection_invalid = true
    }
    if revision != expected {
      gap = true
    }
    expected = revision + 1
    if selected is None &&
      @jsonio.field(event, "role") == Json::string("parent") {
      match @jsonio.field(event, "selection") {
        [] => ()
        [String(url)] => {
          selected = Some(url.to_lower())
          selected_revision = revision
          selection_gap = gap
        }
        _ => selection_invalid = true
      }
    }
  }
  let urls : Set[String] = Set([])
  let mut candidate_invalid = false
  let mut api_calls = 0.0
  for candidate in candidates {
    if @jsonio.field(candidate, "apiCalls") is Number(n, ..) {
      api_calls += n
    }
    if candidate
      is {
        "url": String(url),
        "status": "observed",
        "revision": Number(at, ..),
        "permission": String("verified" | "unverified" | "absent"),
        "orderProven": True
        | False,
        ..
      } &&
      at > 0 &&
      at <= 2147483647 &&
      at.to_int().to_double() == at {
      urls.add(url.to_lower())
    } else {
      candidate_invalid = true
    }
  }
  let comparison = if conflict || selection_invalid {
    "unconfirmed"
  } else if selected is None && gap {
    "unconfirmed"
  } else if selected is None {
    "unselected"
  } else if candidate_invalid || urls.length() != 1 {
    "unconfirmed"
  } else if selected is Some(url) && urls.contains(url) {
    "match"
  } else {
    "different"
  }
  let mut before = false
  let mut permission = "absent"
  if selected is Some(url) &&
    comparison == "match" &&
    !selection_gap &&
    !selection_invalid {
    for candidate in candidates {
      if candidate
        is {
          "url": String(found),
          "revision": Number(at, ..),
          "orderProven": True,
          "status": "observed",
          ..
        } &&
        found.to_lower() == url &&
        at < selected_revision {
        before = true
        match @jsonio.field(candidate, "permission") {
          String("verified") => permission = "verified"
          String("unverified") if permission != "verified" =>
            permission = "unverified"
          _ => ()
        }
      }
    }
  }
  let timing = if before && permission == "verified" {
    "preauthorizedBefore"
  } else if before && permission == "unverified" {
    "permissionUnverifiedBefore"
  } else if before {
    "noPermissionBefore"
  } else if comparison == "match" {
    "afterOrUnknown"
  } else {
    "notApplicable"
  }
  let reason = if selection_invalid {
    "selection_invalid"
  } else if conflict {
    "conflicting_records"
  } else if selected is None && gap {
    "revision_gap"
  } else if selected is None {
    "selection_not_observed"
  } else if candidate_invalid {
    "candidate_unavailable"
  } else if urls.is_empty() {
    "candidate_not_observed"
  } else if urls.length() != 1 {
    "multiple_candidates"
  } else if selection_gap {
    "revision_gap"
  } else {
    ""
  }
  let candidate_status = if candidate_invalid {
    "unavailable"
  } else if urls.is_empty() {
    "notObserved"
  } else if urls.length() == 1 {
    "unique"
  } else {
    "multiple"
  }
  let selection_status = if conflict || selection_invalid {
    "ambiguous"
  } else if selected is Some(_) {
    "observed"
  } else {
    "notObserved"
  }
  {
    "taskId": Json::string(task),
    "comparison": Json::string(comparison),
    "reason": Json::string(reason),
    "timing": Json::string(timing),
    "candidateStatus": Json::string(candidate_status),
    "selectionStatus": Json::string(selection_status),
    "apiCalls": Json::number(api_calls),
  }
}

///|
fn record_draft_observations(env : @environment.Env, data : Json) -> Unit {
  let started = @env.now().to_double()
  guard data
    is {
      "parent": String(parent),
      "generation": String(generation),
      "sessions": { "sessions": Array(items), .. },
      "raw": raw,
      "reports": Array(reports),
      "observations": Object(observations),
      "tasks": Array(tasks),
      ..
    } else {
    return
  }
  let sampled : Array[Json] = []
  for report in reports {
    guard report
      is {
        "taskId": String(task),
        "workerThreadId": String(worker),
        "revision": Number(revision, ..),
        "parentPayload": parent_payload,
        "workerPayload": worker_payload,
        ..
      } else {
      continue
    }
    let launches = items.filter(s => {
      s
      is {
        "kind": "launch",
        "taskId": String(t),
        "threadId": String(w),
        "pending": Null,
        "autonomyBound": True,
        "recordConflict": False,
        ..
      } &&
      t == task &&
      w == worker
    })
    guard launches is [{ "statePath": String(path), .. }] &&
      @jsonio.field(@jsonio.field(raw, path), "draftMeasurementVersion") ==
      Json::number(1) else {
      continue
    }
    sampled.push({
      "task": Json::string(task),
      "revision": Json::number(revision),
    })
    guard worker_payload
      is { "pullRequests": [String(url)], "heads": Object(heads), .. } &&
      heads.get(url) is Some(String(head)) &&
      commit_id(Json::string(head)) else {
      continue
    }
    let reviews = items.filter(s => {
      s
      is {
        "kind": "review",
        "taskId": String(t),
        "workerThreadId": String(w),
        "head": String(h),
        "pending": Null,
        "autonomyBound": True,
        "recordConflict": False,
        ..
      } &&
      t == task &&
      w == worker &&
      h == head &&
      (
        @jsonio.field(s, "prUrl") is Null ||
        (
          @jsonio.field(s, "prUrl") is String(pr) &&
          pr.to_lower() == url.to_lower()
        )
      )
    })
    let conflict = items.any(s => {
      s
      is {
        "kind": "review",
        "taskId": String(t),
        "workerThreadId": String(w),
        "prUrl": String(pr),
        ..
      } &&
      t == task &&
      w != worker &&
      pr.to_lower() == url.to_lower()
    })
    if reviews.is_empty() || conflict {
      continue
    }
    let observation = observations.get(url.to_lower()).unwrap_or(Json::null())
    guard @jsonio.field(observation, "pr")
      is { "head": String(actual), "state": "OPEN", "draft": True, .. } &&
      actual == head else {
      continue
    }
    let matched = tasks.any(t => {
      @jsonio.field(@jsonio.field(t, "identity"), "taskId") ==
      Json::string(task) &&
      @jsonio.field(t, "draftCandidates")
      is { "status": "unique", "candidates": Array(c), .. } &&
      c.any(x => {
        x is { "status": "candidate", "url": String(pr), .. } &&
        pr.to_lower() == url.to_lower()
      })
    })
    let requested = @jsonio.field(
        @jsonio.field(@jsonio.field(raw, path), "request"),
        "draftCandidate",
      )
      is Object(_)
    let permission = if matched {
      "verified"
    } else if requested {
      "unverified"
    } else {
      "absent"
    }
    let directory = measurement_directory(env, parent, generation, task)
    let key = @store.sha256_hex(
      url.to_lower() +
      "\n" +
      head +
      "\n" +
      permission +
      "\n" +
      revision.to_int().to_string(),
    )
    let candidate : Json = {
      "parent": Json::string(parent),
      "generation": Json::string(generation),
      "task": Json::string(task),
      "worker": Json::string(worker),
      "revision": Json::number(revision),
      "url": Json::string(url.to_lower()),
      "head": Json::string(head),
      "status": "observed",
      "orderProven": Json::boolean(
        @jsonio.field(parent_payload, "expectedPullRequests") is [],
      ),
      "permission": Json::string(permission),
      "apiCalls": 0,
    }
    @store.save_json(
      "\{directory}/candidate-\{key}.json",
      candidate,
      exclusive=true,
    ) catch {
      _ => ()
    }
  }
  if !sampled.is_empty() {
    let elapsed = @env.now().to_double() - started
    sampled.sort_by((a, b) => {
      String::lexical_compare(a.stringify(), b.stringify())
    })
    let sample = Json::array(sampled)
    let directory = @store.state_directory(
      env.state_root(),
      "draft-measurement-scans",
      "\{parent}\n\{generation}",
    )
    let key = @store.sha256_hex(sample.stringify())
    @store.save_json(
      "\{directory}/sample-\{key}.json",
      {
        "parent": Json::string(parent),
        "generation": Json::string(generation),
        "reports": Json::number(sampled.length().to_double()),
        "elapsedMs": Json::number(if elapsed >= 0 { elapsed } else { 0 }),
      },
      exclusive=true,
    ) catch {
      _ => ()
    }
  }
}
