///|
fn review_return_event_id(
  parent~ : String,
  generation~ : String,
  task~ : String,
  worker~ : String,
  round~ : Int32,
  base~ : String,
  head~ : String,
) -> String {
  let bound = Json::array([
    Json::string(parent),
    Json::string(generation),
    Json::string(task),
    Json::string(worker),
    Json::number(round.to_double()),
    Json::string(base),
    Json::string(head),
  ])
  "crew-return-\{@store.sha256_hex(bound.stringify())}"
}

///|
/// The latest round a review record holds, or 0 for a record made before rounds were kept.
fn recorded_return_round(record : Json) -> Int32 {
  match record {
    Object({ "autonomyReturnRound": Number(round, ..), .. }) => round.to_int()
    _ => 0
  }
}

///|
/// What the host's delivery history says about the return of one review request.
pub async fn review_return_delivery(
  env : @environment.Env,
  directory : String,
  shown : Map[String, Json]?,
  pick : (Map[String, Json]?, Map[String, Json]?) -> Map[String, Json]?,
  history : async (String) -> Json? noraise,
  read_return~ : async (Json) -> Json? noraise = _ => None,
) -> Json raise @failure.TaskFailed {
  if @environment.parse_declared_environment(env)
    is Some({ environment: Cloud, .. }) {
    return not_applicable("cloud")
  }

  let expected = match expect_return(env, directory, shown, pick) {
    Expected(expected) => expected
    Settled(answer) => return answer
  }

  let receipts = if expected.structured {
    read_return({
      "parentThreadId": Json::string(expected.parent),
      "generation": Json::string(expected.generation),
      "eventId": Json::string(expected.return_event),
    })
  } else {
    history(expected.parent)
  }

  // To keep a result of an earlier request from being shown for a later one, the records are read again after the history.
  let current = match expect_return(env, directory, shown, pick) {
    Expected(current) => current
    Settled(_) => return unverifiable(expected.return_event, "request_changed")
  }

  if current != expected {
    return unverifiable(expected.return_event, "request_changed")
  }

  if expected.structured {
    return match_structured_receipt(expected, receipts)
  }

  match receipts {
    Some(Array(entries)) => match_receipts(expected, entries)
    _ => unverifiable(expected.return_event, "history_unavailable")
  }
}

///|
#derive(Eq)
priv struct ExpectedReturn {
  parent : String
  generation : String
  worker : String
  reviewer : String
  request_event : String
  return_event : String
  task : String
  base : String
  head : String
  structured : Bool
  /// Every record the expectation was read from, so a change to any of them shows.
  records : Json
}

///|
priv enum Expectation {
  Expected(ExpectedReturn)
  Settled(Json)
}

///|
fn expect_return(
  env : @environment.Env,
  directory : String,
  shown : Map[String, Json]?,
  pick : (Map[String, Json]?, Map[String, Json]?) -> Map[String, Json]?,
) -> Expectation raise @failure.TaskFailed {
  let review = @store.read_records(directory)
  let state = members_of(review.state)
  let pending = members_of(review.pending)
  let picked = pick(pending, state)

  // To keep the result beside the version it belongs to, a request that differs from the one the caller read is not looked up.
  if picked.map(Json::object) != shown.map(Json::object) {
    return Settled(
      Json::object({
        "status": Json::string("unverifiable"),
        "reason": Json::string("request_changed"),
      }),
    )
  }

  guard picked is Some(request) else {
    return Settled(not_applicable("no_request"))
  }
  guard request.get("autonomyGeneration") is Some(String(generation)) else {
    return Settled(not_applicable("manual_review"))
  }
  guard request.get("autonomyReturnEventId") is Some(String(return_event)) else {
    return Settled(not_applicable("legacy_request"))
  }

  // A refused first turn never ran, so no return is expected from it.
  if request.get("status") == Some(Json::string("refused")) {
    return Settled(not_applicable("refused_request"))
  }

  guard request.get("parentThreadId") is Some(String(parent)) &&
    request.get("autonomyEventId") is Some(String(request_event)) &&
    request.get("candidate")
    is Some(
      Object(
        {
          "taskId": String(task),
          "projectId": String(project),
          "workerChatId": String(worker),
          "base": String(base),
          "head": String(head),
          ..
        }
      )
    ) &&
    return_event ==
    review_return_event_id(
      parent~,
      generation~,
      task~,
      worker~,
      round=recorded_return_round(Json::object(request)),
      base~,
      head~,
    ) else {
    return Settled(unverifiable(return_event, "record_invalid"))
  }

  let reviewer = match (state, request.get("threadId")) {
    (Some({ "reviewer": String(reviewer), .. }), _) => reviewer
    (_, Some(String(reviewer))) => reviewer
    _ => return Settled(unverifiable(return_event, "reviewer_unknown"))
  }

  let launch = @store.read_records(
    @store.state_directory(env.state_root(), "launch", "\{project}\n\{task}"),
  )
  guard launch.pending is None &&
    launch.state
    is Some(
      Object(
        {
          "parentThreadId": String(launched_by),
          "autonomyGeneration": String(launched_in),
          "threadId": String(launched),
          ..
        }
      )
    ) &&
    launched_by == parent &&
    launched_in == generation &&
    launched == worker &&
    worker != parent &&
    reviewer != worker &&
    reviewer != parent else {
    return Settled(unverifiable(return_event, "delegation_unconfirmed"))
  }

  Expected({
    parent,
    generation,
    worker,
    reviewer,
    request_event,
    return_event,
    task,
    base,
    head,
    structured: request.get("reviewProtocol") == Some(Json::number(1)),
    records: Json::array([
      review.loaded,
      review.pending.unwrap_or(Json::null()),
      launch.loaded,
    ]),
  })
}

