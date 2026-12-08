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

## Dots による観測

以下は接続できた場合の確認手順。
この Skill の登録だけでは既存 Dots とつながらない。

- 許可されたホストで `harnexus autonomy list` と `status THREAD` を読み、対象の目的、範囲、世代を特定する。
  親の許可された履歴から現在の作業と既知の結果を確認してから探索する。
- 親が実在する Observer スレッドを `harnexus autonomy bind` に `{generation,sourceThreadId}` を渡して関連付ける。
- 発見を共有する直前に `status THREAD` を読み直す。
  元の世代が有効なら、関連付けた Observer 自身から自律イベントで根拠と今の判断に効く理由を送る。
  親が根拠を評価し、次の調査や計画変更を判断する。
  Worker の報告なしで発見と判断まで届くことを確かめる。
- 元の世代や関連付けを確認できなくなった時点で、案件固有の探索と共有を終える。
  再開後も古い発見では起動しないことを確認する。
- 実アプリでは、有益な発見と無関係な観測を分けて通知の有無を確認する。
  アプリと OS の通知は、親から Owner への通知とは別に確認する。
