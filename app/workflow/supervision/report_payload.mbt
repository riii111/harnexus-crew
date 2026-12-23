///|
fn report_fields(value : Json, allowed : Array[String]) -> Bool {
  guard value is Object(fields) else { return false }
  fields.keys().all(key => allowed.contains(key))
}

///|
fn report_text(value : Json) -> Bool {
  value is String(text) && !text.trim().is_empty()
}

///|
fn report_text_array(value : Json) -> Bool {
  value is Array(items) && items.all(report_text)
}

///|
fn report_questions(value : Json) -> Bool {
  guard value is Array(items) else { return false }
  let ids : Set[String] = Set([])

  for item in items {
    guard report_fields(item, ["id", "recipient", "kind", "text", "options"]) &&
      item
      is {
        "id": String(id),
        "recipient": String(recipient),
        "kind": String(kind),
        "text": String(body),
        "options": Array(options),
        ..
      } &&
      !id.trim().is_empty() &&
      ["person", "coordinator"].contains(recipient) &&
      ["decision", "action"].contains(kind) &&
      !body.trim().is_empty() &&
      !ids.contains(id) &&
      options.all(option => {
        report_fields(option, ["text", "recommended"]) &&
        option is { "text": String(text), .. } &&
        !text.trim().is_empty() &&
        option is Object(fields) &&
        fields.get("recommended") is (None | Some(True) | Some(False))
      }) else {
      return false
    }
    ids.add(id)
  }

  true
}

///|
fn report_progress_fields(value : Json, repositories : Array[String]) -> Bool {
  let fields = [
    "progress", "artifacts", "validation", "blocker", "nextActor", "claimed", "complete",
    "questions", "pullRequests", "heads", "researchResult", "implementation",
  ]
  guard report_fields(value, fields) &&
    value
    is {
      "progress": String(progress),
      "artifacts": Array(_),
      "validation": Array(_),
      "blocker": String(_),
      "nextActor": String(actor),
      "claimed": String(claimed),
      "complete": True
      | False,
      "questions": Array(_),
      "pullRequests": Array(prs),
      "heads": Object(heads),
      ..
    } &&
    !progress.trim().is_empty() &&
    !claimed.trim().is_empty() &&
    ["person", "coordinator", "worker", "none", "unknown"].contains(actor) &&
    report_text_array(@jsonio.field(value, "artifacts")) &&
    report_text_array(@jsonio.field(value, "validation")) &&
    report_questions(@jsonio.field(value, "questions")) &&
    prs.all(pr => {
      pr is String(url) && @pull_request.authorized_url(url, repositories)
    }) else {
    return false
  }
  let seen : Set[String] = Set([])

  for pr in prs {
    let url = @jsonio.as_text(pr).to_lower()
    if seen.contains(url) {
      return false
    }

    seen.add(url)
  }

  if heads.length() != prs.length() {
    return false
  }

  let result = @jsonio.field(value, "researchResult")
  if !(result is Null) && !report_research_result(result) {
    return false
  }

  let implementation = @jsonio.field(value, "implementation")
  if !(implementation is Null) &&
    !report_implementation(implementation, repositories, false) {
    return false
  }

  let head_urls : Set[String] = Set([])

  for key, head in heads {
    let canonical = key.to_lower()
    if !seen.contains(canonical) ||
      head_urls.contains(canonical) ||
      !commit_id(head) {
      return false
    }

    head_urls.add(canonical)
  }

  true
}

