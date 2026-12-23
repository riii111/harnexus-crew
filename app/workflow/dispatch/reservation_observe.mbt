///|
fn reservation_identity(value : Json) -> String raise @failure.TaskFailed {
  let raw = string(value)
  guard raw == @text.js_trim(raw) &&
    !raw.to_lower().has_prefix("gh:manual:") &&
    issue_key(raw, []) is Some(key) else {
    @failure.fail("invalid reservation identity")
  }
  key
}

///|
fn reservation_task_id(key : String) -> String {
  if key.has_prefix("gh:") {
    key[3:].to_owned()
  } else {
    "manual/\{key[7:]}"
  }
}

///|
fn unique_strings(
  value : Json,
  nonempty~ : Bool = true,
) -> Array[String] raise @failure.TaskFailed {
  let values = array(value)
  guard (!nonempty || !values.is_empty()) && values.length() <= 100 else {
    @failure.fail("invalid list")
  }
  let result : Array[String] = []

  for value in values {
    let s = string(value)
    guard s != "" &&
      s.length() <= 256 &&
      s == @text.js_trim(s) &&
      !result.contains(s) else {
      @failure.fail("invalid or duplicate value")
    }
    result.push(s)
  }

  result
}

///|
fn reservation_instant(value : String) -> Double? {
  let length = value.length()
  guard length >= 20 && value[10] == 'T' && !value.contains(",") else {
    return None
  }

  if value[19] == '.' {
    let mut end = 20
    while end < length && value[end] >= '0' && value[end] <= '9' {
      end += 1
    }
    if end == 20 || end - 20 > 6 {
      return None
    }
  }

  guard value[length - 1] == 'Z' ||
    (
      length >= 25 &&
      (value[length - 6] == '+' || value[length - 6] == '-') &&
      value[length - 3] == ':'
    ) else {
    return None
  }
  @timestamp.parse(value)
}

///|
fn reservation_candidate(
  policy : Json,
  task : String,
  slot_id : String,
) -> Json raise @failure.TaskFailed {
  let slots = array(@jsonio.field(policy, "slots"))
  let candidates = array(@jsonio.field(policy, "candidates"))
  let mut selected_slot : Json? = None
  let mut selected_candidate : Json? = None
  let slot_names : Set[String] = Set([])
  let windows : Array[(Double, Double)] = []
  let task_names : Set[String] = Set([])
  let identities : Set[String] = Set([])

  for slot in slots {
    let id = line(slot, "id")
    guard id.length() <= 256 && !slot_names.contains(id) else {
      @failure.fail("invalid slot")
    }
    slot_names.add(id)
    let start = line(slot, "startsAt")
    let end = line(slot, "endsAt")
    guard (reservation_instant(start), reservation_instant(end))
      is (Some(a), Some(b)) &&
      a < b else {
      @failure.fail("invalid slot window")
    }

    for (other_start, other_end) in windows {
      guard a >= other_end || b <= other_start else {
        @failure.fail("overlapping slot windows")
      }
    }

    windows.push((a, b))
    guard count(slot, "slotLimit") > 0 else {
      @failure.fail("invalid slot limit")
    }
    ignore(count(slot, "continuationLimit"))

    if id == slot_id {
      selected_slot = Some(slot)
    }
  }

  for candidate in candidates {
    let id = line(candidate, "taskId")
    guard id.length() <= 256 && !task_names.contains(id) else {
      @failure.fail("invalid task")
    }
    task_names.add(id)
    let aliases = array(@jsonio.field(candidate, "identities"))
    guard !aliases.is_empty() && aliases.length() <= 100 else {
      @failure.fail("invalid identities")
    }
    let mut found = false

    for identity in aliases {
      guard string(identity).length() <= 256 else {
        @failure.fail("invalid identity")
      }
      let key = reservation_identity(identity)
      guard !identities.contains(key) else {
        @failure.fail("ambiguous identity")
      }
      identities.add(key)

      if reservation_task_id(key) == id {
        found = true
      }
    }

    guard found else { @failure.fail("task identity mismatch") }
    ignore(candidate_issues(candidate))
    let operations = unique_strings(@jsonio.field(candidate, "operations"))
    guard operations.length() <= 100 &&
      operations.all(op => {
        op == "research" ||
        op == "implementation" ||
        op == "draft_pr" ||
        op == "github_write"
      }) else {
      @failure.fail("invalid operation")
    }

    for name in unique_strings(@jsonio.field(candidate, "slots")) {
      guard slot_names.contains(name) else { @failure.fail("unknown slot") }
    }

    if id == task {
      selected_candidate = Some(candidate)
    }
  }

  guard (selected_candidate, selected_slot) is (Some(candidate), Some(slot)) &&
    unique_strings(@jsonio.field(candidate, "slots")).contains(slot_id) else {
    @failure.fail("candidate unavailable")
  }
  {
    "taskId": Json(task),
    "identities": @jsonio.field(candidate, "identities"),
    "repositories": @jsonio.field(candidate, "repositories"),
    "issues": @jsonio.field(candidate, "issues"),
    "operations": @jsonio.field(candidate, "operations"),
    "slotId": Json(slot_id),
    "startsAt": @jsonio.field(slot, "startsAt"),
    "endsAt": @jsonio.field(slot, "endsAt"),
    "slotLimit": @jsonio.field(slot, "slotLimit"),
    "continuationLimit": @jsonio.field(slot, "continuationLimit"),
  }
}

