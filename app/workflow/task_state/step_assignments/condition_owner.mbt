///|
pub(all) enum ConditionOwner {
  Worker
  Orchestrator
  Owner
  Unknown
}

///|
pub fn condition_owner(value : String) -> ConditionOwner {
  match value {
    "worker" => Worker
    "orchestrator" => Orchestrator
    "owner" => Owner
    _ => Unknown
  }
}

///|
fn ConditionOwner::wire(self : ConditionOwner) -> String {
  match self {
    Worker => "worker"
    Orchestrator => "orchestrator"
    Owner => "owner"
    Unknown => "unknown"
  }
}
