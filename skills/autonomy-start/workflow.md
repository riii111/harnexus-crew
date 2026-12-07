# 隔離スレッドで自律性を試す

自律性に対応した harnexus CLI とホストを用意し、使い捨ての親スレッドで試す。

## Issue のない調査

親に「`$autonomy-start`。CI の最長ジョブの調査まで」と依頼し、登録された目的と範囲を確認する。
Issue や dispatch の起動は任意。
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
同じ仕事には同じ `taskId` と依頼メモを使う。
同じ開始依頼を繰り返しても `status` の世代が変わらず、`$autonomy-stop` 後に無効になることを確かめる。

## Worker の報告で親を再開する

1. 親で範囲と到達点を合意し、`launch --autonomy-generation` で Worker を起動する。
   親 ID と開始世代は Worker の最初の依頼に入る。
2. Worker は自身の実スレッドから `harnexus autonomy event` の標準入力に `{threadId,generation,eventId,prompt}` を渡す。
   同じ仕事、ラウンド、候補の報告には同じ `eventId` を使う。
   `done` が示すのは送信結果。
   成果の採否や Owner への通知は別に確認する。
   台帳への記録だけでは親は起動しない。
3. 親は同じスレッドで報告と対象 head を照合し、必要に応じて outcome 台帳に判断を残す。
   到達点が Draft PR ならリンクを返して終える。
   `history` に残るのは送信のメタデータ。
   計画、証拠、会話は元の記録で確認する。
4. 停止後と再開後の両方で、元の世代の報告が親を起動しないことを確かめる。
   停止前に始まった処理は実行が続き、停止後も結果や履歴として残りうる。

## Dots による観測

- 許可されたホストで `harnexus autonomy list` と `status THREAD` を読み、対象の目的、範囲、世代を確認できた場合に探索を始める。
- 親が実在する Observer スレッドを `harnexus autonomy bind` に `{generation,sourceThreadId}` を渡して関連付ける。
  これは同じ OS アカウント内の識別であり、同居プロセスの隔離や Owner の権限付与とは別。
- 発見を共有する直前に `status THREAD` を読み直す。
  元の世代が有効なら、関連付けた Observer 自身から自律イベントで根拠と今の判断に効く理由を送る。
  案件内の判断は親に任せる。
- ホストの状態を読めない、関連付けできない、停止や世代違いがある場合は、案件固有の探索と共有を終える。
  連携できない場合は Owner が通常の会話で知見を渡せる。
  一般的な OSS の情報収集とは別に扱う。
