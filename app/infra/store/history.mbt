///|
pub fn missing(path : String) -> Bool raise FileFailed {
  let kind = stat_kind(path)
  if kind == -enoent {
    return true
  }

  ignore(check(kind, Read, path, "cannot stat \{path}"))
  false
}

///|
/// Holds the file's advisory lock through validation and fsync.
pub fn append_if(
  path : String,
  content : String,
  accept : (String) -> Bool raise @failure.TaskFailed,
) -> Bool raise @failure.TaskFailed {
  let message = "cannot append to \{path}"

  try {
    let fd = open_regular_file(path, open_append, Write, message)
    defer ignore(close_raw(fd))
    ignore(check(flock_raw(fd), Write, path, message))

    let bytes = match read_to_end(fd) {
      Ok(bytes) => bytes
      Err(errno) => raise failure(Read, path, errno, message)
    }

    let history = @utf8.decode(bytes) catch {
      _ => @failure.fail("invalid UTF-8 in \{path}")
    }

    if !accept(history) {
      return false
    }

    ignore(check(write_all_text(fd, content), Write, path, message))
    ignore(check(fsync_raw(fd), Sync, path, message))
    true
  } catch {
    FileFailed(..) as err => @failure.fail(err.user_message())
    @failure.TaskFailed(message) => @failure.fail(message)
    _ => @failure.fail(message)
  }
}
