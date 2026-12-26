///|
fn normalize_links(source : String) -> String raise @failure.TaskFailed {
  // Older installations still point at the two templates with literal targets.
  let template = source
    .replace_all(old="](../../task-worker/SKILL.md)", new="]({worker_skill})")
    .replace_all(
      old="](../../ai-code-review/SKILL.md)",
      new="]({review_skill})",
    )
    .replace_all(
      old="](../SKILL.md#レビュー時の確認事項)",
      new="]({review_checklist}#レビュー時の確認事項)",
    )
    .replace_all(old="](reply-{reply_to}.md)", new="]({reply_path})")

  // A prefixed legacy target would bypass the autonomous return route.
  if template.contains("reply-{reply_to}.md") {
    @failure.fail(
      "unsupported template link; use {reply_path} for reviewer replies",
    )
  }

  for target in template.split("](").drop(1) {
    if target.has_prefix("/") ||
      target.has_prefix("#") ||
      target.has_prefix("https://") ||
      target.has_prefix("http://") ||
      target.has_prefix("{pr_url})") ||
      target.has_prefix("{checkout})") ||
      target.has_prefix("{worker_skill})") ||
      target.has_prefix("{review_skill})") ||
      target.has_prefix("{review_checklist})") ||
      target.has_prefix("{review_checklist}#") ||
      target.has_prefix("{reply_path})") {
      continue
    }

    @failure.fail(
      "unsupported template link; use an explicit link field or an absolute target",
    )
  }

  template
}

///|
fn resolve_link(
  kind : TemplateKind,
  folder : String,
  name : String,
  fields : Map[String, String],
) -> String raise @failure.TaskFailed {
  let target = match (kind, name) {
    (Worker, "worker_skill") => "../../task-worker/SKILL.md"
    (Reviewer | AutonomousReviewer, "review_skill") =>
      "../../ai-code-review/SKILL.md"
    (Reviewer | AutonomousReviewer, "review_checklist") => "../SKILL.md"
    (AutonomousReviewer, "reply_path") => return "#autonomy-review-return"
    (Reviewer, "reply_path") => reply_file(folder, fields.get("reply_to"))
    _ => @template.unknown_field(name)
  }

  let file = @path.resolve(cwd=folder, [folder, target])
  if !@store.is_file(file) {
    @failure.fail("links to \{file}, which is not a file")
  }

  let real = @store.resolve_real_path_or_self(file)
  if @text.has_space(real) ||
    real
    .code_units()
    .iter()
    .any(fn(unit) { unit == '(' || unit == ')' || unit == '#' || unit == '\\' }) {
    @failure.fail(
      "links to \{real}, whose path has a space, parenthesis, # or backslash",
    )
  }

  real
}

///|
fn reply_file(
  folder : String,
  reply : String?,
) -> String raise @failure.TaskFailed {
  guard reply is Some("Codex" | "Claude" | "Cloud" | "Cursor" | "T3") else {
    @failure.fail("unsupported reviewer reply destination")
  }

  let ai = reply.unwrap()
  let file = "reply-\{ai}.md"

  if (ai == "Codex" || ai == "Claude") &&
    !@store.is_file(@path.join([folder, file])) {
    return "reply-\{ai.to_lower()}.md"
  }

  file
}