///|
async fn reservation_yaml(
  env : @environment.Env,
  path : String,
) -> Json raise @failure.TaskFailed {
  let bytes = @store.read_regular_bytes_nofollow(path) catch {
    _ => @failure.fail("reservation record unavailable")
  }
  let source = @utf8.decode(bytes) catch {
    _ => @failure.fail("reservation record is not UTF-8")
  }
  reservation_decode(env, source, "yaml")
}

///|
pub async fn reservation_input(
  env : @environment.Env,
) -> Json raise @failure.TaskFailed {
  let bytes = @stdio.stdin.read_all() catch {
    _ => @failure.fail("cannot read observation request")
  }
  guard bytes.length() <= 4096 else {
    @failure.fail("observation request too large")
  }
  let source = @utf8.decode(bytes) catch {
    _ => @failure.fail("invalid observation request")
  }
  reservation_decode(env, source, "json")
}

///|
async fn reservation_decode(
  env : @environment.Env,
  source : String,
  format : String,
) -> Json raise @failure.TaskFailed {
  guard @which.in_env(env)("yq") is Some(yq) else {
    @failure.fail("reservation YAML parser unavailable")
  }
  let expression = "{\"document\": ., \"duplicateKeys\": [... | select(tag == \"!!map\") | keys | (length != (unique | length))]}"
  let output = @process.run_process(
    yq,
    ["-p=\{format}", "-o=json", expression],
    source,
    cwd=".",
    env=env.to_map(),
    timeout_ms=5000,
    kill_grace_ms=1000,
  ) catch {
    _ => @failure.fail("reservation YAML parser failed")
  }
  guard output.ended is Exit && output.status == 0 else {
    @failure.fail("reservation YAML parser failed")
  }
  let parsed = parse(output.stdout)
  guard parsed
    is { "document": Object(_), "duplicateKeys": Array(duplicates), .. } &&
    duplicates.all(value => value is False) else {
    @failure.fail("reservation YAML is ambiguous")
  }
  @jsonio.field(parsed, "document")
}

