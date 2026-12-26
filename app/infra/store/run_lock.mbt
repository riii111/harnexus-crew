///|
const RETRY_MS : Int64 = 50

///|
pub async fn[T] with_lock(
  directory : String,
  name : String,
  work : async () -> T raise @failure.TaskFailed,
  wait_ms~ : Int32 = 30000,
) -> T raise @failure.TaskFailed {
  lift_file_failure(() => prepare_directory(directory))
  let path = "\{directory}/\{name}.lock"
  with_file_lock(path, work, wait_ms~, busy="\{path} stayed locked")
}

///|
/// Locks an existing directory's file for the duration of work. By default, contention fails immediately.
pub async fn[T] with_file_lock(
  path : String,
  work : async () -> T raise @failure.TaskFailed,
  busy~ : String,
  wait_ms~ : Int32 = 0,
) -> T raise @failure.TaskFailed {
  let message = "cannot lock \{path}"
  let fd = lift_file_failure(() => {
    open_regular_file(path, open_lock, Write, message)
  })
  // Unlinking would let another caller lock a different inode while a waiter still holds this one.
  defer ignore(close_raw(fd))

  let deadline = @async.now() + wait_ms.to_int64()
  while true {
    let result = try_flock_raw(fd)
    if result == 0 {
      break
    }
    if result < 0 {
      @failure.fail(failure(Write, path, -result, message).user_message())
    }

    let remaining = deadline - @async.now()
    if remaining > 0 {
      @async.sleep(remaining.min(RETRY_MS).to_int())
    }

    // A suspended process may wake up after the deadline and find the lock free.
    if @async.now() >= deadline {
      @failure.fail(busy)
    }
  }

  work()
}
