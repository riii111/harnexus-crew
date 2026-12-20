///|
fn submitted_reviews(
  data : Json,
  head : String,
) -> Json raise @failure.TaskFailed {
  guard @jsonio.field(data, "reviews") is Array(items) &&
    !truthy(@jsonio.field(data, "truncated")) else {
    @failure.fail("PR reviews unavailable")
  }
  let positions : Map[String, Int32] = Map([])
  let latest : Array[Json] = []

  for item in items {
    guard item
      is { "author": author, "state": String(state), "commitOid": commit, .. } &&
      author is (Null | String(_)) &&
      commit is (Null | String(_)) else {
      @failure.fail("invalid PR review")
    }

    let status = match state {
      "APPROVED" =>
        match commit {
          Null => "approved_commit_unknown"
          String(oid) if oid == head => "approved_current"
          _ => "approved_outdated"
        }
      "DISMISSED" | "CHANGES_REQUESTED" => state.to_lower()
      _ => continue
    }

    let review : Json = {
      "author": author,
      "status": @json.to_json(status),
      "commit": commit,
      "submittedAt": @jsonio.field(item, "submittedAt"),
    }

    // Anonymous reviews cannot be attributed to the same person.
    if author is String(name) && positions.get(name) is Some(index) {
      latest[index] = review
    } else {
      if author is String(name) {
        positions[name] = latest.length()
      }

      latest.push(review)
    }
  }

  Json::array(latest)
}
