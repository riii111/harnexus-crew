///|
async test "monitor locks through replacement and releases on failure" {
  in_scratch(directory => {
    let path = directory + "/state.json"
    write_atomic(path + ".lock", "")

    assert_true(write_exclusive(path, "1"))
    assert_false(write_exclusive(path, "2"))
    let mut blocked = false

    let outcome = with_monitor_state(path, initial => {
      if initial != Json::number(1) {
        return "unexpected initial state"
      }

      save_json(path, Json::number(2), exclusive=false)
      blocked = monitor_refused(path)
      @failure.fail("interrupted")
    }) catch {
      failed => failed.message()
    }

    assert_eq(outcome, "interrupted")
    assert_true(blocked)
    assert_eq(read_text(path + ".lock"), "")
    assert_eq(with_monitor_state(path, value => value), Json::number(2))
  })
}

///|
async test "monitor refuses symlinks for both state and lock" {
  in_scratch(directory => {
    let path = directory + "/state"
    let target = directory + "/target"
    write_atomic(target, "{}")
    @fs.symlink(path, target~)

    assert_true(monitor_refused(path))
    remove_file(path)
    write_atomic(path, "{}")
    remove_file(path + ".lock")
    @fs.symlink(path + ".lock", target~)

    assert_true(monitor_refused(path))
  })
}

///|
async fn monitor_refused(path : String) -> Bool noraise {
  with_monitor_state(path, _ => false) catch {
    _ => true
  }
}
