///|
async test "report registration failure preserves the successful launch and retry input" {
  let input : Json = { "eventId": "event", "workerThreadId": "worker" }
  let result = complete_launch_report(
    { "threadId": "worker", "reportRegistrationInput": input },
    _ => @failure.fail("outcome unknown"),
  )

  assert_eq(result, {
    "threadId": "worker",
    "reportRegistration": {
      "status": "unconfirmed",
      "reason": "outcome unknown",
      "input": input,
    },
  })
}
