///|
pub fn env_of(pairs : Array[(String, String)]) -> @environment.Env {
  @environment.Env::new(Map::from_array(pairs))
}

///|
/// The message `body` fails with, or "" when it succeeds.
pub async fn[T] failure_of(
  body : async () -> T raise @failure.TaskFailed,
) -> String {
  try {
    ignore(body())
    ""
  } catch {
    failed => failed.message()
  }
}
