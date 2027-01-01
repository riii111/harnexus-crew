///|
fn report_research_result(value : Json) -> Bool {
  report_fields(value, ["conclusion", "evidence"]) &&
  report_text(@jsonio.field(value, "conclusion")) &&
  report_text_array(@jsonio.field(value, "evidence")) &&
  @jsonio.field(value, "evidence") is Array(items) &&
  !items.is_empty()
}

///|
fn report_research_assessment(value : Json) -> Bool {
  report_fields(value, ["goal", "result", "verdict", "reason"]) &&
  report_text(@jsonio.field(value, "goal")) &&
  report_research_result(@jsonio.field(value, "result")) &&
  @jsonio.field(value, "verdict") is String("confirmed" | "unconfirmed") &&
  report_text(@jsonio.field(value, "reason"))
}

///|
fn report_implementation(
  value : Json,
  repositories : Array[String],
  parent : Bool,
) -> Bool {
  guard report_fields(
      value,
      if parent {
        ["repository", "head", "pr"]
      } else {
        ["repository", "head"]
      },
    ) &&
    value is { "repository": String(repo), "head": head, .. } &&
    commit_id(head) &&
    @pull_request.authorized_url(
      "https://github.com/\{repo}/pull/1",
      repositories,
    ) else {
    return false
  }
  let pr = @jsonio.field(value, "pr")
  !parent ||
  pr is Null ||
  (pr is String(url) && @pull_request.authorized_url(url, [repo]))
}

///|
fn report_heads_match(heads : Json, prs : Array[Json]) -> Bool {
  guard heads is Object(entries) && entries.length() == prs.length() else {
    return false
  }
  let seen : Set[String] = Set([])

  for key, value in entries {
    let canonical = key.to_lower()
    if seen.contains(canonical) ||
      !commit_id(value) ||
      !prs.any(pr => @jsonio.as_text(pr).to_lower() == canonical) {
      return false
    }

    seen.add(canonical)
  }

  seen.length() == prs.length()
}

///|
fn report_head_for(heads : Json, url : String) -> Json {
  guard heads is Object(entries) else { return Json::null() }
  let found = entries
    .iter()
    .filter(fn(entry) { entry.0.to_lower() == url.to_lower() })
    .collect()

  match found {
    [(_, head)] => head
    _ => Json::null()
  }
}

