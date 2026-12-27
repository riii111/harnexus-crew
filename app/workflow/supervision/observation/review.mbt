///|
fn unreadable(refs : Json) -> Json {
  guard refs is Array(paths) else { return Json::null() }
  Json::array(
    paths.filter(p => {
      p is String(path) && path.has_prefix("/") && !@store.is_readable(path)
    }),
  )
}

///|
fn topics(impact : Json) -> Json {
  let recorded = field(impact, "topics")
  let result : Map[String, Json] = Map([])

  for name in ["protection", "rollout", "spillover", "prerequisite"] {
    let topic = field(recorded, name)
    result[name] = match field(topic, "applies") {
      True | False as applies =>
        {
          "status": if applies is True {
            Json::string("applies")
          } else {
            Json::string("not_applicable")
          },
          "basis": field(topic, "basis"),
          "refs": optional(topic, "refs", []),
        }
      _ => { "status": "not_recorded" }
    }
  }

  Json::object(result)
}

///|
async fn review_request(
  source : Source,
  s : Json,
  settled : Array[Json],
) -> Json raise @failure.TaskFailed {
  let impact = field(s, "impact")
  let conditions : Array[Json] = []

  if field(impact, "conditions") is Array(items) {
    for item in items {
      guard item is { "id": String(id), .. } else {
        @failure.fail("invalid recorded condition")
      }
      let accepted = settled.contains(Json::string(id))

      let refs = match field(item, "refs") {
        Array(a) => a.filter(r => r is String(_))
        _ => []
      }

      let observed = []

      if !accepted {
        for reference in refs {
          if reference is String(url) &&
            (@pull_request.pr_reference(
              source.run,
              url,
              source.repositories,
              (source.clock)(),
            ) catch {
              _ => @failure.fail("PR reference unavailable")
            })
            is Some(result) {
            observed.push(result)
          }
        }
      }

      conditions.push({
        "id": Json::string(id),
        "when": field(item, "when"),
        "owner": field(item, "owner"),
        "trigger": field(item, "trigger"),
        "done": field(item, "done"),
        "refs": Json::array(refs),
        "accepted": @json.to_json(accepted),
        "observed": Json::array(observed),
      })
    }
  }

  let docs = field(s, "documentRefs")
  let refs = if strings(docs) { docs } else { Json::null() }
  let round = field(s, "round")
  let pr = field(s, "prUrl")
  {
    "reviewer": field(s, "threadId"),
    "worker": field(s, "workerThreadId"),
    "requestedAt": field(s, "requestedAt"),
    "firstRequestedAt": field(s, "firstRequestedAt"),
    "requestConfirmed": @json.to_json(
      field(s, "autonomyBound") is True && field(s, "pending") is Null,
    ),
    "round": if integer(round) {
      round
    } else {
      Json::null()
    },
    "pr": if pr is String(_) {
      pr
    } else {
      Json::null()
    },
    "documentRefs": refs,
    "unreadableDocuments": unreadable(refs),
    "topics": topics(impact),
    "conditions": Json::array(conditions),
  }
}

///|
fn review_judgement(
  s : Json,
  turn : Json,
  accepted : Array[Json],
  automatic : Bool,
) -> Json {
  let delivery = optional(s, "returnDelivery", {
    "status": "not_applicable",
    "reason": "legacy_request",
  })

  let (status, reason) = match delivery {
    { "status": String(status), .. } => (status, field(delivery, "reason"))
    _ => ("unverifiable", Json::string("state_invalid"))
  }

  let event = field(delivery, "eventId")

  let same_version = (item : Json) => {
    field(item, "base") == field(s, "base") &&
    field(item, "head") == field(s, "head")
  }

  let completed = turn == Json::string("completed")
  let basis : Json = if !completed {
    null
  } else {
    match status {
      "not_applicable" if accepted.any(same_version) => "legacy"
      "processed" if automatic => "automatic"
      "processed" | "no_record" if event is String(_) &&
        accepted.any(item => {
          same_version(item) &&
          field(item, "reviewer") == field(s, "threadId") &&
          field(item, "returnEventId") == event
        }) => "manual"
      _ => null
    }
  }

  let result : Map[String, Json] = {
    "return": Json::string(status),
    "turn": turn,
    "basis": basis,
    "automaticMatch": @json.to_json(status == "processed" && completed),
    "reconcile": @json.to_json(
      !["processed", "no_record", "not_applicable"].contains(status),
    ),
  }

  if reason is String(_) {
    result["reason"] = reason
  }

  Json::object(result)
}
