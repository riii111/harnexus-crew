///|
test "structured projects take priority even when empty, then projects and text are tried" {
  for
    (input, expected) in [
      (
        "{\"structuredContent\":{\"projects\":[{\"projectId\":\"a\"}]},\"projects\":[{\"projectId\":\"b\"}]}",
        "[{\"projectId\":\"a\"}]",
      ),
      (
        "{\"projects\":[{\"projectId\":\"b\"}],\"content\":[{\"type\":\"text\",\"text\":\"{\\\"projects\\\":[1,2]}\"}]}",
        "[{\"projectId\":\"b\"}]",
      ),
      (
        "{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"projects\\\":[1,2]}\"}]}",
        "[1,2]",
      ),
      (
        "{\"content\":[{\"type\":\"text\",\"text\":\"nope\"},{\"type\":\"text\",\"text\":\"{\\\"projects\\\":[3]}\"}]}",
        "[3]",
      ),
      ("{\"structuredContent\":{\"projects\":3},\"projects\":[9]}", "[9]"),
      ("{\"structuredContent\":{\"projects\":[]},\"projects\":[9]}", "[]"),
      (
        "{\"content\":[{\"type\":\"image\",\"text\":\"{\\\"projects\\\":[1]}\"},{\"type\":\"text\",\"text\":5},{\"type\":\"text\",\"text\":\"{\\\"projects\\\":[2]}\"}]}",
        "[2]",
      ),
    ] {
    let actual = projects_of(input)
    assert_eq((input, actual), (input, expected))
  }
}

///|
test "a result without a projects list holds no projects" {
  assert_eq(projects_of("{\"projects\":[1]}"), "[1]")

  assert_eq(projects_in(None), [])

  for text in ["null", "[]", "\"x\"", "{}", "{\"content\":3}"] {
    assert_eq(projects_of(text), "[]", msg=text)
  }
}

///|
fn projects_of(text : String) -> String {
  json_text(Json::array(projects_in(Some(parse(text)))))
}
