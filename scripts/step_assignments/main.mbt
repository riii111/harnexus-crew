///|
fn variant(name : String) -> String {
  name
  .split("_")
  .map(part => part[:1].to_owned().to_upper() + part[1:].to_owned())
  .collect()
  .join("")
}

///|
let step_names : Map[String, String] = {
  "handoff": "Handoff",
  "implementation": "Implementation",
  "independent_review": "Independent review",
  "review_return": "Review result delivery",
  "review_threads": "PR review threads",
  "conflict": "Merge conflict",
  "ci": "Required CI checks",
  "merge_condition": "Pre-merge condition",
  "completion": "Completion",
  "follow_up": "Post-merge follow-up",
  "pr": "PR monitoring",
  "all": "Overall monitoring",
}

///|
fn runtime(rows : Array[Row]) -> String {
  let out = [
    "// Generated from assignments.sexp by moon run scripts/step_assignments.\n",
    "///|", "pub(all) enum Assignment {",
  ]
  let arms : Array[String] = []
  let order : Map[String, Int32] = Map([])

  for r in rows {
    let name = variant(r.step) + variant(r.status)
    let dynamic = r.actor == "$owner"
    let payload = if dynamic { "(ConditionOwner)" } else { "" }
    out.push("  \{name}\{payload}")

    // The table's first occurrence of a step determines its position on the board.
    if !order.contains(r.step) {
      order[r.step] = order.length()
    }

    let pattern = if dynamic { "\{name}(owner)" } else { name }
    let actor = if dynamic { "owner.wire()" } else { "\"\{r.actor}\"" }
    let fields = "row(\{order[r.step]}, \"\{r.step}\", \"\{r.status}\", \{actor})"
    let branch = "    \{pattern} =>"
    let sep = if branch.length() + 1 + fields.length() > 80 {
      "\n      "
    } else {
      " "
    }

    arms.push(branch + sep + fields)
  }

  out.push(
    (
      #|}
      #|
      #|///|
      #|pub struct Row {
      #|  order : Int32
      #|  step : String
      #|  status : String
      #|  actor : String
      #|}
      #|
      #|///|
      #|fn row(order : Int32, step : String, status : String, actor : String) -> Row {
      #|  { order, step, status, actor, }
      #|}
      #|
      #|///|
      #|pub fn Assignment::row(self : Assignment) -> Row {
      #|  match self {
    ),
  )
  out.append(arms)
  out.push("  }\n}\n")
  out.join("\n")
}

///|
fn readme(rows : Array[Row], original : String) -> String raise {
  let start = "<!-- task-rules -->"
  let end = "<!-- /task-rules -->"
  guard original.split(start).collect() is [before, rest] &&
    rest.split(end).collect() is [_, after] else {
    fail("missing or repeated README markers")
  }
  let out = [
    before.to_owned() + start,
    "| Step | Status | Whose turn |",
    "| --- | --- | --- |",
  ]

  for row in rows {
    let actor = match row.actor {
      "ci" => "CI"
      "$owner" => "Assigned participant"
      _ => variant(row.actor)
    }

    out.push("| \{step_names[row.step]} | `\{row.status}` | \{actor} |")
  }

  out.push(end + after.to_owned())
  out.join("\n")
}

///|
fn format_assignments(rows : Array[Row]) -> String {
  let mut step_width = 0
  let mut status_width = 0

  for row in rows {
    step_width = step_width.max(row.step.length())
    status_width = status_width.max(row.status.length())
  }

  let lines = []

  for i, row in rows {
    if i > 0 && rows[i - 1].step != row.step {
      lines.push("")
    }

    let step = row.step + " ".repeat(step_width + 2 - row.step.length())
    let status = row.status + " ".repeat(status_width + 2 - row.status.length())
    lines.push("(\{step}\{status}\{row.actor})")
  }

  lines.join("\n") + "\n"
}

///|
fn generate(check : Bool) -> Unit raise {
  let dir = "app/workflow/task_state/step_assignments"
  let source = "\{dir}/assignments.sexp"
  let rows = parse(@store.read_regular_text(source))
  let original = @store.read_regular_text("README.md")
  for
    (path, content) in [
      (source, format_assignments(rows)),
      ("\{dir}/assignment.generated.mbt", runtime(rows)),
      ("README.md", readme(rows, original)),
    ] {
    if @store.read_text_if_exists(path) != Some(content) {
      if check {
        fail("stale \{path}: run moon run scripts/step_assignments")
      }

      @store.write_atomic(path, content)
    }
  }
}

///|
fn main {
  try {
    match @env.args()[1:] {
      [] => generate(false)
      ["--check"] => generate(true)
      _ => fail("usage: moon run scripts/step_assignments [-- --check]")
    }
  } catch {
    err => @run.finish({ code: 1, stdout: "", stderr: err.to_string() + "\n", })
  }
}
