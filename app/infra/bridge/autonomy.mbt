///|
/// The host reconciles a receipt locally; this command sends no turn and works
/// even when the app bridge is down. A repeated matching recovery is idempotent.
pub async fn recover_child(
  env : @environment.Env,
  binary : String?,
  fields : Map[String, Json],
) -> CallAnswer noraise {
  guard binary is Some(path) else {
    return not_sent(
      "harnexus CLI is required to reconcile an autonomous create",
    )
  }
  let run = @process.run_process(
    path,
    ["autonomy", "recover"],
    Json::object(fields).stringify(),
    cwd=env.home(),
    env=env.to_map(),
    timeout_ms=30000,
    kill_grace_ms=5000,
  ) catch {
    @boundary.ProcessRunFailed(started~, message~) =>
      return if started { unknown(message) } else { not_sent(message) }
  }

  guard run.ended is Exit else {
    return unknown(
      "harnexus autonomy recover did not return; inspect the receipt",
    )
  }
  let answer = answer_of(run.stdout)
  if run.status != 0 && answer.outcome == "done" {
    unknown("harnexus autonomy recover returned an inconsistent exit status")
  } else {
    answer
  }
}

///|
pub async fn read_autonomy_history(
  env : @environment.Env,
  binary : String?,
  parent : String,
) -> Json? noraise {
  guard binary is Some(path) else { return None }
  let ran = @process.run_command(
    path,
    ["autonomy", "history", parent],
    env.to_map(),
    timeout_ms=30000,
  ) catch {
    _ => return None
  }
  guard ran.status == 0 else { return None }

  Some(@jsonio.parse(@text.js_trim(ran.stdout))) catch {
    _ => None
  }
}

///|
pub async fn review_protocol_command(
  env : @environment.Env,
  binary : String?,
  operation : String,
  payload : Json?,
) -> Json? noraise {
  guard binary is Some(path) else { return None }
  let run = @process.run_process(
    path,
    ["autonomy", operation],
    match payload {
      Some(value) => value.stringify()
      None => ""
    },
    cwd=env.home(),
    env=env.to_map(),
    timeout_ms=30000,
    kill_grace_ms=5000,
  ) catch {
    _ => return None
  }
  guard run.ended is Exit else { return None }
  let answer = @jsonio.parse(@text.js_trim(run.stdout)) catch {
    _ => return None
  }

  if run.status != 0 {
    return None
  }

  Some(answer)
}
