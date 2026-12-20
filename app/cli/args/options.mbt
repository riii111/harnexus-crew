///|
pub suberror UsageError {
  UsageError(String)
}

///|
priv enum OptionKind {
  Flag
  Text
}

///|
priv enum OptionValue {
  On
  One(String)
}

///|
priv struct ParsedOptions {
  action : String?
  argument : String?
  values : Map[String, OptionValue]
}

///|
fn ParsedOptions::flag(self : ParsedOptions, name : String) -> Bool {
  self.values.get(name) is Some(On)
}

///|
fn ParsedOptions::text(self : ParsedOptions, name : String) -> String? {
  match self.values.get(name) {
    Some(One(text)) => Some(text)
    _ => None
  }
}

///|
fn parse_options(
  args : ArrayView[String],
  specs : Map[String, OptionKind],
  allow_action~ : Bool = false,
) -> ParsedOptions raise UsageError {
  let values : Map[String, OptionValue] = Map([])
  let mut action = None
  let mut argument = None
  let mut at = 0

  while at < args.length() {
    let arg = args[at]
    at += 1

    if arg == "--" {
      if allow_action && action is None && at < args.length() {
        action = Some(args[at])
        at += 1
      }

      if at < args.length() {
        raise unexpected_argument(args[at])
      }

      break
    }

    if arg.has_prefix("--") {
      let (name, inline) = split_long(arg)
      guard specs.get(name) is Some(kind) else {
        raise UsageError("Unknown option '--\{name}'")
      }

      at += take_option(values, name, kind, inline, args, at)
    } else if arg == "-h" && specs.contains("help") {
      values["help"] = On
    } else if arg.has_prefix("-") && arg.length() > 1 {
      raise UsageError("Unknown option '\{arg}'")
    } else if allow_action && action is None {
      action = Some(arg)
    } else if allow_action && action == Some("accept") && argument is None {
      argument = Some(arg)
    } else {
      raise unexpected_argument(arg)
    }
  }

  { values, action, argument, }
}

///|
fn take_option(
  values : Map[String, OptionValue],
  name : String,
  kind : OptionKind,
  inline : String?,
  args : ArrayView[String],
  at : Int32,
) -> Int32 raise UsageError {
  let shown = "--\{name}"

  if kind is Flag {
    if inline is Some(_) {
      raise UsageError("Option '\{shown}' does not take an argument")
    }

    values[name] = On
    return 0
  }

  let (value, taken) = match inline {
    Some(text) => (text, 0)
    None => {
      if at >= args.length() {
        raise UsageError("Option '\{shown} <value>' argument missing")
      }

      let next = args[at]
      if next.length() > 1 && next.has_prefix("-") {
        raise UsageError(
          "Option '\{shown}' argument is ambiguous.\nDid you forget to specify the option argument for '\{shown}'?\nTo specify an option argument starting with a dash use '\{shown}=-XYZ'.",
        )
      }

      (next, 1)
    }
  }

  values[name] = One(value)

  taken
}

///|
fn split_long(arg : String) -> (String, String?) {
  let equals = arg.find("=")
  match equals {
    // A name needs a character before the `=`, so `--=x` is an unknown option as a whole.
    Some(index) if index > 2 =>
      (arg[2:index].to_owned(), Some(arg[index + 1:].to_owned()))
    _ => (arg[2:].to_owned(), None)
  }
}

///|
fn unexpected_argument(arg : String) -> UsageError {
  UsageError(
    "Unexpected argument '\{arg}'. This command does not take positional arguments",
  )
}
