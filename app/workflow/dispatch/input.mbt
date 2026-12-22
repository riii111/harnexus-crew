///|
pub async fn input() -> Json raise @failure.TaskFailed {
  let source = @utf8.decode(@stdio.stdin.read_all()) catch {
    _ => @failure.fail("cannot read UTF-8 input")
  }
  parse(source)
}

///|
fn parse(source : String) -> Json raise @failure.TaskFailed {
  @jsonio.parse(source, preserve_number_repr=true) catch {
    @jsonio.JsonError(message) => @failure.fail(message)
  }
}

///|
fn fields(value : Json) -> Map[String, Json] raise @failure.TaskFailed {
  guard value is Object(obj) else { @failure.fail("expected an object") }
  obj
}

///|
fn array(value : Json) -> Array[Json] raise @failure.TaskFailed {
  guard value is Array(rows) else { @failure.fail("expected an array") }
  rows
}

///|
fn string(value : Json) -> String raise @failure.TaskFailed {
  guard value is String(s) else { @failure.fail("expected a string") }
  s
}

///|
fn required(
  obj : Json,
  key : String,
  allowed~ : Array[String] = [],
) -> String raise @failure.TaskFailed {
  guard @jsonio.field(obj, key) is String(s) &&
    (allowed.is_empty() || allowed.contains(s)) else {
    @failure.fail("\{key} is unavailable or invalid")
  }
  s
}

///|
fn line(obj : Json, key : String) -> String raise @failure.TaskFailed {
  let value = required(obj, key)
  guard !@text.is_blank(value) && !value.contains("\n") else {
    @failure.fail("invalid \{key}")
  }
  value
}

///|
fn count(obj : Json, key : String) -> Int32 raise @failure.TaskFailed {
  guard @jsonio.field(obj, key) is Number(n, repr~) &&
    n >= 0 &&
    n.to_int().to_double() == n &&
    !(repr is Some(s) && (s.contains(".") || s.contains("e") || s.contains("E"))) else {
    @failure.fail("invalid \{key}")
  }
  n.to_int()
}

///|
fn timestamp(value : String) -> Double? {
  if value.length() > 16 &&
    (value[16] == '+' || value[16] == '-' || value[16] == 'Z') {
    return @timestamp.parse("\{value[:16]}:00\{value[16:]}")
  }

  @timestamp.parse(value)
}
