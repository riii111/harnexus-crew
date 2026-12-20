///|
fn condition_owner(owner : String?) -> Actor {
  match owner {
    Some("owner") => Owner
    Some("worker") => Worker
    Some("orchestrator") => Orchestrator
    _ => Unknown
  }
}
