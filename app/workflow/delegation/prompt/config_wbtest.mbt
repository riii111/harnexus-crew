///|
test "template paths are optional but must be absolute and unknown fields are rejected" {
  for
    (input, expected) in [
      (
        "{\"templates\":{\"worker\":\"/w\",\"reviewer\":\"/r\"}}", "ok worker=/w reviewer=/r",
      ),
      ("{\"templates\":{}}", "ok worker=- reviewer=-"),
      ("{\"templates\":{\"worker\":\"/w\"}}", "ok worker=/w reviewer=-"),
      ("{\"templates\":{\"reviewer\":\"/r\"}}", "ok worker=- reviewer=/r"),
      ("[]", "/c/task.json is invalid: it must be an object"),
      (
        "{\"templates\":{\"worker\":\"w\"}}", "/c/task.json is invalid: templates.worker must be an absolute path",
      ),
      (
        "{\"templates\":{\"reviewer\":null}}", "/c/task.json is invalid: templates.reviewer must be an absolute path",
      ),
      (
        "{\"templates\":{},\"other\":1}", "/c/task.json is invalid: unknown field \"other\"",
      ),
      (
        "{\"templates\":{\"x\":1}}", "/c/task.json is invalid: unknown field \"templates.x\"",
      ),
    ] {
    let actual = read(input)
    assert_eq((input, actual), (input, expected))
  }
}

///|
test "a config without a templates object is refused" {
  for text in ["{}", "{\"templates\":\"x\"}"] {
    assert_eq(
      read(text),
      "/c/task.json is invalid: templates must be an object",
      msg=text,
    )
  }
}

///|
test "the config sits in harnexus's config directory" {
  let env = @environment.Env::new({ "XDG_CONFIG_HOME": "/xc/../y" })

  inspect(template_config_path(env), content="/y/harnexus/task.json")
}

///|
fn read(text : String) -> String {
  try {
    let config = TemplateConfig::from_json("/c/task.json", @jsonio.parse(text))
    "ok worker=\{config.worker.unwrap_or("-")} reviewer=\{config.reviewer.unwrap_or("-")}"
  } catch {
    @failure.TaskFailed(message) => message
    _ => "not JSON"
  }
}

///|
test "autonomous reviewer uses the configured template without linking the standard worker-direct reply" {
  let repo = @env.current_dir().unwrap()
  let path = "\{repo}/test/fixtures/task-skills/task-review-cycle/references/reviewer.md"
  let fields = @request.sample_reviewer_fields("Codex")
  let standard = render_as(Reviewer, path, fields)
  let autonomous = render_as(AutonomousReviewer, path, fields)

  assert_true(standard.contains("/reply-Codex.md"))
  assert_true(autonomous.contains("(#autonomy-review-return)"))
  assert_false(autonomous.contains("/reply-Codex.md"))
  assert_true(autonomous.contains("$ai-code-review"))
}
