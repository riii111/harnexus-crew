///|
/// A bridge that records the lines it receives and answers each by `rule`, or not at all for None.
pub async fn with_bridge(
  name : String,
  rule : (String) -> String?,
  body : async (String, Array[String]) -> Unit,
) -> Unit {
  let lines = []

  @os_testkit.with_server(
    socket_path(name),
    stream => {
      let line = @os_testkit.read_request(stream).unwrap_or("")
      lines.push(line)

      match rule(line) {
        Some(reply) => stream.write(@utf8.encode(reply + "\n"))
        // A bridge that does not answer keeps the connection open.
        None => @async.sleep(60000)
      }
    },
    path => body(path, lines),
  )
}

///|
pub fn socket_path(name : String) -> String {
  "\{@os_testkit.temp_base()}/hxa-\{@os_testkit.pid()}-\{name}.sock"
}
