///|
#derive(Eq, FromJson, ToJson)
priv struct Observation {
  case_id : String
  incident_id : String
  at : String
  cause : String
  action : String
  status : String
  evidence : String
}

///|
fn observation(input : String) -> Observation raise @failure.TaskFailed {
  let data = @jsonio.parse(input) catch {
    _ => @failure.fail("invalid observation JSON")
  }
  guard data is Object(fields) && fields.length() == 7 else {
    @failure.fail("expected exactly the agent-rework fields")
  }

  for _, value in fields {
    guard value is String(s) && !@text.is_blank(s) else {
      @failure.fail("fields must be non-empty strings")
    }
  }

  let row : Observation = @json.from_json(data) catch {
    _ => @failure.fail("expected exactly the agent-rework fields")
  }
  let at = row.at
  guard at.length() == 20 &&
    at[10] == 'T' &&
    at[19] == 'Z' &&
    @text.timestamp_seconds(at) is Some(_) else {
    @failure.fail("at must be a UTC timestamp to the second")
  }
  guard row.status is ("resolved" | "unresolved") else {
    @failure.fail("invalid status")
  }
  row
}

///|
pub fn record_rework(
  path : String,
  input : String,
) -> String raise @failure.TaskFailed {
  let row = observation(input)
  let recorded = @store.append_if(
    path,
    @json.ToJson::to_json(row).stringify() + "\n",
    history => {
      let seen = Map([])
      let mut retry = false

      for line in history.split("\n") {
        if @text.is_blank(line.to_owned()) {
          continue
        }

        let old = observation(line.to_owned())
        let key = (old.case_id, old.incident_id, old.at)
        if seen.get(key) is Some(prior) && prior != old {
          @failure.fail("existing history contains conflicting observations")
        }

        seen[key] = old

        if { ..old, at: row.at, } == row {
          retry = true
        }
      }

      if seen.get((row.case_id, row.incident_id, row.at)) is Some(prior) &&
        prior != row {
        @failure.fail("observation conflicts with existing history")
      }

      if retry {
        return false
      }

      if history != "" && !history.has_suffix("\n") {
        @failure.fail("input does not end with a newline")
      }

      true
    },
  )

  if recorded {
    "recorded"
  } else {
    "unchanged"
  }
}