///|
async fn reservation_snapshot(
  env : @environment.Env,
  task : String,
  slot_id : String,
) -> (Json, Bool, Json) raise @failure.TaskFailed {
  let root = env.home() + "/agent-desk"
  let policy = reservation_yaml(env, root + "/reservation-policy.yaml")
  let config = reservation_yaml(env, root + "/config.yaml")
  let candidate = reservation_candidate(policy, task, slot_id)
  let limits = @jsonio.field(config, "limits")
  let max_running = count(limits, "max_waiting_reviews")
  let max_continues = count(limits, "max_continues")
  guard max_running > 0 &&
    count(candidate, "slotLimit") <= max_running &&
    count(candidate, "continuationLimit") <= max_continues else {
    @failure.fail("reservation exceeds configured limits")
  }
  let names = @store.list_directory_if_exists(root + "/items") catch {
    _ => @failure.fail("item directory unavailable")
  }
  guard names is Some(names) else {
    @failure.fail("item directory unavailable")
  }
  let keys : Set[String] = Set([])
  let mut running = 0
  let mut matched = false
  let mut conflict = false
  let mut selected_item : Json = Json::null()
  let items : Map[String, Json] = Map([])
  let identity_list = array(@jsonio.field(candidate, "identities")).map(
    reservation_identity,
  )

  for name in names {
    guard name.has_suffix(".yaml") else { @failure.fail("unknown item record") }
    let item = reservation_yaml(env, root + "/items/" + name)
    items[name] = item
    let key = reservation_identity(@jsonio.field(item, "key"))
    guard !keys.contains(key) else { @failure.fail("duplicate item identity") }
    keys.add(key)
    let status = required(item, "status", allowed=[
      "discovered", "ready", "running", "needs_decision", "review_ready", "done",
    ])
    let worker = line_or_empty(item, "worker_thread")

    if status == "running" {
      running += 1
    }

    if identity_list.contains(key) {
      guard !matched else { @failure.fail("multiple items for candidate") }
      matched = true
      selected_item = item
      let implementation = line_or_empty(item, "implementation_repo")
      if implementation != "" &&
        !candidate_repositories(candidate).contains(implementation.to_lower()) {
        @failure.fail("implementation repository outside candidate scope")
      }

      if worker != "" || status != "ready" || line_or_empty(item, "pr") != "" {
        conflict = true
      }
    }
  }

  guard matched else { @failure.fail("candidate item unavailable") }
  (
    candidate,
    conflict || running >= max_running,
    {
      "policy": policy,
      "config": config,
      "items": Json::object(items),
      "selected": selected_item,
    },
  )
}

///|
fn line_or_empty(
  value : Json,
  name : String,
) -> String raise @failure.TaskFailed {
  match @jsonio.field(value, name) {
    Null => ""
    String(s) if !s.contains("\n") => s
    _ => @failure.fail("invalid item worker")
  }
}

///|
async fn reservation_pull_requests(
  env : @environment.Env,
  repo : String,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  guard repository(repo[:]) && repo == repo.to_lower() else {
    @failure.fail("invalid repository")
  }
  guard which("gh") is Some(binary) else {
    @failure.fail("observation command unavailable")
  }
  let args = [
    "pr", "list", "--repo", repo, "--state", "open", "--limit", "101", "--json",
    "url,title,body,state,closingIssuesReferences",
  ]
  let output = @process.run_process(
    binary,
    args[:],
    "",
    cwd=".",
    env=env.to_map(),
    timeout_ms=10000,
    kill_grace_ms=1000,
  ) catch {
    _ => @failure.fail("observation command failed")
  }
  guard output.ended is Exit && output.status == 0 else {
    @failure.fail("observation command failed")
  }
  parse(output.stdout)
}

///|
async fn reservation_auth_status(
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  guard which("gh") is Some(binary) else {
    @failure.fail("GitHub authentication unavailable")
  }
  let args = [
    "auth", "status", "--active", "--hostname", "github.com", "--no-refresh", "--json",
    "hosts",
  ]
  let output = @process.run_process(
    binary,
    args[:],
    "",
    cwd=".",
    env=env.to_map(),
    timeout_ms=10000,
    kill_grace_ms=1000,
  ) catch {
    _ => @failure.fail("GitHub authentication unavailable")
  }
  guard output.ended is Exit && output.status == 0 else {
    @failure.fail("GitHub authentication unavailable")
  }
  parse(output.stdout)
}

