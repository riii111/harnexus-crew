///|
pub fn report_target_allowed(target : Json, request : Json) -> Bool {
  let allowed = @jsonio.field(request, "completionTarget")
  let research_only = @jsonio.field(request, "documentRefs") is Array(refs) &&
    refs.any(reference => {
      reference is String(path) && path.has_suffix("/references/research.md")
    })
  !(research_only && target != Json::string("research")) &&
  !(target == Json::string("merge") && allowed != Json::string("merge")) &&
  !(target == Json::string("draft_pr") &&
  !(allowed is String("draft_pr" | "merge"))) &&
  allowed is String("implementation" | "draft_pr" | "merge")
}
