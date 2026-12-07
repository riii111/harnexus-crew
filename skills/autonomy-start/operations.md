# 自律スレッドの操作手順

## 登録と再開

1. 自律性に対応したローカルの harnexus CLI とホストを用意する。
   現在の実スレッドで、ホストが設定した `CODEX_THREAD_ID` を使う。
   `harnexus call` の標準入力に `{"tool":"read_thread","arguments":{"threadId":"現在のID","turnLimit":1,"includeOutputs":false}}` を渡す。
   対応ホストに接続できた場合に登録へ進む。
   `harnexus autonomy status` はブリッジの接続とは別に登録を示す。
2. 初回または停止後の開始は、`status` で確認した世代を `previousGeneration` に指定する。
   未登録なら `null` を使う。
   JSON エンコーダーで入力を組み立て、`harnexus autonomy start` の標準入力に渡す。

   ```json
   {
     "purpose": "CI の待ち時間の支配要因を特定する",
     "scope": "必須チェックを維持し、調査と比較で完了する",
     "repositories": ["example/app"],
     "previousGeneration": null
   }
   ```

   関連 Issue があれば `issues` に記す。
   合意した期限は UTC の `expiresAt` に、ほかの終了条件と確認方法は `scope` に記す。
   返った `threadId` と `active` を確認する。
   同じ開始依頼なら既存の有効な登録を使う。

再開時は以前の成果、判断、候補を先に確認する。
未完の一片は、新しい世代で新しい `taskId` の委任として起こす。
元の台帳を残し、古い子やイベントの世代は付け替えない。

## 委任・レビュー・差し戻し

自律操作の直前に `status` を読み、元の世代が有効で、目的と範囲が合うことを確認する。
世代は開始時か受け取ったイベントの記録を使う。
自律操作には、有効な世代と接続を確認できた場合に限り、以下のコマンドを使う。
最終判定はホストが行う。

- **委任:** 親から `harnexus-crew launch --autonomy-generation GENERATION --request REQUEST` を実行する。
  既存の request、モデル指定、二重起動防止を使う。
  同じ委任の再実行では元の `taskId` と依頼メモを使う。
- **レビュー:** 親から `harnexus-crew review --autonomy-generation GENERATION --request REVIEW_REQUEST` を実行する。
  既存の request に、実装した Worker の ID を `workerChatId` として入れる。
  既存テンプレート、モデル・思考設定、base/head の検証と記録を使う。
  修正後の候補も同じコマンドで同じレビュアーへ送る。
- **差し戻し:** 親から `harnexus autonomy continue` の標準入力に `{generation,eventId,threadId,prompt}` を渡す。
  `threadId` は対象の子。
  一度の指示には同じ `eventId` を使う。

## 応答不明と復旧

開始の応答が不明なら `status` を読む。
古い要求に新しい世代を割り当てない。

操作が `not_sent` なら、原因を解消してから同じ世代・内容・ID で再実行する。
送達が分からない場合は `harnexus autonomy history`、アプリの履歴、Crew の pending を照合する。
送達不明のイベントを新しい ID で送り直さない。

作成結果が不明なら、親で `harnexus-crew state --request REQUEST` と `harnexus autonomy history` を読み、アプリの実スレッドを確認する。
Owner がその委任で作成されたと確認した子だけを復旧する。
元の親で `harnexus-crew resolve --request REQUEST --sent --thread-id CHILD` を実行する。
レビュアーの復旧には元の review request を使う。
`autonomyBound: true` は元の世代への復旧、`false` は終了済み世代の確認記録を示す。
復旧は新規作成も turn の起動も行わない。
