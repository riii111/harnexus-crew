# 隔離スレッドで自律性を試す

自律性に対応した harnexus CLI とホストを用意し、使い捨ての親スレッドで[操作手順](../skills/autonomy-start/operations.md)を試す。

## Issue のない調査

親に「`$autonomy-start`。CI の最長ジョブの調査まで」と依頼し、登録された目的と範囲を確認する。
この例では Issue や定時 dispatch は使わない。
親だけで調査してもよい。

調査を切り出す場合は、親が依頼メモを用意する。
Worker 用 request の例を示す。
親が実在する絶対パスと harnexus の projectId に置き換える。

```json
{
  "taskId": "ci-baseline-01",
  "projectId": "<projectId>",
  "completionTarget": "implementation",
  "report": {
    "title": "Investigate CI duration",
    "goal": "Identify the longest CI job and explain why it is slow",
    "target": "research",
    "expectedPullRequests": []
  },
  "documentRefs": [
    "/absolute/path/ci-baseline.md",
    "/absolute/path/task-worker/references/research.md"
  ]
}
```

既存の `research.md` を含め、完了条件を調査結果の記録に絞る。
同じ世代で同じ委任を再実行する場合は、同じ `taskId` と依頼メモを使う。
同じ開始依頼を繰り返しても `status` の世代が変わらず、`$autonomy-stop` 後に無効になることを確かめる。

## Worker の報告で親を再開する

