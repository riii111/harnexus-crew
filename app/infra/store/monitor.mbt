///|
/// Fails immediately on contention. Holds the sibling .lock across the read and all saves in work.
pub async fn[T] with_monitor_state(
  path : String,
  work : async (Json) -> T raise @failure.TaskFailed,
) -> T raise @failure.TaskFailed {
  let lock = path + ".lock"
  with_file_lock(
    lock,
    () => work(read_regular_json_file(path, open_read_nofollow)),
    busy="cannot lock \{lock}",
  )
}
