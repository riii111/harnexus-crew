///|
async test "with_lock releases on error and keeps the file for the next run" {
  in_scratch(directory => {
    let lock = "\{directory}/chats.lock"
    let message = try {
      with_lock(directory, "chats", () => @failure.fail("work failed"))
      ""
    } catch {
      failed => failed.message()
    }

    assert_eq(message, "work failed")
    assert_true(is_file(lock))
    with_lock(directory, "chats", () => (), wait_ms=0)
    assert_true(is_file(lock))
  })
}

///|
async test "another open in the same process cannot enter until release" {
  in_scratch(directory => {
    let mut released = false
    let mut ran_after_release = false

    @async.with_task_group(group => {
      with_lock(directory, "chats", () => {
        group.spawn_bg(() => {
          ran_after_release = with_lock(
            directory,
            "chats",
            () => released,
            wait_ms=5000,
          )
        })
        @async.sleep(150)
        released = true
      })
    })

    assert_true(ran_after_release)
  })
}
