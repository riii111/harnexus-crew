///|
pub(all) struct ReviewStatusInput {
  task : String
  raw_id : Bool
  worker : String
  head : String
  pr : String?
}

///|
fn rs_field(value : Json, key : String) -> Json {
  @jsonio.field(value, key)
}

///|
fn rs_text(value : Json, key : String) -> String? {
  match rs_field(value, key) {
    String(s) => Some(s)
    _ => None
  }
}

///|

///|
fn rs_task(key : String, candidate : Json) -> Bool {
  guard rs_text(candidate, "taskId") is Some(task) else { return false }

  if key.has_prefix("gh:") {
    let expected = key[3:].to_owned()
    if task == expected {
      return true
    }

    guard expected.find("#") is Some(i) else { return false }
    let repo = expected[:i].to_owned()
    let number = expected[i + 1:].to_owned()
    let refs = rs_field(candidate, "documentRefs")
    task == number &&
    refs is Array(items) &&
    items.contains(Json::string("https://github.com/\{repo}/issues/\{number}"))
  } else if key.has_prefix("manual:") {
    task == "manual/" + key[7:].to_owned()
  } else {
    false
  }
}

///|
fn rs_repo(url : String) -> String? {
  guard url.has_prefix("https://github.com/") else { return None }
  let rest = url[19:].to_owned()
  let parts = rest.split("/").map(s => s.to_owned()).collect()
  guard parts is [owner, repo, "pull", n] &&
    !owner.is_empty() &&
    !repo.is_empty() &&
    n.length() > 0 &&
    n[0] != '0' &&
    n.iter().all(c => c.is_ascii_digit()) &&
    (owner + repo)
    .iter()
    .all(c => {
      (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      c.is_ascii_digit() ||
      c == '-' ||
      c == '_' ||
      c == '.'
    }) else {
    return None
  }
  Some("\{owner}/\{repo}")
}

///|
fn rs_result(
  input : ReviewStatusInput,
  status : String,
  verdict : String,
  reviewer : String?,
  base : String?,
  reason~ : String? = None,
) -> Json {
  let nullable = (v : String?) => {
    match v {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }

  let result : Map[String, Json] = {
    "status": Json::string(status),
    "verdict": Json::string(verdict),
    "reviewer": nullable(reviewer),
    "base": nullable(base),
    "head": Json::string(input.head),
    "worker": Json::string(input.worker),
    "task": Json::string(input.task),
    "pr": nullable(input.pr),
  }

  if reason is Some(reason) {
    result["reason"] = Json::string(reason)
  }

  Json::object(result)
}

///|
fn rs_contents(answer : Json) -> Json? {
  guard answer is { "outcome": "done", "result": result, .. } &&
    result is Object(_) &&
    !(rs_field(result, "isError") is True) else {
    return None
  }

  if rs_field(result, "structuredContent") is Object(_) {
    return Some(rs_field(result, "structuredContent"))
  }

  guard rs_field(result, "content") is Array(blocks) else { return None }

  for block in blocks {
    if block is { "type": "text", "text": String(s), .. } {
      let parsed = @jsonio.parse(s) catch { _ => Json::null() }
      if parsed is Object(_) {
        return Some(parsed)
      }
    }
  }

  None
}

///|
async fn rs_read_thread(
  env : @environment.Env,
  which : (String) -> String?,
  arguments : Json,
) -> Json? noraise {
  let answer = run_command(
    env,
    ["harnexus", "call"],
    Some({ "tool": "read_thread", "arguments": arguments }),
    which~,
  ) catch {
    _ => return None
  }
  rs_contents(answer)
}

///|
fn rs_ack(sent : Json, reviewer : String) -> Bool {
  guard rs_field(sent, "tool")
    is String("create_thread" | "send_message_to_thread") &&
    rs_field(sent, "prompt") is String(prompt) &&
    !prompt.is_empty() &&
    prompt.length() <= 19000 else {
    return false
  }
  let answer = rs_field(sent, "answer")
  guard answer is { "outcome": "done", "result": result, .. } &&
    result is Object(_) &&
    !(rs_field(result, "isError") is True) else {
    return false
  }
  rs_field(answer, "threadId") == Json::string(reviewer) ||
  rs_field(rs_field(result, "structuredContent"), "threadId") ==
  Json::string(reviewer) ||
  (
    rs_contents(answer) is Some(content) &&
    rs_field(content, "threadId") == Json::string(reviewer)
  )
}

///|
fn rs_message(item : Json, prompt : String) -> Bool {
  guard item is { "type": "userMessage", "content": Array(parts), .. } else {
    return false
  }

  parts.any(part => {
    part is { "type": "text", "text": String(text), .. } &&
    text.contains(prompt)
  })
}

///|
async fn rs_items(
  env : @environment.Env,
  which : (String) -> String?,
  reviewer : String,
  prompt : String,
  id : String,
  turn : Json,
) -> (Bool, Array[String])? noraise {
  let seen : Set[String] = Set([])
  let answers : Array[String] = []
  let mut matched = false
  let mut page = turn

  for _ in 0..<50 {
    guard rs_field(page, "items") is Array(items) else { return None }

    for item in items {
      if rs_message(item, prompt) {
        matched = true
      }

      if item
        is {
          "type": "agentMessage",
          "phase": "final_answer",
          "text": String(text),
          ..
        } {
        answers.push(text)
      }
    }

    guard rs_field(page, "nextItemCursor") is String(cursor) &&
      !cursor.is_empty() else {
      return Some((matched, answers))
    }

    if seen.contains(cursor) {
      return None
    }

    seen.add(cursor)
    guard rs_read_thread(env, which, {
        "threadId": Json::string(reviewer),
        "itemCursor": Json::string(cursor),
        "itemLimit": 100,
        "includeOutputs": false,
        "maxOutputCharsPerItem": 20000,
      })
      is Some(older) &&
      rs_field(older, "threadId") == Json::string(reviewer) &&
      rs_field(older, "turnId") == Json::string(id) else {
      return None
    }
    page = older
  }

  None
}

///|
async fn rs_turn(
  env : @environment.Env,
  which : (String) -> String?,
  reviewer : String,
  prompt : String,
  acknowledged_turn : String?,
) -> (String, (String, Json)?) noraise {
  let seen : Set[String] = Set([])
  let matches : Array[(String, Json, Array[String])] = []
  let mut cursor : String? = None

  for _ in 0..<50 {
    let args : Map[String, Json] = {
      "threadId": Json::string(reviewer),
      "turnLimit": 2,
      "itemLimit": 100,
      "includeOutputs": false,
      "maxOutputCharsPerItem": 20000,
    }

    if cursor is Some(c) {
      args["cursor"] = Json::string(c)
    }

    guard rs_read_thread(env, which, Json::object(args)) is Some(data) &&
      rs_field(data, "thread") is { "id": String(id), .. } &&
      id == reviewer &&
      rs_field(data, "turns") is Array(turns) else {
      return ("unknown", None)
    }

    for turn in turns {
      guard turn is { "id": String(id), .. } && !id.is_empty() else {
        return ("unknown", None)
      }
      guard rs_items(env, which, reviewer, prompt, id, turn)
        is Some((matched, answers)) else {
        return ("unknown", None)
      }

      if matched {
        matches.push((id, turn, answers))
      }
    }

    guard rs_field(data, "page") is { "hasMore": more, .. } else {
      return ("unknown", None)
    }

    if more is False {
      break
    }

    guard more is True &&
      rs_field(rs_field(data, "page"), "nextCursor") is String(next) &&
      !next.is_empty() &&
      !seen.contains(next) &&
      seen.length() < 49 else {
      return ("unknown", None)
    }
    seen.add(next)
    cursor = Some(next)
  }

  guard matches is [(id, turn, answers)] &&
    !(acknowledged_turn is Some(expected) && expected != id) else {
    return ("unknown", None)
  }

  match rs_field(turn, "status") {
    String("inProgress") => ("waiting", None)
    String("failed" | "interrupted" | "cancelled") => ("failed", None)
    String("completed") if answers.length() == 1 &&
      !answers[0].trim().is_empty() => ("answered", Some((answers[0], turn)))
    _ => ("unknown", None)
  }
}

///|
priv struct ReviewMatch {
  path : String
  state : Json
  candidate : Json
  pending : Json
  findings : Json
}

///|
fn rs_matches(states : Json, input : ReviewStatusInput) -> Array[ReviewMatch] {
  let result : Array[ReviewMatch] = []
  guard states is Object(files) else { return result }
  let seen : Set[String] = Set([])

  for path, _ in files {
    if !(path.has_suffix("/state.json") || path.has_suffix("/pending.json")) ||
      !path.contains("/review/") {
      continue
    }

    let dir = path[:path.rev_find("/").unwrap()].to_owned()
    if seen.contains(dir) {
      continue
    }

    seen.add(dir)
    let record = files.get(dir + "/state.json").unwrap_or(Json::null())
    let pending = files.get(dir + "/pending.json").unwrap_or(Json::null())
    let candidate = if pending is Null {
      rs_field(record, "candidate")
    } else {
      rs_field(pending, "candidate")
    }

    if !(if input.raw_id {
        rs_field(candidate, "taskId") == Json::string(input.task)
      } else {
        rs_task(input.task, candidate)
      }) ||
      rs_field(candidate, "workerChatId") != Json::string(input.worker) ||
      rs_field(candidate, "head") != Json::string(input.head) ||
      !(rs_text(candidate, "base") is Some(base) &&
      commit_id(Json::string(base))) {
      continue
    }

    let pr = rs_field(candidate, "prUrl")
    if input.pr is Some(url) && !(pr is Null || pr == Json::string(url)) {
      continue
    }

    result.push({
      path: dir + "/state.json",
      state: record,
      candidate,
      pending,
      findings: files.get(dir + "/findings.json").unwrap_or(Json::array([])),
    })
  }

  result
}

///|
fn rs_metric_verdict(
  input : ReviewStatusInput,
  matched : ReviewMatch,
  repo : String,
  reviewer : String,
  base : String,
  turn : Json,
  metrics : Array[Json],
  now : Double,
) -> String {
  guard rs_field(matched.candidate, "documentRefs")
    is Array([String(manager), ..]) &&
    !manager.trim().is_empty() &&
    rs_text(matched.candidate, "taskId") is Some(task) else {
    return "unknown"
  }
  let mut latest : Json? = None
  let mut latest_at = 0.0

  for metric in metrics {
    if rs_field(metric, "repo") != Json::string(repo) ||
      rs_field(metric, "manager") != Json::string(manager) ||
      rs_field(metric, "task") != Json::string(task) {
      continue
    }

    guard metric is { "at": Number(at, ..), "source": String(source), .. } &&
      at > 0 &&
      at == at.floor() &&
      at <= now &&
      !source.trim().is_empty() else {
      return "unknown"
    }

    if at == latest_at {
      return "unknown"
    }

    if at > latest_at {
      latest = Some(metric)
      latest_at = at
    }
  }

  guard latest is Some(metric) &&
    rs_field(metric, "reviewer") == Json::string(reviewer) &&
    rs_field(metric, "head") == Json::string(input.head) &&
    rs_field(metric, "base") == Json::string(base) else {
    return "unknown"
  }

  // Ordinary requests have no requestedAt. The matched turn has second
  // precision, so a metric in that first second cannot prove ordering.
  let start = match rs_field(matched.state, "requestedAt") {
    Number(ms, ..) if ms > 0 && ms.floor() == ms => ms
    Null => {
      guard rs_field(turn, "startedAt") is Number(sec, ..) &&
        sec > 0 &&
        sec.floor() == sec else {
        return "unknown"
      }
      sec * 1000 + 999
    }
    _ => return "unknown"
  }

  if latest_at <= start ||
    (
      rs_field(matched.state, "autonomyReturnEventId") is String(event) &&
      rs_field(metric, "source") != Json::string(event)
    ) {
    return "unknown"
  }

  match rs_field(metric, "verdict") {
    String("changes") => return "changes"
    String("lgtm") => ()
    _ => return "unknown"
  }

  let findings = match matched.findings {
    Array(items) => items
    _ => return "unknown"
  }

  let recent : Map[String, (Double, Json)] = Map([])

  for finding in findings {
    guard finding
      is {
        "taskId": String(task_id),
        "worker": String(worker),
        "reviewer": String(author),
        "finding": String(id),
        "at": String(at),
        ..
      } &&
      task_id == task &&
      worker == input.worker &&
      author == reviewer &&
      !id.is_empty() &&
      @timestamp.parse(at) is Some(timestamp) else {
      return "unknown"
    }

    match recent.get(id) {
      Some((prev, _)) if prev == timestamp => return "unknown"
      Some((prev, _)) if prev > timestamp => ()
      _ => recent[id] = (timestamp, finding)
    }
  }

  for _, entry in recent {
    let finding = entry.1
    if rs_field(finding, "decision") != Json::string("rejected") &&
      !(rs_field(finding, "decision") == Json::string("accepted") &&
      rs_field(finding, "resolution") == Json::string("resolved")) {
      return "changes"
    }
  }

  "lgtm"
}

///|
pub async fn review_status(
  input : ReviewStatusInput,
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  let states = @status.state_command(env)
  let matches = rs_matches(states, input)
  guard matches is [matched] else {
    return rs_result(input, "unknown", "unknown", None, None)
  }
  let base = rs_text(matched.candidate, "base")
  let reviewer = rs_text(matched.state, "reviewer")
  let unknown = () => rs_result(input, "unknown", "unknown", reviewer, base)

  if !(matched.pending is Null) {
    return if rs_field(matched.pending, "status") == Json::string("refused") {
      rs_result(input, "failed", "unknown", reviewer, base)
    } else {
      unknown()
    }
  }

  let sent_answer = rs_field(rs_field(matched.state, "sent"), "answer")
  if rs_field(sent_answer, "outcome")
    is String("not_sent" | "invalid" | "unsupported") ||
    rs_field(rs_field(sent_answer, "result"), "isError") is True {
    return rs_result(input, "failed", "unknown", reviewer, base)
  }

  guard reviewer is Some(author) &&
    !author.is_empty() &&
    author != input.worker &&
    base is Some(comparison) &&
    rs_field(matched.state, "sent") is sent &&
    rs_ack(sent, author) &&
    rs_text(sent, "prompt") is Some(prompt) &&
    prompt.contains(input.worker) &&
    prompt.contains(comparison) &&
    prompt.contains(input.head) else {
    return unknown()
  }

  if !(rs_field(matched.state, "reviewProtocol") is Null) {
    if rs_field(matched.state, "reviewProtocol") != Json::number(1) {
      return rs_result(input, "answered", "unknown", reviewer, base)
    }

    let run : Query = (argv, payload) => run_command(env, argv, payload, which~)
    let result = structured_result(run, matched, @env.now().to_double())
    let latest = rs_matches(@status.state_command(env), input)
    if !(latest is [fresh] &&
      fresh.path == matched.path &&
      fresh.state == matched.state &&
      fresh.pending == matched.pending &&
      fresh.findings == matched.findings) {
      return unknown()
    }

    return match result {
      Ok(record) =>
        rs_result(
          input,
          "answered",
          @jsonio.as_text(rs_field(record, "verdict")),
          reviewer,
          base,
        )
      Err(reason) =>
        rs_result(
          input,
          "answered",
          "unknown",
          reviewer,
          base,
          reason=Some(reason),
        )
    }
  }

  let acknowledged_turn = match rs_contents(sent_answer) {
    Some(content) => rs_text(content, "turnId")
    None => None
  }

  let (status, answer) = rs_turn(env, which, author, prompt, acknowledged_turn)
  // A new request may have replaced the one whose delivery was just observed.
  let current = rs_matches(@status.state_command(env), input)
  guard current is [fresh] &&
    fresh.path == matched.path &&
    fresh.state == matched.state &&
    fresh.pending == matched.pending &&
    fresh.findings == matched.findings else {
    return unknown()
  }

  if status != "answered" {
    return rs_result(input, status, "unknown", reviewer, base)
  }

  guard answer is Some((text, turn)) else { return unknown() }

  if !text.contains(comparison) || !text.contains(input.head) {
    return unknown()
  }

  let url = match input.pr {
    Some(pr) => Some(pr)
    None => rs_text(matched.candidate, "prUrl")
  }

  guard url is Some(pr) &&
    rs_repo(pr) is Some(repo) &&
    review_metrics(env) is Some(metrics) else {
    return rs_result(input, "answered", "unknown", reviewer, base)
  }
  let verdict = rs_metric_verdict(
    input,
    matched,
    repo,
    author,
    comparison,
    turn,
    metrics,
    @env.now().to_double(),
  )
  rs_result(input, "answered", verdict, reviewer, base)
}