///|
fn report_goal_assessment(
  parent : Json,
  progress : Json,
  worker : Json,
  observed : Array[Json],
) -> Json {
  let target = @jsonio.field(parent, "target")
  let mut verified = false
  let mut reason = "目標に対応する根拠が不足しています"
  let mut evidence : Json = Json::null()

  let finished_handoff = target == Json::string("merge") &&
    worker is String(_) &&
    @jsonio.field(progress, "workerFinished") is True &&
    @jsonio.field(progress, "complete") is False &&
    @jsonio.field(progress, "nextActor") == Json::string("coordinator") &&
    @jsonio.field(progress, "blocker") == Json::string("") &&
    @jsonio.field(progress, "questions") == Json::array([])
  if @jsonio.field(progress, "complete") is True || finished_handoff {
    match target {
      String("research") => {
        let result = @jsonio.field(progress, "researchResult")
        let assessment = @jsonio.field(parent, "researchAssessment")
        evidence = { "result": result, "assessment": assessment }

        if !(worker is String(_)) {
          reason = "親単独の調査には独立した評価がありません"
        } else if !report_research_result(result) {
          reason = "担当の調査結果がありません"
        } else if !report_research_assessment(assessment) {
          reason = "親の評価がありません"
        } else if @jsonio.field(assessment, "goal") !=
          @jsonio.field(parent, "goal") ||
          @jsonio.field(assessment, "result") != result {
          reason = "親の評価と現在の目標または調査結果が一致しません"
        } else if @jsonio.field(assessment, "verdict") ==
          Json::string("confirmed") {
          verified = true
          reason = "担当の調査結果を親が目標に照らして確認しました"
        } else {
          reason = "親が調査結果を未確認と評価しました"
        }
      }
      String("implementation") => {
        let expected = @jsonio.field(parent, "implementationTarget")
        let actual = @jsonio.field(progress, "implementation")
        evidence = { "target": expected, "reported": actual }

        if expected is { "repository": String(repo), "head": head, .. } &&
          actual
          is { "repository": String(actual_repo), "head": actual_head, .. } {
          if repo.to_lower() != actual_repo.to_lower() || head != actual_head {
            reason = "親の指定と担当が報告したリポジトリまたはコミットが一致しません"
          } else if @jsonio.field(expected, "pr") is String(url) {
            if @jsonio.field(progress, "pullRequests") is Array(prs) &&
              prs.any(pr => @jsonio.as_text(pr).to_lower() == url.to_lower()) &&
              report_head_for(@jsonio.field(progress, "heads"), url) == head {
              let matches = observed.filter(item => {
                @jsonio.as_text(@jsonio.field(item, "url")).to_lower() ==
                url.to_lower()
              })

              if matches is [item] {
                evidence = {
                  "target": expected,
                  "reported": actual,
                  "observation": item,
                }

                if @jsonio.field(item, "observation")
                  is { "pr": { "head": observed_head, .. }, .. } &&
                  observed_head == head &&
                  @jsonio.field(item, "fixedChecks")
                  is {
                    "schemaVersion": Number(1, ..),
                    "data": {
                      "head": check_head,
                      "status": "passed",
                      "requiredStatus": "confirmed",
                      "checks": Array(checks),
                      ..
                    },
                    ..
                  } &&
                  check_head == head &&
                  !checks.is_empty() &&
                  checks.all(check => {
                    @jsonio.field(check, "state") == Json::string("SUCCESS")
                  }) {
                  verified = true
                  reason = "指定コミットの必須CIを確認しました"
                } else {
                  reason = "指定コミットと同じ版の必須CIを照合できません"
                }
              } else {
                reason = "指定PRの観測結果を照合できません"
              }
            } else {
              reason = "指定PRまたはその対象版が担当の報告と一致しません"
            }
          } else {
            reason = "指定コミットに結び付く検証結果がありません"
          }
        } else {
          reason = "親の対象または担当のコミット報告がありません"
        }
      }
      String("merge") =>
        if @jsonio.field(progress, "blocker") == Json::string("") &&
          @jsonio.field(progress, "questions") == Json::array([]) &&
          @jsonio.field(progress, "nextActor") is String("coordinator" | "none") &&
          @jsonio.field(parent, "expectedPullRequests") is Array(expected) &&
          !expected.is_empty() &&
          @jsonio.field(progress, "pullRequests") is Array(claimed) &&
          expected.length() == claimed.length() &&
          observed.length() == expected.length() &&
          report_heads_match(@jsonio.field(parent, "expectedHeads"), expected) &&
          report_heads_match(@jsonio.field(progress, "heads"), claimed) &&
          expected.all(pr => {
            claimed.any(item => {
              @jsonio.as_text(pr).to_lower() == @jsonio.as_text(item).to_lower()
            })
          }) &&
          expected.all(pr => {
            let url = @jsonio.as_text(pr)
            let head = report_head_for(
              @jsonio.field(parent, "expectedHeads"),
              url,
            )

            let matches = observed.filter(item => {
              @jsonio.as_text(@jsonio.field(item, "url")).to_lower() ==
              url.to_lower()
            })

            matches is [item] &&
            report_head_for(@jsonio.field(progress, "heads"), url) == head &&
            @jsonio.field(item, "observation")
            is { "pr": { "state": "MERGED", "head": actual, .. }, .. } &&
            actual == head
          }) {
          verified = true
          reason = "指定した全PRと対象版のマージを確認しました"
          evidence = Json::array(observed)
        } else {
          reason = "指定した全PRと対象版のマージを照合できません"
        }
      String("draft_pr") => {
        verified = report_verified(parent, progress, observed)

        reason = if verified {
          "Draft PRとレビュー・必須CIを確認しました"
        } else {
          "Draft PRとレビュー・必須CIを照合できません"
        }
      }
      _ => ()
    }
  } else {
    reason = "完了の申告がありません"
  }

  {
    "verified": Json::boolean(verified),
    "reason": Json::string(reason),
    "evidence": evidence,
  }
}