///|
fn match_receipts(expected : ExpectedReturn, entries : Array[Json]) -> Json {
  let mut returned : String? = None
  let mut requested = false

  for entry in entries {
    guard entry
      is Object(
        {
          "generation": String(generation),
          "eventId": String(event),
          "caller": String(caller),
          "kind": String(kind),
          "outcome": String(outcome),
          ..
        }
      ) else {
      return unverifiable(expected.return_event, "history_unavailable")
    }

    if generation != expected.generation {
      continue
    }

    if event == expected.return_event {
      if returned is Some(_) || caller != expected.reviewer || kind != "event" {
        return unverifiable(expected.return_event, "receipt_mismatch")
      }

      returned = Some(outcome)
    } else if event == expected.request_event &&
      caller == expected.worker &&
      (kind == "delegate" || kind == "continue") {
      requested = true
    }
  }

  let status = match returned {
    Some("done") => "processed"
    Some("pending") => "pending"
    Some("not_sent") => "not_sent"
    Some("unknown") => "unknown"
    Some(_) =>
      return unverifiable(expected.return_event, "outcome_unrecognized")
    // The history keeps only the newest receipts, so a missing return is proven only while the request's own receipt is still listed.
    None if requested => "no_record"
    None => return unverifiable(expected.return_event, "history_out_of_range")
  }

  Json::object({
    "status": Json::string(status),
    "eventId": Json::string(expected.return_event),
  })
}

///|
fn members_of(record : Json?) -> Map[String, Json]? {
  match record {
    Some(Object(members)) => Some(members)
    _ => None
  }
}

///|
fn not_applicable(reason : String) -> Json {
  Json::object({
    "status": Json::string("not_applicable"),
    "reason": Json::string(reason),
  })
}

///|
fn unverifiable(event : String, reason : String) -> Json {
  Json::object({
    "status": Json::string("unverifiable"),
    "eventId": Json::string(event),
    "reason": Json::string(reason),
  })
}

///|
fn match_structured_receipt(expected : ExpectedReturn, result : Json?) -> Json {
  guard result is Some(value) &&
    @jsonio.field(value, "parentThreadId") == Json::string(expected.parent) &&
    @jsonio.field(value, "generation") == Json::string(expected.generation) &&
    @jsonio.field(value, "eventId") == Json::string(expected.return_event) &&
    @jsonio.field(value, "requestEventId") ==
    Json::string(expected.request_event) &&
    @jsonio.field(value, "workerThreadId") == Json::string(expected.worker) &&
    @jsonio.field(value, "reviewerThreadId") == Json::string(expected.reviewer) &&
    @jsonio.field(value, "taskId") == Json::string(expected.task) &&
    @jsonio.field(value, "base") == Json::string(expected.base) &&
    @jsonio.field(value, "head") == Json::string(expected.head) &&
    @jsonio.field(value, "verdict") is String("lgtm" | "changes" | "pending") else {
    return unverifiable(expected.return_event, "verdict_unavailable")
  }

  let status = match @jsonio.field(value, "deliveryOutcome") {
    String("done") => "processed"
    String("pending") => "pending"
    String("not_sent") => "not_sent"
    String("unknown") => "unknown"
    _ => return unverifiable(expected.return_event, "delivery_unavailable")
  }

  {
    "status": Json::string(status),
    "eventId": Json::string(expected.return_event),
  }
}