///|
fn exact_fields(
  value : Json,
  expected : Array[String],
) -> Unit raise @failure.TaskFailed {
  let obj = fields(value)
  guard obj.length() == expected.length() && expected.all(k => obj.contains(k)) else {
    @failure.fail("invalid observation request")
  }
}

///|
fn candidate_repositories(
  candidate : Json,
) -> Array[String] raise @failure.TaskFailed {
  let repos = unique_strings(@jsonio.field(candidate, "repositories"))
  guard repos.all(repo => repository(repo[:]) && repo == repo.to_lower()) else {
    @failure.fail("invalid candidate repository")
  }
  repos
}

///|
fn candidate_issues(
  candidate : Json,
) -> Array[String] raise @failure.TaskFailed {
  let repos = candidate_repositories(candidate)
  let issues : Array[String] = []

  for raw in unique_strings(@jsonio.field(candidate, "issues"), nonempty=false) {
    let key = reservation_identity(Json(raw))
    guard key.has_prefix("gh:") &&
      key[3:].split_once("#") is Some((repo, _)) &&
      repos.contains(repo.to_owned()) &&
      !issues.contains(key) else {
      @failure.fail("invalid candidate issue")
    }
    issues.push(key)
  }

  for raw in array(@jsonio.field(candidate, "identities")) {
    let key = reservation_identity(raw)
    if key.has_prefix("gh:") && !issues.contains(key) {
      @failure.fail("candidate issue missing from scope")
    }
  }

  issues
}

///|
fn issue_url(key : String) -> String {
  "https://github.com/" + key[3:].to_owned().replace(old="#", new="/issues/")
}

///|
fn reference_token(text : String, token : String) -> Bool {
  let size = token.length()
  if size > text.length() {
    return false
  }

  for start in 0..<(text.length() - size + 1) {
    let end = start + size
    if text[start:end] != token[:] {
      continue
    }

    let before = if start == 0 {
      true
    } else {
      let c = text[start - 1]
      !@text.is_ascii_alphanumeric(c.to_int()) &&
      c != '_' &&
      c != '-' &&
      c != '/'
    }

    let after = if end == text.length() {
      true
    } else {
      let c = text[end]
      !@text.is_ascii_alphanumeric(c.to_int()) && c != '_'
    }

    if before && after {
      return true
    }
  }

  false
}

///|
fn reference_text(text : String, key : String, repo : String) -> Bool {
  let value = text.to_lower()
  let task = key[3:].to_owned()
  if reference_token(value, task) || reference_token(value, issue_url(key)) {
    return true
  }

  if task.split_once("#") is Some((issue_repo, number)) && issue_repo == repo {
    return reference_token(value, "#\{number}")
  }

  false
}

///|
fn reservation_pr_conflicts(
  rows : Json,
  candidate : Json,
  repo : String,
) -> Bool raise @failure.TaskFailed {
  let issues = candidate_issues(candidate)
  let pulls = array(rows)
  guard pulls.length() <= 100 else {
    @failure.fail("pull request list exceeds limit")
  }
  guard !issues.is_empty() || pulls.is_empty() else {
    @failure.fail("pull request association unknown")
  }
  let mut conflict = false

  for pr in pulls {
    guard pr
      is {
        "url": String(url),
        "body": String(body),
        "title": String(title),
        "state": "OPEN",
        "closingIssuesReferences": Array(refs),
        ..
      } &&
      url.to_lower().has_prefix("https://github.com/\{repo}/pull/") &&
      refs.length() < 100 else {
      @failure.fail("pull request data incomplete")
    }
    let mut unrelated = false
    let mut relevant = false

    for key in issues {
      if reference_text(body, key, repo) || reference_text(title, key, repo) {
        relevant = true
      }
    }

    for entry in refs {
      guard entry
        is {
          "number": Number(n, ..),
          "url": String(reference_url),
          "repository": {
            "name": String(name),
            "owner": { "login": String(owner), .. },
            ..
          },
          ..
        } &&
        n > 0 &&
        n.to_int().to_double() == n &&
        repository("\{owner}/\{name}"[:]) else {
        @failure.fail("pull request references incomplete")
      }
      let issue = "gh:\{owner.to_lower()}/\{name.to_lower()}#\{n.to_int()}"
      guard reference_url.to_lower() == issue_url(issue) else {
        @failure.fail("pull request references inconsistent")
      }

      if issues.contains(issue) {
        relevant = true
      } else {
        unrelated = true
      }
    }

    if !relevant && !unrelated {
      @failure.fail("pull request association unknown")
    }

    if relevant {
      conflict = true
    }
  }

  conflict
}

