///|
test "concurrent steps keep their own assignment and display order" {
  let ci : @rules.Step = Ci
  let implementation : @rules.Step = Implementation
  let review : @rules.Step = IndependentReview

  assert_true(
    implementation.order() < review.order() && review.order() < ci.order(),
  )
  assert_true(implementation.actor(Failed) == Some(Orchestrator))
  assert_true(review.actor(Requested) == Some(Reviewer))
  assert_true(ci.actor(Failed) == Some(Worker))
  assert_true(ci.actor(Pending) == Some(Ci))
  assert_true(ci.actor(Passed) == Some(None))
  assert_true(ci.actor(Requested) == None)
  assert_eq(review.wire(), "independent_review")
}

///|
test "only an open condition uses the recorded owner" {
  let follow : @rules.Step = FollowUp
  let merge : @rules.Step = MergeCondition

  assert_true(follow.actor(Open, owner="owner") == Some(Owner))
  assert_true(merge.actor(Open, owner="worker") == Some(Worker))
  assert_true(merge.actor(Open, owner="orchestrator") == Some(Orchestrator))
  assert_true(follow.actor(Open, owner="reviewer") == Some(Unknown))
  assert_true(follow.actor(Open) == Some(Unknown))
  assert_true(follow.actor(Accepted, owner="worker") == Some(None))
}
