///|
pub(all) struct LaunchInput {
  autonomy_generation : String?
  request : String
  model : String?
  thinking : String?
  retry_refused : Bool
}

///|
pub(all) struct ReviewInput {
  autonomy_generation : String?
  replace_return : String?
  request : String
  model : String?
  thinking : String?
  update_base : Bool
  /// `--recover discard`.
  discard_pending : Bool
  /// The file holding a message for the task's reviewer, in a Claude Code cloud session.
  ask : String?
  retry_refused : Bool
}

///|
pub(all) enum StateInput {
  All
  Issue(String)
  Request(String, compact~ : Bool)
  Autonomy(parent~ : String, generation~ : String)
}

///|
pub(all) struct ResolveInput {
  request : String
  /// True for `--sent`, false for `--not-sent`.
  sent : Bool
  thread_id : String?
}

///|
pub(all) struct NameInput {
  pr : String
}

///|
pub(all) enum WatchInput {
  Status
  Link(String)
}

///|
pub(all) enum MonitorAction {
  Init
  List(String?, Bool, compact~ : Bool)
  Run
  Accept(String, String)
  ReserveDelivery(String)
  RecordDelivery(String)
  ListDeliveries(String?)
}

///|
pub(all) struct MonitorInput {
  action : MonitorAction
  manifest : String
  state : String
}

///|
pub(all) struct ReviewRecordInput {
  request : String
  event : String
  review_event : String?
  finding : String
  base : String
  head : String
  decision : String
  resolution : String
}