///|
fn reservation_assignment_conflict(
  registrations : Json,
  candidate : Json,
) -> Bool raise @failure.TaskFailed {
  for registration in array(registrations) {
    guard registration is { "active": True | False, .. } else {
      @failure.fail("active assignments incomplete")
    }

    if registration is { "active": true, "issues": Array(issues), .. } &&
      issues.is_empty() {
      @failure.fail("active assignment identity unavailable")
    }
  }

  let parsed = assignments(registrations)
  guard array(@jsonio.field(parsed, "unresolved")).is_empty() else {
    @failure.fail("active assignments incomplete")
  }
  let owners = fields(@jsonio.field(parsed, "owners"))
  let identities = array(@jsonio.field(candidate, "identities")).map(
    reservation_identity,
  )
  identities.any(key => owners.contains(key))
}

///|
fn launch_issue_key(value : String) -> String? raise @failure.TaskFailed {
  let lower = value.to_lower()
  if lower.has_prefix("https://github.com/") {
    let fragment = lower.find("#").unwrap_or(lower.length())
    let query = lower.find("?").unwrap_or(lower.length())
    let end = if fragment < query { fragment } else { query }
    return issue_key(lower[:end].to_owned(), [])
  }

  issue_key(lower, [])
}

///|
fn reservation_launch_conflict(
  states : Json,
  candidate : Json,
) -> Unit raise @failure.TaskFailed {
  let identities = array(@jsonio.field(candidate, "identities")).map(
    reservation_identity,
  )
  let task_ids = identities.map(reservation_task_id)

  for path, record in fields(states) {
    if !path.contains("/launch/") ||
      !(path.has_suffix("/state.json") || path.has_suffix("/pending.json")) {
      continue
    }

    let request = @jsonio.field(record, "request")
    guard request is { "taskId": String(id), "documentRefs": Array(refs), .. } &&
      !refs.is_empty() &&
      refs.all(reference => reference is String(_)) &&
      id != "" else {
      @failure.fail("launch identity unavailable")
    }
    ignore(@request.check_single_line(id, "taskId"))

    for reference in refs {
      ignore(
        @request.check_single_line(string(reference), "documentRefs entry"),
      )
    }

    let normalized = id.to_lower()
    if task_ids.contains(normalized) || identities.contains(normalized) {
      @failure.fail("matching launch has no verified completion")
    }

    if launch_issue_key(id) is Some(key) && identities.contains(key) {
      @failure.fail("matching launch has no verified completion")
    }

    for identity in identities {
      if identity.has_prefix("gh:") {
        let issue = identity[3:].to_owned()
        if issue.split_once("#") is Some((_, number)) &&
          (normalized == number.to_owned() || normalized == "#\{number}") {
          @failure.fail("launch identity is ambiguous")
        }

        for reference in refs {
          if launch_issue_key(string(reference)) is Some(key) && key == identity {
            @failure.fail("matching launch has no verified completion")
          }
        }
      }
    }
  }
}

///|
fn reservation_observation_window(
  started : Double,
  finished : Double,
) -> Json raise @failure.TaskFailed {
  guard started >= 0.0 && finished >= started && finished - started < 15000.0 else {
    @failure.fail("observation expired")
  }
  {
    "observedAt": Json::number(started),
    "validUntil": Json::number(started + 15000.0),
  }
}

