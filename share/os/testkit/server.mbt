///|
pub async fn with_server(
  path : String,
  handle : async (@raw_fd.RawFdStream) -> Unit,
  body : async (String) -> Unit,
) -> Unit {
  let listener = listen(path)
  defer {
    close_fd(listener)
    remove_file(path)
  }

  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      while true {
        match accept(listener) {
          Some(fd) =>
            group.spawn_bg(no_wait=true, () => {
              let stream = @raw_fd.RawFdStream(fd)
              defer stream.close()
              handle(stream)
            })
          None => @async.sleep(5)
        }
      }
    })

    body(path)
  })
}

///|
/// None when the peer closed before sending a line, which differs from a line that is empty.
pub async fn read_request(stream : @raw_fd.RawFdStream) -> String? {
  let line = stream.read_until(b"\n") catch { _ => None }
  line.map(bytes => @utf8.decode_lossy(bytes))
}
