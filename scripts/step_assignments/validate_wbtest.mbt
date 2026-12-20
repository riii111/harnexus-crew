///|
test "assignment rows are unique flat triples with valid actors" {
  for
    row in [
      "", "(ci failed worker)\n(ci failed worker)", "(ci failed worker)\n(ci failed orchestrator)",
      "(other failed worker)", "(ci mixed worker)", "(ci failed (call worker))",
      "(ci failed worker extra)", "(ci failed bot)", "(ci failed $owner)", "(ci open $owner)",
      "(follow_up open worker)", "(ci passed worker)", "(ci bad__name worker)",
    ] {
    let result = Some(parse(row)) catch { _ => None }
    assert_true(result is None, msg=row)
  }
}

///|
test "formatting aligns columns and separates steps without reordering rows" {
  let rows = parse(
    "(ci pending ci)\n(ci failed worker)\n(handoff unconfirmed orchestrator)",
  )
  let formatted = format_assignments(rows)

  assert_eq(
    formatted,
    (
      #|(ci       pending      ci)
      #|(ci       failed       worker)
      #|
      #|(handoff  unconfirmed  orchestrator)
      #|
    ),
  )
  assert_eq(format_assignments(parse(formatted)), formatted)
}
