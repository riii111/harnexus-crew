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
      "review --request REQUEST [--model MODEL] [--thinking THINKING] [--update-base] [--recover discard] [--ask FILE] [--autonomy-generation ID] [--retry-refused]"
    "state" =>
      "state [--request REQUEST [--compact] | --parent THREAD --generation ID]"
    "resolve" =>
      "resolve --request REQUEST (--sent | --not-sent) [--thread-id THREAD_ID]"
    "name" => "name --pr PR"
    "watch" => "watch (--status | --link PR)"
    "monitor" =>
      "monitor (init | list | run | accept TASK_ID --worker THREAD_ID) --manifest FILE --state FILE [--actor ACTOR] [--all]"
    "environment" => "environment"
    "check" => "check"
    other => other
  }
}
