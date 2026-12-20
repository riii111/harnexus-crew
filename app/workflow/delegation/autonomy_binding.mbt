///|
pub fn recorded_creation_binding(state : Json) -> Json {
  guard state is Object(fields) else { return Json::null() }

  if fields.get("autonomyBound") is Some(value) {
    return match value {
      True | False => value
      _ => Json::null()
    }
  }

  match fields.get("sent") {
    Some(Object(sent)) => creation_answer_binding(sent)
    _ => Json::null()
  }
}

///|
pub fn creation_answer_binding(record : Map[String, Json]) -> Json {
  guard record.get("tool") == Some(Json::string("create_thread")) &&
    record.get("answer") is Some(Object(answer)) &&
    answer.get("outcome") == Some(Json::string("done")) else {
    return Json::null()
  }

  match answer.get("bound") {
    Some(True) => Json::boolean(true)
    Some(False) => Json::boolean(false)
    _ => Json::null()
  }
}
