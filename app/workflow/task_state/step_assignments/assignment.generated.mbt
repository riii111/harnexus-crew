// Generated from assignments.sexp by moon run scripts/step_assignments.

///|
pub(all) enum Assignment {
  HandoffPending
  HandoffUnconfirmed
  ImplementationWorking
  ImplementationStalled
  ImplementationFailed
  ImplementationInterrupted
  ImplementationUnobservable
  IndependentReviewRequested
  IndependentReviewStalled
  IndependentReviewFailed
  IndependentReviewInterrupted
  IndependentReviewUnobservable
  ReviewReturnUnconfirmed
  ReviewReturnProcessed
  ReviewThreadsUnresolved
  ConflictConflicting
  CiPending
  CiFailed
  CiRequiredUnknown
  CiPassed
  MergeConditionOpen(ConditionOwner)
  MergeConditionAccepted
  CompletionReportUnconfirmed
  CompletionConfirmationNeeded
  CompletionAccepted
  FollowUpOpen(ConditionOwner)
  FollowUpAccepted
  PrUnobservable
  AllUnobservable
}

///|
pub struct Row {
  order : Int32
  step : String
  status : String
  actor : String
}

///|
fn row(order : Int32, step : String, status : String, actor : String) -> Row {
  { order, step, status, actor, }
}

///|
pub fn Assignment::row(self : Assignment) -> Row {
  match self {
    HandoffPending => row(0, "handoff", "pending", "orchestrator")
    HandoffUnconfirmed => row(0, "handoff", "unconfirmed", "orchestrator")
    ImplementationWorking => row(1, "implementation", "working", "worker")
    ImplementationStalled => row(1, "implementation", "stalled", "orchestrator")
    ImplementationFailed => row(1, "implementation", "failed", "orchestrator")
    ImplementationInterrupted =>
      row(1, "implementation", "interrupted", "orchestrator")
    ImplementationUnobservable =>
      row(1, "implementation", "unobservable", "orchestrator")
    IndependentReviewRequested =>
      row(2, "independent_review", "requested", "reviewer")
    IndependentReviewStalled =>
      row(2, "independent_review", "stalled", "orchestrator")
    IndependentReviewFailed =>
      row(2, "independent_review", "failed", "orchestrator")
    IndependentReviewInterrupted =>
      row(2, "independent_review", "interrupted", "orchestrator")
    IndependentReviewUnobservable =>
      row(2, "independent_review", "unobservable", "orchestrator")
    ReviewReturnUnconfirmed =>
      row(3, "review_return", "unconfirmed", "orchestrator")
    ReviewReturnProcessed => row(3, "review_return", "processed", "none")
    ReviewThreadsUnresolved => row(4, "review_threads", "unresolved", "unknown")
    ConflictConflicting => row(5, "conflict", "conflicting", "worker")
    CiPending => row(6, "ci", "pending", "ci")
    CiFailed => row(6, "ci", "failed", "worker")
    CiRequiredUnknown => row(6, "ci", "required_unknown", "orchestrator")
    CiPassed => row(6, "ci", "passed", "none")
    MergeConditionOpen(owner) => row(7, "merge_condition", "open", owner.wire())
    MergeConditionAccepted => row(7, "merge_condition", "accepted", "none")
    CompletionReportUnconfirmed =>
      row(8, "completion", "report_unconfirmed", "orchestrator")
    CompletionConfirmationNeeded =>
      row(8, "completion", "confirmation_needed", "orchestrator")
    CompletionAccepted => row(8, "completion", "accepted", "none")
    FollowUpOpen(owner) => row(9, "follow_up", "open", owner.wire())
    FollowUpAccepted => row(9, "follow_up", "accepted", "none")
    PrUnobservable => row(10, "pr", "unobservable", "orchestrator")
    AllUnobservable => row(11, "all", "unobservable", "orchestrator")
  }
}
