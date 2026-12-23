///|
let report_legacy_usage : String = "  harnexus autonomy start|stop|bind|recover|event|continue|delegate|review-register|review-status < JSON\n  harnexus autonomy list|status [THREAD]|history [THREAD]|origin THREAD|review-capabilities\n"

///|
fn report_protocol_result(status : Int32, answer : Json) -> Int32? {
  if status == 0 && answer is { "reportProtocol": Number(1, ..), .. } {
    Some(1)
  } else if status == 5 &&
    answer is { "outcome": "invalid", "message": String(message), .. } &&
    message == report_legacy_usage {
    Some(0)
  } else {
    None
  }
}

///|
async fn report_protocol(
  env : @environment.Env,
  which~ : (String) -> String?,
) -> Int32 raise @failure.TaskFailed {
  guard which("harnexus") is Some(binary) else {
    @failure.fail("report capability unavailable")
  }
  let result = @process.run_process(
    binary,
    ["autonomy", "report-capabilities"],
    "",
    cwd=".",
    env=env.to_map(),
    timeout_ms=30000,
    kill_grace_ms=5000,
  ) catch {
    _ => @failure.fail("report capability unavailable")
  }
  guard result.ended is Exit else {
    @failure.fail("report capability unavailable")
  }
  let answer = @jsonio.parse(result.stdout, preserve_number_repr=true) catch {
    _ => @failure.fail("report capability unavailable")
  }
  guard report_protocol_result(result.status, answer) is Some(protocol) else {
    @failure.fail("report capability unavailable")
  }
  protocol
}
