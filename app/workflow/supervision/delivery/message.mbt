///|
fn partition(value : String) -> (String, String) {
  match value.split_once(":") {
    Some((key, rest)) => (key.to_owned(), rest.to_owned())
    None => (value, "")
  }
}

///|
fn finding_text(
  target : String,
  reason : String,
  tasks : Array[String],
) -> String {
  let (kind, rest) = partition(target)
  if kind == "scope" {
    return "監視対象を取得できません（\{reason}）: \{rest}"
  }

  let (category, detail) = partition(reason)
  let message = match category {
    "stalled" => "進捗が60分以上確認できません"
    "failed" => "turnが失敗しました"
    "interrupted" => "turnが中断されました"
    "unavailable" => "進捗を取得できません"
    "collection_unavailable" => "監視対象を取得できません"
    "crew_pending" => "Crewの操作に未確定の記録があります"
    "binding_unconfirmed" => "委任の紐付けを確認できません"
    "delivery_unknown" => "送達を確認できません"
    "coverage_unknown" => "送達履歴の確認が途切れています"
    "ci_failed" => "必須CIが失敗しました"
    "ci_unknown" => "必須CIを判定できません"
    "pr_watch_unavailable" => "PRの監視を確認できません"
    "pr_notice_pending" => "PRの指摘が未処理です"
    "pr_unavailable" => "PRを取得できません"
    "pr_conflict" => "PRにコンフリクトがあります"
    "pr_closed" => "PRがクローズされました"
    "pr_merged" => "PRがマージされました"
    "review_unresolved" => "未解決のレビュー指摘があります"
    _ => reason
  }

  let mut subject = target
  let mut extra = detail

  if kind is ("launch" | "review" | "pr") && rest.contains(":") {
    let (first, tail) = partition(rest)
    let mut task = first
    let mut reference = tail

    for candidate in tasks {
      if candidate.length() > task.length() && rest.has_prefix(candidate + ":") {
        task = candidate
        reference = rest[task.length() + 1:].to_owned()
      }
    }

    let role = match kind {
      "launch" => "ワーカー"
      "review" => "レビュアー"
      _ => "PR"
    }

    subject = "\{task}（\{role}: \{reference}）"

    if kind == "pr" {
      if detail == reference {
        extra = ""
      } else if detail.has_prefix(reference + ":") {
        let label = if category == "review_unresolved" {
          "指摘"
        } else {
          "対象版"
        }

        extra = label + ": " + detail[reference.length() + 1:].to_owned()
      }
    }
  }

  if extra.is_empty() {
    message + ": " + subject
  } else {
    "\{message}（\{extra}）: \{subject}"
  }
}
