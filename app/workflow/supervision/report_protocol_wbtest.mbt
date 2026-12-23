///|
test "only the known legacy response is treated as an unsupported host" {
  let old : Json = {
    "outcome": "invalid",
    "message": Json::string(report_legacy_usage),
  }

  assert_eq(report_protocol_result(5, old), Some(0))
  assert_eq(report_protocol_result(0, { "reportProtocol": 1 }), Some(1))
  assert_eq(report_protocol_result(0, old), None)
  assert_eq(
    report_protocol_result(5, { "outcome": "invalid", "message": "invalid" }),
    None,
  )
  assert_eq(report_protocol_result(1, { "reportProtocol": 1 }), None)
  assert_eq(report_protocol_result(0, { "reportProtocol": 2 }), None)
  assert_eq(report_protocol_result(0, {}), None)
}
