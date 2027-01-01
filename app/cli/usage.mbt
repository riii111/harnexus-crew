///|
fn usage_of(commands : Array[String], name : String) -> String {
  let buffer = StringBuilder()
  buffer.write_string("usage:\n")

  for command in commands {
    buffer.write_string("  \{name} \{usage_line(command)}\n")
  }

  buffer.to_string()
}

///|
let feedback_hint : String = "To report a bug, open an issue at https://github.com/riii111/taskctl/issues with the command you ran and its output."

///|
fn help_run(usage : String) -> @run.CommandRun {
  { code: 0, stdout: "\{usage}\{feedback_hint}\n", stderr: "", }
}

///|
fn usage_error_run(
  usage : String,
  name : String,
  message : String,
) -> @run.CommandRun {
  { code: 2, stdout: "", stderr: "\{usage}\{name}: \{message}\n", }
}

///|
fn usage_line(command : String) -> String {
  match command {
    "launch" =>
      "launch --request REQUEST [--model MODEL] [--thinking THINKING] [--autonomy-generation ID] [--retry-refused]"
    "review" =>
      "review --request REQUEST [--model MODEL] [--thinking THINKING] [--update-base] [--recover discard] [--ask FILE] [--autonomy-generation ID] [--retry-refused] [--replace-return EVENT]"
    "review-status" =>
      "review-status (--task TASK | --task-id ID) --worker THREAD --head SHA [--pr URL]"
    "reports" =>
      "reports [--parent THREAD --generation ID [--task-id ID [--draft-candidates]]]"
    "draft-measurements" => "draft-measurements --parent THREAD --generation ID"
    "report-write" => "report-write --input JSON"
    "report-patch" => "report-patch --input JSON [--retry]"
    "review-record" =>
      "review-record --request REQUEST --event ID [--review-event ID] --finding ID --base SHA --head SHA --decision accepted|rejected|deferred|unknown --resolution resolved|unresolved|unknown\n    For structured reviews, obtain the return ID from state --request and pass it as --review-event; keep the original finding ID, return ID, base and head for later updates. Before the next review, register undecided findings with unknown.\n    Use a new event ID for each change; retry with the same ID and fields. Use unknown for missing values."
    "state" =>
      "state [--request REQUEST [--compact] | --issue OWNER/REPO#123 | --parent THREAD --generation ID]"
    "resolve" =>
      "resolve --request REQUEST (--sent | --not-sent) [--thread-id THREAD_ID]"
    "name" => "name --pr PR"
    "watch" => "watch (--status | --link PR)"
    "bind-observer" => "bind-observer --generation ID"
    "monitor" =>
      "monitor (init | list [--compact] | run | accept TASK_ID --worker THREAD_ID | reserve-delivery --input FILE | record-delivery --input FILE | list-deliveries [--input FILE]) --manifest FILE --state FILE [--actor ACTOR] [--all]"
    "dispatch-state" => "dispatch-state ITEM"
    "environment" => "environment"
    "check" => "check"
    "record-rework" => "record-rework --input JSONL"
    "codex-cloud-worker" =>
      "codex-cloud-worker (get | prepare | cancel | attach) OWNER/REPO TASK_ID [THREAD_ID]"
    other => other
  }
}
