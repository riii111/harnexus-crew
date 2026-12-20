///|
priv struct Review {
  task : String
  key : String
  request : Json
  delivery : Json
  base : Json
  head : Json
  url : Json
  current : Array[String]
  matches_head : Bool?
}

///|
fn Review::new(
  task : String,
  key : String,
  target : Json,
  heads : Map[String, String],
) -> Review {
  let request = @jsonio.field(target, "request")
  let version = @jsonio.field(target, "version")
  let url = @jsonio.field(request, "pr")
  let candidates = match url {
    String(pr) => [heads.get_or_default(pr, "")]
    _ => heads.values().to_array()
  }

  // Before a PR is named, a missing candidate prevents ruling out the reviewed version.
  let current = if candidates.contains("") { [] } else { candidates }
  current.sort_by(String::lexical_compare)
  let head = @jsonio.field(version, "head")
  {
    task,
    key,
    request,
    delivery: @jsonio.field(target, "review"),
    base: @jsonio.field(version, "base"),
    head,
    matches_head: matches(head, current),
    url,
    current,
  }
}

///|
fn matches(head : Json, heads : Array[String]) -> Bool? {
  let reviewed = text(head)
  if reviewed == "" || heads.is_empty() || heads.contains("") {
    None
  } else {
    Some(heads.contains(reviewed))
  }
}

///|
fn Review::version_gap(self : Review, gaps : Array[Json]) -> Unit {
  if self.delivery is Null {
    return
  }

  let gap : Map[String, Json] = {
    "scope": "independent_review",
    "task": Json::string(self.task),
    "reviewed": self.head,
  }

  if !(self.url is Null) {
    gap["pr"] = self.url
  }

  match self.matches_head {
    Some(true) => return
    Some(false) => {
      gap["reason"] = "version_changed"
      gap["current"] = Json::array(self.current.map(Json::string))
    }
    None => {
      if text(self.head) != "" && self.url is Null {
        return
      }

      gap["reason"] = "version_unknown"
    }
  }

  gaps.push(Json::object(gap))
}

///|
fn Review::evidence(self : Review, matches : Bool?) -> Json {
  let request = self.request
  {
    "session": self.key,
    "round": @jsonio.field(request, "round"),
    "base": self.base,
    "head": self.head,
    "matchesHead": matches.map(Json::boolean).unwrap_or(Json::null()),
    "return": @jsonio.field(self.delivery, "return"),
    "returnConfirmed": !(@jsonio.field(self.delivery, "basis") is Null),
    "worker": @jsonio.field(request, "worker"),
    "reviewer": @jsonio.field(request, "reviewer"),
    "requestedAt": @jsonio.field(request, "requestedAt"),
    "requestConfirmed": @jsonio.field(request, "requestConfirmed"),
    "turn": @jsonio.field(self.delivery, "turn"),
    "verdict": "not_recorded",
    "source": null,
    "at": null,
    "documentRefs": @jsonio.field(request, "documentRefs"),
    "unreadableDocuments": @jsonio.field(request, "unreadableDocuments"),
    "impact": {
      "topics": @jsonio.field(request, "topics"),
      "conditions": @jsonio.field(request, "conditions"),
    },
  }
}

///|
fn pr_evidence(
  task : String,
  url : String,
  target : Json,
  reviews : Array[Review],
  gaps : Array[Json],
) -> Json {
  let facts = @jsonio.field(target, "pr")
  let head = @jsonio.field(facts, "head")
  let entry : Map[String, Json] = {
    "task": Json::string(task),
    "pr": Json::string(url),
    "observedAt": @jsonio.field(target, "observedAt"),
  }
  let unavailable : Array[String] = []

  if facts is Null {
    unavailable.push("pr")
  } else {
    for
      name in [
        "head", "base", "state", "draft", "mergeState", "reviewDecision", "checks",
        "allChecks", "unresolvedThreads", "reviews",
      ] {
      entry[name] = @jsonio.field(facts, name)
    }

    if @jsonio.field(facts, "reviews") is Null {
      unavailable.push("reviews")
      gaps.push({
        "task": task,
        "pr": url,
        "scope": "pr_review",
        "reason": "unavailable",
      })
    }

    for review in array(@jsonio.field(facts, "reviews")) {
      let status = @jsonio.field(review, "status")
      if status
        is String("approved_outdated" | "approved_commit_unknown" | "dismissed") {
        gaps.push({
          "task": task,
          "pr": url,
          "scope": "pr_review",
          "reason": status,
          "author": @jsonio.field(review, "author"),
          "reviewed": @jsonio.field(review, "commit"),
          "current": head,
        })
      }
    }
  }

  let independent : Array[Json] = []
  let topics : Array[Json] = []
  let materials : Array[Json] = []

  for review in reviews {
    if !(review.url is Null) && review.url != Json::string(url) {
      continue
    }

    let matches = if review.url is Null {
      matches(review.head, [text(head)])
    } else {
      review.matches_head
    }

    independent.push(review.evidence(matches))

    if matches == Some(true) {
      topics.push(@jsonio.field(review.request, "topics"))
    }

    let unreadable = @jsonio.field(review.request, "unreadableDocuments")
    if !array(unreadable).is_empty() {
      materials.push({
        "task": task,
        "pr": url,
        "scope": "review_material",
        "reason": "unreadable",
        "session": review.key,
        "refs": unreadable,
      })
    }
  }

  if !(facts is Null) {
    let missing = ["prerequisite", "protection", "rollout", "spillover"].filter(name => {
        topics
        .iter()
        .all(t => {
          @jsonio.field(@jsonio.field(t, name), "status")
          is (String("not_recorded") | Null)
        })
      },
    )

    if !missing.is_empty() {
      gaps.push({
        "task": task,
        "pr": url,
        "scope": "impact",
        "reason": "not_recorded_for_head",
        "topics": missing,
        "current": head,
      })
    }
  }

  gaps.append(materials)
  entry["independentReviews"] = Json::array(independent)
  entry["unavailable"] = Json::array(unavailable.map(Json::string))
  Json::object(entry)
}
