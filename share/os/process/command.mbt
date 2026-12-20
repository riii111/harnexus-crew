///|
const COMMAND_KILL_GRACE_MS : Int32 = 1000

///|
/// Runs a short command and returns what it printed.
/// raises       : When the command cannot start, is stopped by the timeout, prints more than 16 MiB in all, dies from a signal, or survives SIGKILL.
/// stdin        : Closed at once, so a command that reads it sees the end of input.
/// process group: The command leads its own process group.
/// stop         : At the timeout or the output limit the group gets SIGTERM, then SIGKILL after one second.
pub async fn run_command(
  file : String,
  args : ArrayView[String],
  env : Map[String, String],
  timeout_ms~ : Int32 = 10000,
) -> @boundary.CommandOutput raise @boundary.CommandFailed {
  let failed = (message : String, code : String?) => {
    @boundary.CommandFailed(command=file, message~, code~)
  }

  let child = spawn(file, args, env, "") catch {
    err => raise failed("cannot run \{file}", Some(err.code()))
  }
  defer {
    child.stop_and_reap()
    child.release_pipes()
  }

  let run = supervise(
    child,
    "",
    timeout_ms~,
    kill_grace_ms=COMMAND_KILL_GRACE_MS,
  ) catch {
    StillAlive =>
      raise failed(
        "\{file} did not finish: pid \{child.pid} did not exit after SIGKILL",
        None,
      )
    _ => raise failed("cannot run \{file}", None)
  }

  match (run.ended, run.exit) {
    (Timeout, _) =>
      raise failed("\{file} was stopped after \{timeout_ms} ms", None)
    (OutputLimit, _) =>
      raise failed(
        "cannot run \{file}",
        Some("ERR_CHILD_PROCESS_STDIO_MAXBUFFER"),
      )
    (Exit, Signaled) => raise failed("cannot run \{file}", None)
    (Exit, Code(status)) =>
      {
        status,
        stdout: @utf8.decode_lossy(run.stdout),
        stderr: @utf8.decode_lossy(run.stderr),
      }
  }
}
