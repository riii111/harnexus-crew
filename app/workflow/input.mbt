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
pub(all) struct WatchInput {
  dry_run : Bool
  prs : Array[String]
  release : String?
  status : Bool
  sender : Bool
  link : String?
}

///|
pub(all) struct CloudInput {
  link : String?
  prompt_file : String?
  project : String?
  title : String?
  model : String?
  thinking : String?
}

///|
pub(all) enum MonitorAction {
  Init
  List(String?, Bool)
  Run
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
  finding : String
  base : String
  head : String
  decision : String
  resolution : String
}
