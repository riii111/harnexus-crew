///|
/// Fails immediately on contention. Holds the sibling .lock across the read and all saves in work.
pub async fn[T] with_monitor_state(
  path : String,
  work : async (Json) -> T raise @failure.TaskFailed,
) -> T raise @failure.TaskFailed {
  let lock = path + ".lock"
  let message = "cannot lock \{lock}"

  let fd = lift_file_failure(() => {
    open_regular_file(lock, open_lock, Write, message)
  })
  // Python and native runs must lock the same inode, so leave the file in place.
  defer ignore(close_raw(fd))
  lift_file_failure(() => ignore(check(try_flock_raw(fd), Write, lock, message)))
  work(read_regular_json_file(path, open_read_nofollow))
}
