///|
test "a field is filled" {
  inspect(outcome("Work on {task_id}", fields), content="Work on T-1")
}

///|
test "a doubled brace is one brace" {
  inspect(outcome("{{literal}}", fields), content="{literal}")
}

///|
test "an unknown field is refused" {
  let unknown = [("{unknown}", "unknown"), ("{a}}", "a"), ("{}", "")]
  for case in unknown {
    assert_eq(
      outcome(case.0, fields),
      "refused: unknown template field {\{case.1}}",
      msg=case.0,
    )
  }
}

///|
test "a single opening brace is refused" {
  for template in ["a { b", "{task_id"] {
    assert_eq(
      outcome(template, fields),
      "refused: single '{' in template",
      msg=template,
    )
  }
}

///|
test "a single closing brace is refused" {
  for template in ["a } b", "{{a}"] {
    assert_eq(
      outcome(template, fields),
      "refused: single '}' in template",
      msg=template,
    )
  }
}

///|
test "the first problem in a template is the one reported" {
  inspect(
    outcome("{checkout} {nope} {", fields),
    content="refused: unknown template field {nope}",
  )
}

///|
fn outcome(template : String, fields : Map[String, String]) -> String {
  format(template, fields) catch {
    @failure.TaskFailed(message) => "refused: \{message}"
  }
}

///|
let fields : Map[String, String] = {
  "task_id": "T-1",
  "pr_url": "https://x/1",
  "checkout": "/p q",
}
