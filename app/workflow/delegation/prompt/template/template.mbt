///|
const OPEN : UInt16 = '{'

///|
const CLOSE : UInt16 = '}'

///|
/// An unknown name or a single brace fails.
pub fn format(
  template : String,
  fields : Map[String, String],
  resolve~ : (String) -> String raise @failure.TaskFailed = unknown_field,
) -> String raise @failure.TaskFailed {
  let units = template.code_units()
  let out = StringBuilder()
  let mut at = 0
  while at < units.length() {
    let unit = units[at]
    let next = if at + 1 < units.length() { units[at + 1] } else { 0 }
    if unit == OPEN && next == OPEN {
      out.write_char('{')
      at += 2
    } else if unit == CLOSE && next == CLOSE {
      out.write_char('}')
      at += 2
    } else if unit == OPEN {
      let close = closing_brace(units, at + 1)
      if close < 0 {
        @failure.fail("single '{' in template")
      }

      let name = template[at + 1:close].to_owned()
      match fields.get(name) {
        Some(value) => out.write_string(value)
        None => out.write_string(resolve(name))
      }

      at = close + 1
    } else if unit == CLOSE {
      @failure.fail("single '}' in template")
    } else {
      let start = at

      while at < units.length() && units[at] != OPEN && units[at] != CLOSE {
        at += 1
      }

      out.write_view(template[start:at])
    }
  }

  out.to_string()
}

///|
fn closing_brace(units : ArrayView[UInt16], from : Int32) -> Int32 {
  let mut index = from
  while index < units.length() {
    if units[index] == CLOSE {
      return index
    }

    if units[index] == OPEN {
      return -1
    }

    index += 1
  }

  -1
}

///|
pub fn unknown_field(name : String) -> String raise @failure.TaskFailed {
  @failure.fail("unknown template field {\{name}}")
}
