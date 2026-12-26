///|
fn review_metrics(env : @environment.Env) -> Array[Json]? {
  let root = env.get("XDG_STATE_HOME").unwrap_or(env.home() + "/.local/state")
  guard root.has_prefix("/") else { return None }
  let contents = @store.read_regular_text(
    root + "/review-metrics/reviews.jsonl",
  ) catch {
    _ => return None
  }
  let records = []

  for line in contents.split("\n") {
    if line.is_empty() {
      continue
    }

    let record = @json.parse(line) catch { _ => return None }
    guard record
      is {
        "repo": String(_),
        "manager": String(_),
        "task": String(_),
        "reviewer": String(_),
        ..
      } else {
      return None
    }
    records.push(record)
  }

  Some(records)
}

///|
fn commit_id(value : Json) -> Bool {
  value is String(id) &&
  id.length() == 40 &&
  id.iter().all(c => c.is_ascii_digit() || (c >= 'a' && c <= 'f'))
}

///|
fn verdict_for(
  task : Json,
  url : String,
  review : Json,
  metrics : Array[Json]?,
  now : Double,
) -> Result[Json, String] {
  guard review
    is {
      "requestConfirmed": true,
      "turn": "completed",
      "reviewer": String(reviewer),
      "worker": String(worker),
      "requestedAt": Number(start, ..),
      "round": Number(round, ..),
      "base": base,
      "head": head,
      "documentRefs": Array([String(manager), ..]),
      ..
    } &&
    start > 0 &&
    start.floor() == start &&
    round > 0 &&
    !reviewer.trim().is_empty() &&
    worker != reviewer &&
    !manager.trim().is_empty() &&
    commit_id(base) &&
    commit_id(head) else {
    return Err("request_unconfirmed")
  }
  guard review is { "return": "processed", .. } ||
    review is { "return": "no_record", "returnConfirmed": true, .. } else {
    return Err("return_unconfirmed")
  }
  guard metrics is Some(records) else { return Err("metrics_unavailable") }
  let mut result = None
  let sources : Set[String] = Set([])

  for record in records {
    guard record
      is {
        "repo": String(repo),
        "manager": String(origin),
        "task": id,
        "reviewer": String(author),
        ..
      } &&
      id == task &&
      origin == manager &&
      reviewer == author &&
      @pull_request.authorized_url(url, [repo]) else {
      continue
    }
    guard record
      is {
        "at": Number(at, ..),
        "source": String(source),
        "verdict": String("lgtm" | "changes" | "pending"),
        ..
      } &&
      at > 0 &&
      at == at.floor() &&
      at <= now &&
      !source.trim().is_empty() else {
      return Err("invalid_verdict")
    }

    // A repeated request can have the same reviewer and commits as an earlier round.
    if sources.contains(source) || at == start {
      return Err("ambiguous_verdict")
    }

    sources.add(source)

    if at < start {
      continue
    }

    if result is Some(_) {
      return Err("ambiguous_verdict")
    }

    if @jsonio.field(record, "base") != base ||
      @jsonio.field(record, "head") != head {
      return Err("verdict_version_mismatch")
    }

    result = Some(record)
  }

  match result {
    Some(record) => Ok(record)
    None => Err("verdict_missing")
  }
}

///|
async fn attach_verdicts(
  evidence : Array[Json],
  metrics : Array[Json]?,
  now : Double,
  gaps : Array[Json],
  run : Query,
  files : Json,
  read_states : () -> Json raise @failure.TaskFailed,
  recheck : async () -> Json raise @failure.TaskFailed,
) -> Unit raise @failure.TaskFailed {
  let mut checked = None

  for entry in evidence {
    guard entry
      is {
        "task": task,
        "pr": String(url),
        "independentReviews": Array(reviews),
        ..
      } else {
      continue
    }

    if reviews.is_empty() {
      gaps.push({
        "scope": "independent_review",
        "task": task,
        "pr": url,
        "reason": "request_missing",
      })
    }

    for review in reviews {
      guard review is Object(fields) &&
        @jsonio.field(review, "matchesHead") is True else {
        continue
      }

      let matched = monitor_review_match(files, task, review)
      let verdict = match matched {
        Some(item) if !(@jsonio.field(item.state, "reviewProtocol") is Null) =>
          if @jsonio.field(review, "requestConfirmed") is True &&
            @jsonio.field(review, "turn") == Json::string("completed") &&
            @jsonio.field(review, "return") == Json::string("processed") {
            let (snapshot, latest) = match checked {
              Some(pair) => pair
              None => {
                let snapshot = recheck() catch { _ => Json::null() }
                let pair = (snapshot, read_states())
                checked = Some(pair)
                pair
              }
            }

            match monitor_review_match(latest, task, review) {
              Some(fresh) if fresh.path == item.path &&
                fresh.state == item.state &&
                fresh.pending == item.pending &&
                fresh.findings == item.findings &&
                @jsonio.field(review, "round") ==
                @jsonio.field(item.state, "autonomyReturnRound") &&
                @jsonio.field(review, "requestedAt") ==
                @jsonio.field(item.state, "requestedAt") =>
                structured_result(run, item, now, rechecked=snapshot)
              _ => Err("request_changed")
            }
          } else {
            Err("return_unconfirmed")
          }
        None if files is Object(_) => Err("request_unconfirmed")
        _ => verdict_for(task, url, review, metrics, now)
      }

      match verdict {
        Ok(record) =>
          for key in ["verdict", "source", "at"] {
            fields[key] = @jsonio.field(record, key)
          }
        Err(reason) =>
          gaps.push({
            "scope": "independent_review",
            "task": task,
            "pr": url,
            "session": @jsonio.field(review, "session"),
            "reason": reason,
          })
      }
    }
  }
}
