///|
test "reject malformed or incomplete assignments even when all other rows are valid" {
  let source = @store.read_regular_text(
    "app/workflow/task_state/rules/rows.sexp",
  )
  ignore(parse(source))

  fn rejected(text : String) -> Bool {
    try {
      ignore(parse(text))
      false
    } catch {
      _ => true
    }
  }

  for
    extra in [
      "(ci failed worker)", "(ci failed orchestrator)", "(other failed worker)",
      "(ci mixed worker)", "(overall finished none)", "(define ci worker)",
    ] {
    assert_true(rejected(source + "\n" + extra))
  }

  for
    (old, replacement) in [
      ("(ci failed worker)", ""),
      ("(ci failed worker)", "(ci failed (call worker))"),
      ("(ci failed worker)", "(ci failed worker extra)"),
      ("(ci failed worker)", "(ci failed bot)"),
      ("(ci failed worker)", "(ci failed $owner)"),
      ("(follow_up open $owner)", "(follow_up open worker)"),
      ("(ci passed none)", "(ci passed worker)"),
    ] {
    assert_true(rejected(source.replace_all(old~, new=replacement)))
  }
}