///|
fn reservation_authenticated_login(
  status : Json,
) -> String raise @failure.TaskFailed {
  guard status is { "hosts": Object(hosts), .. } &&
    hosts.length() == 1 &&
    hosts.get("github.com") is Some(Array([account])) &&
    account
    is {
      "host": "github.com",
      "active": true,
      "state": "success",
      "login": String(login),
      ..
    } &&
    @jsonio.field(account, "error") is Null &&
    login == @text.js_trim(login) &&
    name_part(login[:], extended=false) else {
    @failure.fail("GitHub authentication unavailable")
  }
  login.to_lower()
}

///|
async fn reservation_preflight(
  candidate : Json,
  local_conflict : Bool,
  states : Json,
  login : String,
  read : async (Array[String]) -> Json raise @failure.TaskFailed,
  pulls : async (String) -> Json raise @failure.TaskFailed,
) -> Bool raise @failure.TaskFailed {
  let identities = candidate_issues(candidate)
  let repos = candidate_repositories(candidate)
  let registrations = read(["harnexus", "autonomy", "list"])
  let assigned = reservation_assignment_conflict(registrations, candidate)
  reservation_launch_conflict(states, candidate)
  let mut conflict = local_conflict || assigned

  for key in identities {
    let expected = issue_url(key)
    let overview = read(["gh-loupe", "issue", "overview", expected])
    guard overview
      is {
        "data": {
          "issue": {
            "url": String(url),
            "state": String(state),
            "assignees": Array(assignees),
            ..
          },
          ..
        },
        ..
      } &&
      url.to_lower() == expected &&
      (state == "OPEN" || state == "CLOSED") &&
      assignees.all(person => person is String(_)) else {
      @failure.fail("issue observation incomplete")
    }

    if state != "OPEN" ||
      assignees.any(person => string(person).to_lower() != login) {
      conflict = true
    }

    let relations = read([
      "gh-loupe", "issue", "relations", expected, "--limit", "100",
    ])
    guard relations
      is {
        "data": {
          "blockedBy": {
            "truncated": false,
            "items": Array(blockers),
            "totalCount": Number(total, ..),
            ..
          },
          ..
        },
        ..
      } &&
      total == blockers.length().to_double() &&
      blockers.all(blocker => blocker is { "state": "OPEN" | "CLOSED", .. }) else {
      @failure.fail("issue dependencies incomplete")
    }

    if blockers.any(blocker => blocker is { "state": "OPEN", .. }) {
      conflict = true
    }
  }

  for repo in repos {
    if reservation_pr_conflicts(pulls(repo), candidate, repo) {
      conflict = true
    }
  }

  !conflict
}

///|
pub async fn reservation_observe(
  request : Json,
  env : @environment.Env,
) -> Json raise @failure.TaskFailed {
  let started = @env.now().to_double()
  let kind = line(request, "kind")
  match kind {
    "candidate" => exact_fields(request, ["kind", "taskId", "slotId"])
    "preflight" =>
      exact_fields(request, [
        "kind", "taskId", "slotId", "reservationId", "revision",
      ])
    _ => @failure.fail("invalid observation kind")
  }

  let task = line(request, "taskId")
  let slot = line(request, "slotId")
  let (candidate, local_conflict, before) = reservation_snapshot(
    env, task, slot,
  )
  let which = @which.in_env(env)
  let read = async fn(argv : Array[String]) -> Json raise @failure.TaskFailed {
    @supervision.run_command(env, argv, None, which~, require_success=true)
  }

  for source in reservation_sources(before, candidate) {
    reservation_source_membership(source, read)
  }

  if kind == "candidate" {
    let (_, _, after) = reservation_snapshot(env, task, slot)
    guard before == after else {
      @failure.fail("reservation records changed during observation")
    }
    ignore(reservation_observation_window(started, @env.now().to_double()))
    return { "candidate": candidate }
  }

  let reservation = line(request, "reservationId")
  let revision = line(request, "revision")
  let login = reservation_authenticated_login(
    reservation_auth_status(env, which~),
  )
  let states = @status.state_command(env)
  let clear = reservation_preflight(
    candidate,
    local_conflict,
    states,
    login,
    read,
    repo => reservation_pull_requests(env, repo, which~),
  )
  let (_, _, after) = reservation_snapshot(env, task, slot)
  guard before == after && states == @status.state_command(env) else {
    @failure.fail("reservation records changed during observation")
  }
  let observed = reservation_observation_window(started, @env.now().to_double())
  {
    "candidate": candidate,
    "reservationId": Json(reservation),
    "revision": Json(revision),
    "clear": Json(clear),
    "observedAt": @jsonio.field(observed, "observedAt"),
    "validUntil": @jsonio.field(observed, "validUntil"),
  }
}

