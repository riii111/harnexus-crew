///|
/// argv    : Arguments after the program name.
/// read_env: Called only after the arguments are accepted, so help and usage errors need no environment.
pub async fn run(
  argv : ArrayView[String],
  read_env : () -> @environment.Env raise,
) -> @run.CommandRun {
  dispatch(argv, read_env) catch {
    @failure.TaskFailed(message) => failure_run(message)
    @records.RegistrationConflict(message) =>
      { code: 2, stdout: "", stderr: "\{message}\n", }
    error => crash_run(error)
  }
}

///|
async fn dispatch(
  argv : ArrayView[String],
  read_env : () -> @environment.Env raise,
) -> @run.CommandRun {
  let command = match argv {
    [first, ..] => first
    [] => ""
  }

  if !@args.command_names().contains(command) && command != "adapter" {
    let help = command == "-h" || command == "--help"
    let usage = usage_of(@args.command_names(), @environment.NAME)

    return if help {
      help_run(usage)
    } else {
      usage_error_run(
        usage,
        @environment.NAME,
        "expected a subcommand: \{@args.command_names().join(", ")}",
      )
    }
  }

  if command == "adapter" {
    return adapter_run(argv[1:], read_env)
  }

  let usage = usage_of([command], @environment.NAME)

  match parse(command, argv[1:]) {
    Err(message) => usage_error_run(usage, @environment.NAME, message)
    Ok(Help) => help_run(usage)
    Ok(Run(parsed)) => execute(parsed, read_env)
  }
}

///|
async fn execute(
  command : @args.Command,
  read_env : () -> @environment.Env raise,
) -> @run.CommandRun {
  let env = read_env()

  try {
    let initializing = command is Monitor({ action: Init, .. })
    let explicit_registry = command is CloudWorker(_, _, _) &&
      env.get_nonempty("XDG_STATE_HOME") is Some(_)

    if !(command is (Environment | Rework(_))) &&
      !initializing &&
      !explicit_registry {
      @workflow.require_home(env)
    }

    let result = run_command(command, env)
    let stdout = match (command, result) {
      (Rework(_), String(status)) => status + "\n"
      _ if initializing => ""
      _ => result.stringify() + "\n"
    }

    { code: 0, stdout, stderr: "", }
  } catch {
    @failure.TaskFailed(message) => failure_run(message)
    other => raise other
  }
}

///|
fn parse(
  command : String,
  rest : ArrayView[String],
) -> Result[@args.Parsed, String] {
  Ok(@args.parse_command(command, rest)) catch {
    @args.UsageError(message) => Err(message)
  }
}

///|
fn failure_run(message : String) -> @run.CommandRun {
  { code: 1, stdout: "", stderr: "\{@environment.NAME}: \{message}\n", }
}
