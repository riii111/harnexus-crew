///|
fn name_part(s : StringView, extended~ : Bool) -> Bool {
  !s.is_empty() &&
  s
  .iter()
  .all(c => {
    @text.is_ascii_alphanumeric(c.to_int()) ||
    c == '-' ||
    (extended && (c == '_' || c == '.'))
  })
}

///|
fn digits(s : StringView) -> Bool {
  !s.is_empty() && s.iter().all(c => c >= '0' && c <= '9')
}

///|
fn positive(s : StringView) -> Bool {
  digits(s) && s[0] != '0'
}

///|
pub fn issue_key(
  raw : String,
  repos : Array[Json],
) -> String? raise @failure.TaskFailed {
  let issue = @text.js_trim(raw).to_lower()
  let key = match issue.split("/").collect() {
    ["https:", "", "github.com", owner, repo, "issues", n]
    | ["https:", "", "github.com", owner, repo, "issues", n, ""] if digits(n) =>
      "\{owner}/\{repo}#\{n}"
    _ => {
      let number = issue.strip_prefix("#").unwrap_or(issue[:])
      if digits(number) && repos.length() == 1 {
        "\{string(repos[0]).to_lower()}#\{number}"
      } else {
        issue
      }
    }
  }

  let key = key.strip_prefix("gh:").unwrap_or(key[:])
  if key.strip_prefix("manual:") is Some(id) && name_part(id, extended=false) {
    return Some(key.to_owned())
  }

  guard key.split("#").collect() is [repo, n] &&
    positive(n) &&
    repo.split("/").collect() is [owner, project] &&
    name_part(owner, extended=false) &&
    name_part(project, extended=true) else {
    return None
  }
  Some("gh:\{key}")
}

///|
pub fn assignments(data : Json) -> Json raise @failure.TaskFailed {
  let owners : Map[String, Array[String]] = Map([])
  let unresolved : Array[Json] = []

  for row in array(data) {
    if row is { "active": false, .. } {
      continue
    }

    guard row
      is {
        "active": true,
        "threadId": String(thread),
        "repositories": Array(repos),
        "issues": Array(issues),
        ..
      } else {
      @failure.fail("invalid registration")
    }

    for issue in issues {
      match issue_key(string(issue), repos) {
        None => unresolved.push({ "threadId": Json(thread), "issue": issue })
        Some(key) => {
          let threads = owners.get_or_init(key, () => [])
          if !threads.contains(thread) {
            threads.push(thread)
          }
        }
      }
    }
  }

  { "owners": Json(owners), "unresolved": Json(unresolved) }
}
