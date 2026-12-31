///|
/// External commands may report delivery outcomes as JSON even on nonzero exit.
pub async fn run_command(
  env : @environment.Env,
  argv : Array[String],
  payload : Json?,
  which~ : (String) -> String?,
) -> Json raise @failure.TaskFailed {
  match argv {
    ["harnexus-crew", "state", "--parent", parent, "--generation", generation] =>
      @status.autonomy_state_command(env, parent, generation, which~) catch {
        _ => @failure.fail("crew state unavailable")
      }
    ["harnexus-crew", "watch", "--status"] =>
      // The CLI diagnostic must not echo external stderr.
      @watch.watch(Status, env, which~) catch {
        _ => @failure.fail("PR watch state unavailable")
      }
    ["gh", "pr", "view", url, "--json", fields] if fields ==
      "url,state,isDraft,author,createdAt,headRefName,baseRefName,headRefOid,headRepository,headRepositoryOwner" => {
      guard which("gh") is Some(binary) else {
        @failure.fail("PR details unavailable")
      }
      let result = @process.run_process(
        binary,
        ["pr", "view", url, "--json", fields],
        "",
        cwd=".",
        env=env.to_map(),
        timeout_ms=30000,
        kill_grace_ms=5000,
      ) catch {
        _ => @failure.fail("PR details unavailable")
      }
      guard result.ended is Exit && result.status == 0 else {
        @failure.fail("PR details unavailable")
      }
      @jsonio.parse(result.stdout, preserve_number_repr=true) catch {
        _ => @failure.fail("PR details unavailable")
      }
    }
    ["harnexus" | "gh-loupe" as command, ..] => {
      let failure = "\{command} observation failed"
      guard which(command) is Some(binary) else { @failure.fail(failure) }
      let binding = argv is ["harnexus", "autonomy", "status" | "bind"]
      let result = @process.run_process(
        binary,
        argv[1:],
        match payload {
          Some(value) => value.stringify()
          None => ""
        },
        cwd=".",
        env=env.to_map(),
        timeout_ms=if binding { 8000 } else { 30000 },
        kill_grace_ms=if binding { 0 } else { 5000 },
      ) catch {
        _ => @failure.fail(failure)
      }
      guard result.ended is Exit else { @failure.fail(failure) }

      if binding && result.status != 0 {
        @failure.fail("observer binding was not confirmed")
      }

      if argv is ["harnexus", "autonomy", "report-write"] && result.status == 4 {
        let answer = @jsonio.parse(result.stdout, preserve_number_repr=true) catch {
          _ => @failure.fail("report operation failed or outcome unknown")
        }
        if answer
          is { "outcome": "rejected", "reason": "report_revision_conflict", .. } {
          return answer
        }
        @failure.fail("report operation failed or outcome unknown")
      }

      if argv is ["harnexus", "autonomy", "report-list" | "report-write"] &&
        result.status != 0 {
        @failure.fail("report operation failed or outcome unknown")
      }

      if argv is ["gh-loupe", "pr", "checks", ..] && result.status != 0 {
        @failure.fail("fixed-head checks unavailable")
      }

      let answer = @jsonio.parse(result.stdout, preserve_number_repr=true) catch {
        _ => @failure.fail(failure)
      }
      if argv is ["harnexus", "autonomy", "report-write"] &&
        answer
        is { "outcome": "rejected", "reason": "report_revision_conflict", .. } {
        @failure.fail("report operation failed or outcome unknown")
      }
      answer
    }
    _ => @failure.fail("unsupported observation command")
  }
}