///|
fn reservation_sources(
  snapshot : Json,
  candidate : Json,
) -> Array[Json] raise @failure.TaskFailed {
  let item = @jsonio.field(snapshot, "selected")
  let preferred = line_or_empty(item, "source")
  let keys = array(@jsonio.field(candidate, "identities")).map(
    reservation_identity,
  )

  if !keys.any(key => key.has_prefix("gh:")) {
    return []
  }

  let sources = array(
    @jsonio.field(@jsonio.field(snapshot, "config"), "sources"),
  )
  let queries : Array[Json] = []

  for key in keys {
    if !key.has_prefix("gh:") {
      continue
    }

    guard key[3:].split_once("#") is Some((repo, _)) else {
      @failure.fail("invalid item key")
    }
    let mut additions = 0
    let matching : Array[Json] = []

    for row in sources {
      let name = line(row, "name")
      if preferred != "" && name != preferred {
        continue
      }

      let added = match @jsonio.field(row, "add") {
        Null => []
        value => unique_strings(value, nonempty=false)
      }

      if added.any(value => value.to_lower() == key[3:].to_owned()) {
        additions += 1
        continue
      }

      let raw = match @jsonio.field(row, "query") {
        String(value) if value != "" && !value.contains("\n") => value
        _ => continue
      }

      let mut scoped = false
      let mut invalid_scope = false
      let terms : Array[String] = []

      for word in raw.split(" ") {
        if word.is_empty() {
          continue
        }

        let term = word.to_owned()
        if term.to_lower().has_prefix("repo:") {
          if scoped || term.to_lower() != "repo:\{repo}" {
            invalid_scope = true
          }

          scoped = true
        } else if term.to_lower() != "is:issue" {
          terms.push(term)
        }
      }

      if scoped && !invalid_scope && !terms.is_empty() {
        matching.push({
          "key": Json(key),
          "repo": Json(repo.to_owned()),
          "query": Json(terms.join(" ")),
        })
      }
    }

    if additions > 1 {
      @failure.fail("ambiguous item source")
    }

    if additions == 1 {
      continue
    }

    guard matching is [query] else {
      @failure.fail("item source unavailable or ambiguous")
    }
    queries.push(query)
  }

  queries
}

///|
async fn reservation_source_membership(
  source : Json,
  read : async (Array[String]) -> Json raise @failure.TaskFailed,
) -> Unit raise @failure.TaskFailed {
  if source is Null {
    return
  }

  let repo = line(source, "repo")
  let key = line(source, "key")
  let response = read([
    "gh-loupe",
    "search",
    "issues",
    line(source, "query"),
    "--repo",
    repo,
    "--limit",
    "100",
  ])
  guard response
    is {
      "data": {
        "repository": String(actual),
        "issues": Array(issues),
        "totalCount": Number(total, ..),
        "truncated": false,
        "incompleteResults": false,
        ..
      },
      ..
    } &&
    actual.to_lower() == repo &&
    total == issues.length().to_double() &&
    issues.all(issue => issue is { "url": String(_), .. }) else {
    @failure.fail("item source search incomplete")
  }

  guard issues.any(issue => {
    @jsonio.field(issue, "url") is String(url) &&
    url.to_lower() == issue_url(key)
  }) else {
    @failure.fail("item not in current source")
  }
}