///|
fn report_parent_payload(
  value : Json,
  repositories : Array[String],
  parent_only : Bool,
) -> Bool {
  guard report_fields(value, [
      "title", "goal", "target", "expectedPullRequests", "selfReport", "researchAssessment",
      "implementationTarget", "expectedHeads",
    ]) &&
    value
    is {
      "title": String(title),
      "goal": String(goal),
      "target": String(target),
      "expectedPullRequests": Array(prs),
      ..
    } &&
    !title.trim().is_empty() &&
    !goal.trim().is_empty() &&
    ["research", "implementation", "draft_pr", "merge"].contains(target) &&
    prs.all(pr => {
      pr is String(url) && @pull_request.authorized_url(url, repositories)
    }) else {
    return false
  }
  let seen : Set[String] = Set([])

  for pr in prs {
    let url = @jsonio.as_text(pr).to_lower()
    if seen.contains(url) {
      return false
    }

    seen.add(url)
  }

  let assessment = @jsonio.field(value, "researchAssessment")
  if !(assessment is Null) && !report_research_assessment(assessment) {
    return false
  }

  let implementation = @jsonio.field(value, "implementationTarget")
  if !(implementation is Null) &&
    !report_implementation(implementation, repositories, true) {
    return false
  }

  let expected_heads = @jsonio.field(value, "expectedHeads")
  if !(expected_heads is Null) && !report_heads_match(expected_heads, prs) {
    return false
  }

  let own = @jsonio.field(value, "selfReport")

  if parent_only {
    own is Null || report_progress_fields(own, repositories)
  } else {
    own is Null
  }
}

///|
fn report_value(value : Json, key : String, fallback : Json) -> Json {
  match @jsonio.field(value, key) {
    Null => fallback
    found => found
  }
}

///|
fn report_target_allowed(target : Json, request : Json) -> Bool {
  let allowed = @jsonio.field(request, "completionTarget")
  let research_only = @jsonio.field(request, "documentRefs") is Array(refs) &&
    refs.any(reference => {
      reference is String(path) && path.has_suffix("/references/research.md")
    })
  !(research_only && target != Json::string("research")) &&
  !(target == Json::string("merge") && allowed != Json::string("merge")) &&
  !(target == Json::string("draft_pr") &&
  !(allowed is String("draft_pr" | "merge"))) &&
  allowed is String("implementation" | "draft_pr" | "merge")
}

///|
fn report_verified(
  parent : Json,
  progress : Json,
  observed : Array[Json],
) -> Bool {
  guard @jsonio.field(parent, "target") == Json::string("draft_pr") &&
    @jsonio.field(progress, "complete") is True &&
    report_text(@jsonio.field(progress, "claimed")) &&
    @jsonio.field(progress, "validation") is Array(validation) &&
    !validation.is_empty() &&
    @jsonio.field(progress, "heads") is Object(heads) &&
    @jsonio.field(parent, "expectedPullRequests") is Array(expected) &&
    !expected.is_empty() &&
    @jsonio.field(progress, "pullRequests") is Array(claimed) &&
    expected.length() == claimed.length() &&
    observed.length() == expected.length() &&
    expected.all(url => {
      claimed.any(item => {
        @jsonio.as_text(item).to_lower() == @jsonio.as_text(url).to_lower()
      })
    }) else {
    return false
  }
  let expected_urls : Set[String] = Set([])

  for url in expected {
    expected_urls.add(@jsonio.as_text(url).to_lower())
  }

  let claimed_urls : Set[String] = Set([])

  for url in claimed {
    claimed_urls.add(@jsonio.as_text(url).to_lower())
  }

  if expected_urls.length() != expected.length() ||
    claimed_urls.length() != claimed.length() ||
    heads.length() != claimed.length() {
    return false
  }

  expected.all(url => {
    let canonical = @jsonio.as_text(url).to_lower()

    let matches = observed.filter(item => {
      @jsonio.as_text(@jsonio.field(item, "url")).to_lower() == canonical
    })

    guard matches is [item] &&
      @jsonio.field(item, "observation")
      is {
        "pr": {
          "head": String(head),
          "state": "OPEN",
          "draft": True,
          "unresolvedThreads": Number(0, ..),
          "checks": {
            "required": Number(required, ..),
            "passed": Number(passed, ..),
            "pending": Number(0, ..),
            "failed": Number(0, ..),
            ..
          },
          ..
        },
        ..
      } &&
      required > 0 &&
      required == passed &&
      @jsonio.field(item, "review")
      is {
        "status": "answered",
        "verdict": "lgtm",
        "head": String(review_head),
        ..
      } &&
      review_head == head else {
      return false
    }
    let matching_heads = heads
      .iter()
      .filter(fn(entry) { entry.0.to_lower() == canonical })
      .collect()
    matching_heads is [(_, value)] && value == Json::string(head)
  })
}
