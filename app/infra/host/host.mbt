///|
pub async fn find_codex_review_project(
  env : @environment.Env,
  caller : String,
) -> String raise @failure.TaskFailed {
  let home = resolve_review_home(env)
  let answer = @bridge.call_app(env, caller, "list_projects", {})
  if answer.outcome != "done" {
    @failure.fail("list_projects failed: \{answer.to_json().stringify()}")
  }

  if @bridge.find_project_id(answer.fields.get("result"), home)
    is Some(project_id) {
    return project_id
  }

  @failure.fail(
    "add \{home} to the Codex app as a project, so reviewers run there instead of in a worktree of their own",
  )
}

///|
fn resolve_review_home(env : @environment.Env) -> String {
  // To avoid creating a worktree for each review, use the existing empty project.
  @store.resolve_real_path_or_self(@path.join([env.home(), "review-home"]))
}
