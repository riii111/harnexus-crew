///|
test "only open conditions take their actor from the request" {
  for
    (input, actor) in [
      ("owner", "owner"),
      ("worker", "worker"),
      ("orchestrator", "orchestrator"),
      ("reviewer", "unknown"),
      ("", "unknown"),
    ] {
    let owner = @step_assignments.condition_owner(input)
    let merge : @step_assignments.Assignment = MergeConditionOpen(owner)
    let follow : @step_assignments.Assignment = FollowUpOpen(owner)
    assert_eq(merge.row().actor, actor)
    assert_eq(follow.row().actor, actor)
  }
}
