///|
fn sample(
  second : String,
  status : String,
  evidence : String,
  incident~ : String = "a",
) -> String {
  let date = @store.now_iso()[:10]
  (
    $|{"case_id":"case","incident_id":"\{incident}","at":"\{date}T00:00:\{second}Z","cause":"ci","action":"ask","status":"\{status}","evidence":"\{evidence}"}
  )
}

///|
async test "late resolutions preserve reopened incidents and retries consume no lines" {
  let root = @testkit.scratch("rework")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let path = root + "/log"
  let first = sample("01", "unresolved", "first")
  let reopened = sample("03", "unresolved", "reopened")
  let resolved = sample("02", "resolved", "result")
  let second = sample("01", "unresolved", "first", incident="b")
  let fixed = sample("02", "resolved", "result", incident="b")
  let rows = [first, reopened, resolved, second, fixed]
  for row in rows {
    assert_eq(record_rework(path, row), "recorded")
    assert_eq(record_rework(path, row), "unchanged")
  }

  assert_eq(
    record_rework(path, sample("04", "unresolved", "first", incident="b")),
    "unchanged",
  )
  assert_eq(@store.read_regular_text(path), rows.join("\n") + "\n")
  let env = @environment.read_process_env()
  if @which.in_env(env)("agents-retro") is Some(tool) {
    let report = @process.run_command(
      tool,
      ["agent-rework", "--input", path, "--days", "7"],
      env.to_map(),
    )
    assert_eq(report.status, 0)
    let summary = @jsonio.parse(report.stdout)

    for key in ["resolved", "unresolved", "reopened"] {
      assert_eq(@jsonio.field(summary, key), (1 : Json))
    }
  }
}

///|
async test "invalid observations and damaged or conflicting histories are never extended" {
  let root = @testkit.scratch("invalid-rework")
  defer @async.protect_from_cancel(() => @testkit.remove_tree(root))
  let path = root + "/log"
  let row = sample("01", "unresolved", "first")
  let conflict = sample("01", "resolved", "first")
  let initial = row + "\n"
  let invalid = row.replace(
    old=@store.now_iso()[:10].to_owned(),
    new="2026-02-30",
  )
  for
    (history, input) in [
      (initial, conflict),
      (initial, invalid),
      (initial, sample("02", "resolved", " ")),
      ("{\"broken\":true}\n", row),
      (initial + conflict + "\n", row),
      (row, sample("03", "resolved", "new")),
    ] {
    @store.write_atomic(path, history)

    let rejected = try {
      ignore(record_rework(path, input))
      false
    } catch {
      _ => true
    }

    assert_true(rejected)
    assert_eq(@store.read_regular_text(path), history)
  }
}
