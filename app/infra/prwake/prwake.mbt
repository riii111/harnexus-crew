///|
/// Runs one pr-wake watch subcommand and returns the one JSON object it prints.
pub async fn call(
  env : @environment.Env,
  args : Array[String],
) -> Map[String, Json] raise @failure.TaskFailed {
  call_within(env, args, CALL_TIMEOUT_MS)
}

///|
const CALL_TIMEOUT_MS : Int32 = 60000

///|
const PR_WAKE_VARIABLE : String = "HARNEXUS_CREW_PR_WAKE"

///|
async fn call_within(
  env : @environment.Env,
  args : Array[String],
  timeout_ms : Int32,
) -> Map[String, Json] raise @failure.TaskFailed {
  let command = resolve_command(env)
  let argv = ["watch"]
  argv.append(args)

  let ran = @process.run_command(command, argv, env.to_map(), timeout_ms~) catch {
    @boundary.CommandFailed(message~, ..) =>
      @failure.fail(
        "\{message}; install pr-wake, or set \{PR_WAKE_VARIABLE} to its absolute path",
      )
  }
  let stderr_text = @text.js_trim(ran.stderr)

  if ran.status != 0 {
    let detail = if stderr_text == "" { "" } else { ": \{stderr_text}" }
    @failure.fail(
      "pr-wake watch \{args.join(" ")} failed with exit \{ran.status}\{detail}",
    )
  }

  // Monitor counts must distinguish integer tokens from fractions such as 0.0.
  let parsed = @jsonio.parse(
    @text.js_trim(ran.stdout),
    preserve_number_repr=true,
  ) catch {
    _ => Json::null()
  }

  match parsed {
    Object(printed) => printed
    _ => @failure.fail("pr-wake watch \{args.join(" ")} printed no JSON object")
  }
}

///|
/// The watch is owned and updated by pr-wake alone, so its command is found on PATH unless an absolute path is set.
fn resolve_command(env : @environment.Env) -> String raise @failure.TaskFailed {
  match env.get_nonempty(PR_WAKE_VARIABLE) {
    None => "pr-wake"
    Some(set) =>
      if @path.is_absolute(set) {
        set
      } else {
        @failure.fail("\{PR_WAKE_VARIABLE} must be an absolute path")
      }
  }
}
