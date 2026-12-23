///|
fn desk_snapshot_matches_report(
  parent : String,
  snapshot : Json,
  record : Json,
) -> Bool {
  guard snapshot
    is {
      "taskId": String(task),
      "workerThreadId": String(worker),
      "reportRevision": Number(revision, ..),
      "questions": Array(questions),
      ..
    } &&
    !task.trim().is_empty() &&
    !worker.trim().is_empty() &&
    revision > 0 &&
    revision <= 2147483647 &&
    revision.to_int().to_double() == revision &&
    @jsonio.field(record, "taskId") == Json::string(task) &&
    @jsonio.field(record, "revision") ==
    @jsonio.field(snapshot, "reportRevision") else {
    return false
  }
  let stored_worker = @jsonio.field(record, "workerThreadId")
  let progress = match stored_worker {
    Null if worker == parent =>
      @jsonio.field(@jsonio.field(record, "parentPayload"), "selfReport")
    String(id) if id == worker => @jsonio.field(record, "workerPayload")
    _ => return false
  }

  let saved = @jsonio.field(progress, "questions")
  guard report_questions(saved) && saved is Array(items) else { return false }

  let visible = items.filter(item => {
    @jsonio.field(item, "recipient") == Json::string("person")
  })

  if visible.length() != questions.length() {
    return false
  }

  let seen : Set[String] = Set([])

  for question in questions {
    guard question
      is {
        "id": String(id),
        "text": String(body),
        "options": Array(options),
        "expiresAt": String(expiry),
        ..
      } &&
      !seen.contains(id) &&
      @timestamp.parse(expiry) is Some(_) &&
      options.all(option => option is String(text) && !text.trim().is_empty()) else {
      return false
    }
    seen.add(id)
    let distinct : Set[String] = Set([])

    for option in options {
      guard option is String(text) && !distinct.contains(text) else {
        return false
      }
      distinct.add(text)
    }

    let matches = visible.filter(item => {
      @jsonio.field(item, "id") == Json::string(id)
    })

    guard matches is [item] &&
      @jsonio.field(item, "text") == Json::string(body) &&
      @jsonio.field(item, "options") is Array(saved_options) &&
      saved_options.map(option => @jsonio.field(option, "text")) == options else {
      return false
    }
  }

  true
}
