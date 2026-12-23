///|
test "structured verdict requires the same request and all finding dispositions" {
  let base = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  let head = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  let expected : Json = {
    "parentThreadId": "parent",
    "generation": "generation",
    "eventId": "return-2",
    "requestEventId": "request-2",
    "workerThreadId": "worker",
    "reviewerThreadId": "reviewer",
    "taskId": "task",
    "base": Json::string(base),
    "head": Json::string(head),
  }
  let response : Json = {
    "parentThreadId": "parent",
    "generation": "generation",
    "eventId": "return-2",
    "requestEventId": "request-2",
    "workerThreadId": "worker",
    "reviewerThreadId": "reviewer",
    "taskId": "task",
    "base": Json::string(base),
    "head": Json::string(head),
    "at": 100,
    "verdict": "lgtm",
    "findingIds": ["B1"],
    "evidence": "reviewed",
  }
  let finding : Json = {
    "taskId": "task",
    "worker": "worker",
    "reviewer": "reviewer",
    "finding": "B1",
    "base": Json::string(base),
    "head": Json::string(head),
    "reviewEventId": "return-2",
    "at": "2026-12-22T00:00:00.000Z",
    "decision": "accepted",
    "resolution": "resolved",
  }

  assert_eq(structured_verdict(expected, response, [finding], 101), Ok("lgtm"))
  assert_eq(
    structured_verdict(expected, response, [], 101),
    Err("finding_record_missing"),
  )
  assert_eq(
    structured_verdict(expected, response, [finding, finding], 101),
    Err("ambiguous_finding"),
  )
  let old : Json = {
    "parentThreadId": "parent",
    "generation": "generation",
    "eventId": "return-2",
    "requestEventId": "request-1",
    "workerThreadId": "worker",
    "reviewerThreadId": "reviewer",
    "taskId": "task",
    "base": Json::string(base),
    "head": Json::string(head),
    "at": 100,
    "verdict": "lgtm",
    "findingIds": [],
    "evidence": "reviewed",
  }

  assert_eq(
    structured_verdict(expected, old, [], 101),
    Err("verdict_identity_mismatch"),
  )
}
