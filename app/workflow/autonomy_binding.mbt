///|
pub fn recorded_creation_binding(state : Json) -> Json {
  guard state is Object(fields) else { return Json::null() }

  if fields.get("autonomyBound") is Some(value) {
    return match value {
      True | False => value
      _ => Json::null()
    }
  }

  guard fields.get("sent") is Some(Object(sent)) &&
    sent.get("tool") == Some(Json::string("create_thread")) &&
    sent.get("answer") is Some(Object(answer)) &&
    answer.get("outcome") == Some(Json::string("done")) else {
    return Json::null()
  }

  match answer.get("bound") {
    Some(True) => Json::boolean(true)
    Some(False) => Json::boolean(false)
    _ => Json::null()
  }
}