1. 親で範囲と到達点を合意し、[委任手順](../skills/autonomy-start/operations.md#委任レビュー差し戻し)で Worker を起動する。
   親 ID と開始世代は Worker の最初の依頼に入る。
2. Worker は起動時の指示に従い、技術的な相談を自律イベントで伝える。
3. 報告が作成応答より先に届いたら、親は実行中の `launch` と Crew の起動記録の確定を待つ。
   親は相談を判断する。
   Worker は自分の候補を独立レビューに送り、届いた送信元と base/head を照合する。
   指摘を反映したら修正後の head を同じレビュアーに渡し、到達点が Draft PR なら親へリンクを返す。
4. 停止後と再開後の両方で、元の世代の報告が親を起動しないことを確かめる。
   停止前に始まった処理は実行が続き、停止後も結果や履歴として残りうる。

## 状態と拒否後の復旧

`harnexus-crew state --parent <親ID> --generation <世代>` は、その親と世代の起動・レビューの記録と照合先を本文なしで表示する。
`autonomyBound` は作成時の接続結果で、`false` は返却できない状態、`null` は未確認を示す。
レビューの記録には、依頼回 `round`、依頼時のPR `prUrl`、資料の参照 `documentRefs`、[影響の調査結果と条件](autonomy-wake.md#影響の調査結果と条件) `impact` も表示する。
現在の世代とスレッドの動作は別に確かめる。

`first_turn_refused` は `resolve --not-sent` で拒否履歴に移せる。
初回が未実行だったと確かめ、原因を直した後、同じ依頼に `--retry-refused --autonomy-generation <世代>` を付けて再依頼する。
結果が `unknown` の場合は再送せず、保留記録、ホスト履歴、実スレッドを照合する。

## レビュー結果の返却の照合

`state --request` と `state --parent` は、自律委任のレビューの記録ごとに `returnDelivery` を表示する。
この項目は、レビュアーが結果を Worker へ返す送信を、ホストがどこまで処理したかを示す。

| `status`         | 意味                                                       |
| ---------------- | ---------------------------------------------------------- |
| `processed`      | ホストが送信処理を確認した                                 |
| `pending`        | ホストが受け付け、結果が未確定                             |
| `not_sent`       | 未送信と確認された                                         |
| `unknown`        | 送達不明                                                   |
| `no_record`      | 依頼の送信記録より後の履歴を確認でき、返却の受領記録がない |
| `unverifiable`   | 照合できない                                               |
| `not_applicable` | 自動照合の対象外                                           |

`processed` が示すのはホストの送信処理までである。
Worker の受理、レビューの合否、タスクの完了は実スレッドで確かめる。
`not_sent` のときは、レビュアーが同じ要求ファイルと内容で再送できる。Cursor では同じ JSON を使う。
`unknown` のときは再送しない。

Crew は依頼ごとに返却用の ID を決めて保存し、レビュアーへの指示文に `reviewId` として入れる。
ID は親、世代、タスク、Worker、依頼回、固定した base と head から決まる。
未送信と確認できた依頼をやり直すと、同じ ID になる。
拒否後の再依頼と、同じ head を含む新たな依頼は、別の ID になる。

自律レビューでは構造化レビューと send に対応したホストが必要であり、Crew は送信前に依頼と返却 ID を登録する。`state --request` の `reviewProtocol` が `1` の依頼では、レビュアーは `review` に固定された base・head、`verdict`、`findingIds`、`evidence` を含める。Worker は `autonomyReturnEventId` を `review-record --review-event` に渡し、更新自体の一意な ID を `--event` に渡す。過去の指摘を更新するときも元の返却 ID を使う。ホストに対応する返却と指摘が記録されていなければ受け付けない。

`harnexus-crew review-status --task-id <タスクID> --worker <Worker ID> --head <完全な SHA>` は、実際のタスク ID と担当・対象版が完全に一致する単一の依頼を照会する。既存の `--task` は `gh:`・`manual:` のキーで照会し、`--task-id` と同時には指定できない。

新方式の合否はホストの返却記録と送達状況、指摘の採否・解決状況から照合する。`review-metrics` の記録は不要である。計測データを復元するときは、親 ID・世代・返却 ID で `harnexus autonomy review-status` を照会し、返却の `taskId`、`reviewerThreadId`、`base`、`head`、`verdict`、`at` をそれぞれ `task`、`reviewer`、`base`、`head`、`verdict`、`at` に写す。`source` は返却 ID、`manager` は依頼の `documentRefs` 先頭、`repo` は対象 PR の `owner/repo` とし、`review-metrics record` に渡す。計測用の復元は返却判定や送達確認を変更しない。

返却 ID の取り違えで元の返却が未記録の場合は、実際の本文・送信者・対象版と送達履歴を照合する。対象依頼の後に別 ID でレビュアーから送達されたことが確定し、元の返却の送達記録がなく復旧できない場合は、`review --request <依頼JSON> --autonomy-generation <世代> --replace-return <別ID>` で同じレビュアーへ新しい依頼回を送る。履歴の範囲外や送達不明の場合は操作を保留する。別 ID の判定を元の依頼の判定として使わない。

自律レビューには構造化レビュー対応ホストが必要である。照会や登録の結果が不明な場合は、同じ ID の記録と送達を照合する。通常レビューと旧方式で開始した依頼の履歴は引き続き照合できる。

旧方式の照合ではホストの送達履歴 `harnexus autonomy history` を読む。
新方式では固定 ID の `harnexus autonomy review-status` で判定と `deliveryOutcome` を照合する。
世代、送信者、種別、ID が一致する受領記録だけを依頼に結び付ける。
旧方式の履歴では、送信者は記録済みのレビュアー、種別は `event` である。
返却本文は読まず、照会で記録を更新しない。

`unverifiable` の理由は `reason` に入る。新方式では判定を照会できないとき `verdict_unavailable`、送達結果が読めないとき `delivery_unavailable` となる。

| `reason`                 | 状況                                              |
| ------------------------ | ------------------------------------------------- |
| `history_unavailable`    | 履歴を取得できない、または形式を読めない          |
| `history_out_of_range`   | 依頼の送信記録が直近200件の履歴にない             |
| `receipt_mismatch`       | 同じ ID の受領記録の送信者か種別が異なる          |
| `outcome_unrecognized`   | 受領記録の結果が `status` の表にない              |
| `delegation_unconfirmed` | Worker の起動記録が依頼と一致しない、または保留中 |
| `reviewer_unknown`       | レビュアーのスレッドが記録にない                  |
| `record_invalid`         | 保存した ID が記録の内容と一致しない              |
| `request_changed`        | 照会中に依頼の記録が変わった                      |

`not_applicable` の理由も `reason` に入る。

| `reason`          | 状況                                             |
| ----------------- | ------------------------------------------------ |
| `legacy_request`  | 返却用 ID を保存する前の版で送った自律委任の依頼 |
| `manual_review`   | 通常のローカルレビュー                           |
| `refused_request` | 初回が拒否され、実行されなかった依頼             |
| `no_request`      | 依頼の記録がない                                 |
| `cloud`           | Cloud での照会                                   |

## Dots による観測

[`$autonomy-wake-setup`](../skills/autonomy-wake-setup/SKILL.md) の初回設定を済ませてから試す。

- 許可したワークスペースで親を開始すると、親がその世代に Observer を許可する。
  Observer の実行で `harnexus observer parents dot` に親が並び、目的・範囲・世代を読めることを確かめる。
- Observer が `harnexus observer event dot` で根拠と今の判断に効く理由を送る。
  親が根拠を評価し、次の調査や計画変更を判断する。
  Worker の報告なしで発見と判断まで届くことを確かめる。
- 停止後は `parents` から親が消えることを確かめる。
  停止前の世代あての発見は、再開して新しい世代で許可し直した後も `rejected` になることを確かめる。
- 実アプリでは、有益な発見と無関係な観測を分けて通知の有無を確認する。
  アプリと OS の通知は、親から Owner への通知とは別に確認する。
