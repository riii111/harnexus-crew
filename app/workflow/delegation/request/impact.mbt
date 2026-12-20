///|
let impact_topics : Array[String] = [
  "protection", "rollout", "spillover", "prerequisite",
]

///|
/// What the worker found about the effect of merging, kept as written so that it reaches the merge judgement with the reviewed version.
fn parse_impact(value : Json?) -> Json? raise @failure.TaskFailed {
  let members = match value {
    None | Some(Null) => return None
    Some(Object(members)) => members
    Some(_) => @failure.fail("impact must be an object or null")
  }

  refuse_unknown(members, ["topics", "conditions"], "impact")

  match members.get("topics") {
    None => ()
    Some(Object(topics)) => {
      refuse_unknown(topics, impact_topics, "impact.topics")

      for name, topic in topics {
        parse_impact_topic(topic, "impact.topics.\{name}")
      }
    }
    Some(_) => @failure.fail("impact.topics must be an object")
  }

  match members.get("conditions") {
    None => ()
    Some(Array(conditions)) => {
      let ids = conditions.map(parse_impact_condition)
      if ids.length() != unique_count(ids) {
        @failure.fail("impact.conditions must not repeat an id")
      }
    }
    Some(_) => @failure.fail("impact.conditions must be a list")
  }

  Some(Json::object(members))
}

///|
fn parse_impact_topic(
  value : Json,
  name : String,
) -> Unit raise @failure.TaskFailed {
  guard value is Object(topic) else {
    @failure.fail("\{name} must be an object")
  }

  refuse_unknown(topic, ["applies", "basis", "refs"], name)

  // To keep "does not apply" apart from "not looked into", a topic is recorded only with its answer and the grounds for it.
  guard topic.get("applies") is Some(True | False) else {
    @failure.fail("\{name}.applies must be true or false")
  }

  ignore(parse_single_line(topic.get("basis"), "\{name}.basis"))
  parse_impact_refs(topic.get("refs"), "\{name}.refs")
}

///|
fn parse_impact_condition(value : Json) -> String raise @failure.TaskFailed {
  guard value is Object(condition) else {
    @failure.fail("impact.conditions entry must be an object")
  }

  refuse_unknown(
    condition,
    ["id", "when", "owner", "trigger", "done", "refs"],
    "impact.conditions entry",
  )

  let id = parse_single_line(condition.get("id"), "impact.conditions id")

  guard condition.get("when")
    is Some(String("before_merge") | String("after_merge")) else {
    @failure.fail("condition \{id} when must be before_merge or after_merge")
  }

  guard condition.get("owner")
    is Some(String("worker") | String("orchestrator") | String("owner")) else {
    @failure.fail("condition \{id} owner must be worker, orchestrator or owner")
  }

  ignore(parse_single_line(condition.get("trigger"), "condition \{id} trigger"))
  ignore(parse_single_line(condition.get("done"), "condition \{id} done"))
  parse_impact_refs(condition.get("refs"), "condition \{id} refs")

  id
}

///|
fn parse_impact_refs(
  value : Json?,
  name : String,
) -> Unit raise @failure.TaskFailed {
  match value {
    None => ()
    Some(Array(refs)) =>
      for reference in refs {
        ignore(parse_single_line(Some(reference), "\{name} entry"))
      }
    Some(_) => @failure.fail("\{name} must be a list of strings")
  }
}

///|
fn refuse_unknown(
  members : Map[String, Json],
  known : Array[String],
  name : String,
) -> Unit raise @failure.TaskFailed {
  let unknown = []

  for key, _ in members {
    if !known.contains(key) {
      unknown.push(key)
    }
  }

  if !unknown.is_empty() {
    unknown.sort_by(String::lexical_compare)
    @failure.fail("unknown \{name} fields: \{unknown.join(", ")}")
  }
}
