///|
async fn draft_candidates(
  run : Query,
  registration : Json,
  task : String,
  launches : Array[Json],
  sessions : Array[Json],
  records : Json,
  watches : Json,
  parent_payload : Json,
) -> Json noraise {
  guard registration is { "active": True, "repositories": Array(repos), .. } else {
    return {
      "status": "unconfirmed",
      "reason": "inactive_or_unavailable_generation",
    }
  }
  guard launches is [launch] &&
    launch
    is {
      "threadId": String(worker),
      "pending": Null,
      "autonomyBound": True,
      "recordConflict": False,
      "statePath": String(path),
      ..
    } &&
    !worker.is_empty() else {
    return { "status": "unconfirmed", "reason": "ambiguous_launch" }
  }
  if sessions
    .filter(s => {
      s is { "kind": "launch", "threadId": String(w), .. } && w == worker
    })
    .length() !=
    1 {
    return { "status": "unconfirmed", "reason": "ambiguous_worker" }
  }
  let record = @jsonio.field(records, path)
  guard record
    is {
      "draftCandidateRequestedAt": Number(start, ..),
      "request": {
        "taskId": String(record_task),
        "draftCandidate": {
          "repository": String(repo),
          "author": String(author),
          "headBranch": String(head_branch),
          "baseBranch": String(base_branch),
          ..
        },
        ..
      },
      ..
    } &&
    record_task == task &&
    start > 0 &&
    repos.any(r => r is String(name) && name.to_lower() == repo.to_lower()) else {
    return {
      "status": "unconfirmed",
      "reason": "permission_or_launch_time_unavailable",
    }
  }
  guard watches is { "prs": Array(entries), .. } &&
    entries.all(e => {
      e is { "pr": String(_), "worker": String(_), "status": String(_), .. }
    }) else {
    return { "status": "unconfirmed", "reason": "watch_unavailable" }
  }
  let owned = entries.filter(e => {
    @jsonio.field(e, "worker") == Json::string(worker)
  })
  let seen : Set[String] = Set([])
  let results : Array[Json] = []
  let matches : Array[String] = []
  let mut uncertain = false
  for entry in owned {
    let url = @jsonio.as_text(@jsonio.field(entry, "pr"))
    let key = url.to_lower()
    if seen.contains(key) ||
      entries
      .filter(e => @jsonio.as_text(@jsonio.field(e, "pr")).to_lower() == key)
      .length() !=
      1 {
      uncertain = true
      results.push({
        "url": Json::string(url),
        "status": "unconfirmed",
        "reason": "ambiguous_watch",
      })
      continue
    }
    seen.add(key)
    if !(@jsonio.field(entry, "handingOver") is False) {
      uncertain = true
      results.push({
        "url": Json::string(url),
        "status": "unconfirmed",
        "reason": "watch_handover_unconfirmed",
      })
      continue
    }
    if !(@jsonio.field(entry, "status") is String("watching" | "draft")) {
      uncertain = true
      results.push({
        "url": Json::string(url),
        "status": "unconfirmed",
        "reason": "watch_inactive",
      })
      continue
    }
    if !@pull_request.authorized_url(url, [repo]) {
      results.push({
        "url": Json::string(url),
        "status": "excluded",
        "reason": "repository_mismatch",
      })
      continue
    }
    let fields = "url,state,isDraft,author,createdAt,headRefName,baseRefName,headRefOid,headRepository,headRepositoryOwner"
    let argv = ["gh", "pr", "view", url, "--json", fields]
    let first = run(argv, None) catch { _ => Json::null() }
    guard first
      is {
        "url": String(actual),
        "state": String(state),
        "isDraft": True
        | False as draft,
        "author": { "login": String(login), .. },
        "createdAt": String(created),
        "headRefName": String(head),
        "baseRefName": String(base),
        "headRefOid": String(sha),
        "headRepository": { "name": String(head_repo), .. },
        "headRepositoryOwner": { "login": String(head_owner), .. },
        ..
      } &&
      @timestamp.parse(created) is Some(created_at) &&
      commit_id(Json::string(sha)) else {
      uncertain = true
      results.push({
        "url": Json::string(url),
        "status": "unconfirmed",
        "reason": "pr_details_unavailable",
      })
      continue
    }
    let mismatch = if actual.to_lower() != key {
      "url_mismatch"
    } else if state != "OPEN" || !(draft is True) {
      "not_open_draft"
    } else if login.to_lower() != author.to_lower() {
      "author_mismatch"
    } else if (created_at + 1) * 1000 <= start {
      "created_before_launch"
    } else if head != head_branch {
      "head_branch_mismatch"
    } else if base != base_branch {
      "base_branch_mismatch"
    } else if "\{head_owner}/\{head_repo}".to_lower() != repo.to_lower() {
      "head_repository_mismatch"
    } else {
      ""
    }
    if !mismatch.is_empty() {
      results.push({
        "url": Json::string(url),
        "status": "excluded",
        "reason": Json::string(mismatch),
      })
      continue
    }
    if created_at * 1000 <= start {
      uncertain = true
      results.push({
        "url": Json::string(url),
        "status": "unconfirmed",
        "reason": "creation_time_precision",
      })
      continue
    }
    let review_problem = candidate_review_problem(
      sessions, task, worker, url, sha,
    )
    if !review_problem.is_empty() {
      uncertain = true
      results.push({
        "url": Json::string(url),
        "status": "unconfirmed",
        "reason": Json::string(review_problem),
      })
      continue
    }
    matches.push(url)
    results.push({
      "url": Json::string(url),
      "status": "candidate",
      "head": Json::string(sha),
    })
  }
  let selection = @jsonio.field(parent_payload, "expectedPullRequests")
  let comparison = match (matches, selection) {
    ([url], [String(selected)]) if !uncertain =>
      Json::string(
        if url.to_lower() == selected.to_lower() {
          "match"
        } else {
          "different"
        },
      )
    _ => Json::string("unconfirmed")
  }
  {
    "status": if uncertain {
      "unconfirmed"
    } else if matches.length() == 1 {
      "unique"
    } else if matches.is_empty() {
      "none"
    } else {
      "ambiguous"
    },
    "candidates": Json::array(results),
    "comparison": comparison,
  }
}

