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
同じ世代で同じ委任を再実行する場合は、同じ `taskId` と依頼メモを使う。
同じ開始依頼を繰り返しても `status` の世代が変わらず、`$autonomy-stop` 後に無効になることを確かめる。

## Worker の報告で親を再開する

1. 親で範囲と到達点を合意し、`launch --autonomy-generation` で Worker を起動する。
   親 ID と開始世代は Worker の最初の依頼に入る。
2. Worker は自身の実スレッドから `harnexus autonomy event` の標準入力に `{threadId,generation,eventId,prompt}` を渡す。
   同じ仕事、ラウンド、候補の報告には同じ `eventId` を使う。
   `done` が示すのは送信結果。
   成果の採否や Owner への通知は別に確認する。
   台帳への記録だけでは親は起動しない。
3. 作成の応答より先に報告が届いたら、親は実行中の `launch` が終わり、Crew の起動記録が確定してから報告と対象 head を照合する。
   レビューが必要なら、実装した Worker の ID を `workerChatId` に入れた通常の review request を用意する。
   親が `harnexus-crew review --autonomy-generation GENERATION --request REVIEW_REQUEST` を実行する。
   返却された判定と head を確認する。
   修正後は新しい head を同じレビュアーに渡す。
   必要に応じて outcome 台帳に判断を残す。
   到達点が Draft PR ならリンクを返して終える。
   `history` に残るのは送信のメタデータ。
   計画、証拠、会話は元の記録で確認する。
4. 停止後と再開後の両方で、元の世代の報告が親を起動しないことを確かめる。
   停止前に始まった処理は実行が続き、停止後も結果や履歴として残りうる。

## 作成済みの子を復旧する

作成の送達が不明なら、親で `harnexus-crew state --request REQUEST` と `harnexus autonomy history` を読み、アプリの実スレッドを確認する。
Owner が**その委任の結果として作られた子**と確認できた場合だけ復旧する。
元の親で `harnexus-crew resolve --request REQUEST --sent --thread-id CHILD` を実行する。
レビュアーの場合は元の review request を使う。
復旧コマンドは新規作成も turn の起動も行わない。
`autonomyBound: true` なら元の世代で結果返却と差し戻しが可能になり、`false` なら終了済みの世代の確認記録だけが残る。
確認が取れない場合は保留し、新しい ID による再送や台帳削除で迂回しない。

## 停止後に同じ目的へ取り組む

Owner が同じ親で明示的に開始し直した場合も、前の世代の子やイベントは引き継がない。
以前の成果・判断・候補を先に確認し、未完の一片だけを新しい世代で新しい `taskId` の委任として起こす。
必要なら元の台帳や成果への参照を新しい依頼メモに残す。
元の台帳を消したり、古いイベントを新しい世代に付け替えたりしない。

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
