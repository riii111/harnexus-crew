///|
pub(all) enum SessionKind {
  Implementation
  IndependentReview
}

///|
pub(all) enum Subject {
  Session(String, SessionKind, String)
  Pull(String, String)
  Scope(String)
  Other
}

///|
pub fn subject(key : String) -> Subject {
  guard key.split_once(":") is Some((kind, suffix)) else { return Other }
  let rest = suffix.to_owned()

  // A carried task can disappear while a shorter name survives in the manifest.
  // Split from the reference end so the surviving task cannot inherit its findings.
  match kind {
    "scope" => Scope(rest)
    "pr" => {
      guard rest.rev_find(":https://github.com/") is Some(i) else {
        return Other
      }
      Pull(rest[:i].to_owned(), rest[i + 1:].to_owned())
    }
    "launch" | "review" => {
      guard rest.rev_find(":") is Some(i) else { return Other }

      let step : SessionKind = if kind == "review" {
        IndependentReview
      } else {
        Implementation
      }

      Session(rest[:i].to_owned(), step, rest[i + 1:].to_owned())
    }
    _ => Other
  }
}

///|
pub fn Subject::task_id(self : Subject) -> String? {
  match self {
    Session(task, _, _) | Pull(task, _) | Scope(task) => Some(task)
    Other => None
  }
}