///|
fn candidate_review_problem(
  sessions : Array[Json],
  task : String,
  worker : String,
  url : String,
  head : String,
) -> String {
  let key = url.to_lower()
  if sessions.any(s => {
      s is { "kind": "review", "taskId": String(t), "prUrl": String(pr), .. } &&
      t == task &&
      pr.to_lower() == key &&
      @jsonio.field(s, "workerThreadId") != Json::string(worker)
    }) {
    return "review_worker_mismatch"
  }
  if !sessions.any(s => {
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
        (@jsonio.field(s, "prUrl") is String(pr) && pr.to_lower() == key)
      )
    }) {
    return "fixed_head_unavailable"
  }
  ""
}

///|
fn candidate_watch_snapshot(
  watches : Json,
  sessions : Json,
  task : String?,
) -> Json {
  guard watches is { "prs": Array(entries), .. } else { return Json::null() }
  guard task is Some(id) && sessions is { "sessions": Array(items), .. } else {
    return Json::null()
  }
  let workers = items.filter(s => {
    s is { "kind": "launch", "taskId": String(t), .. } && t == id
  })
  guard workers is [{ "threadId": String(worker), .. }] else {
    return Json::null()
  }
  let urls : Set[String] = Set([])
  for entry in entries {
    if @jsonio.field(entry, "worker") == Json::string(worker) &&
      @jsonio.field(entry, "pr") is String(url) {
      urls.add(url.to_lower())
    }
  }
  let snapshot = entries
    .filter(e => {
      @jsonio.field(e, "worker") == Json::string(worker) ||
      (@jsonio.field(e, "pr") is String(url) && urls.contains(url.to_lower()))
    })
    .map(e => {
      Json::array([
        @jsonio.field(e, "pr"),
        @jsonio.field(e, "worker"),
        @jsonio.field(e, "status"),
        @jsonio.field(e, "handingOver"),
      ])
    })
  snapshot.sort_by((a, b) => {
    String::lexical_compare(a.stringify(), b.stringify())
  })
  Json::array(snapshot)
}
