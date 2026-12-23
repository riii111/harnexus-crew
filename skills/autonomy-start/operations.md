# 自律スレッドの操作手順

## 登録と再開

1. 自律性に対応したローカルの harnexus CLI とホストを用意する。
   現在の実スレッドで、ホストが設定した `CODEX_THREAD_ID` を使う。
   `harnexus call` の標準入力に `{"tool":"read_thread","arguments":{"threadId":"現在のID","turnLimit":1,"includeOutputs":false}}` を渡し、対応ホストに接続できたら登録へ進む。
   `harnexus autonomy status` はブリッジの接続とは別に登録を示す。
2. `status` で確認した世代を `previousGeneration` に指定する（未登録なら `null`）。
   JSON エンコーダーで入力を組み立て、`harnexus autonomy start` の標準入力に渡す。

   ```json
   {
     "purpose": "CI の待ち時間の支配要因を特定する",
     "scope": "必須チェックを維持し、調査と比較で完了する",
     "repositories": ["example/app"],
     "previousGeneration": null
   }
   ```

   手動登録では定時dispatchが同じ仕事を起動しないよう、`issues` には今回担当するIssueをすべて `owner/repo#番号` で指定する。
   実装先と異なる場合もIssue側のリポジトリを使い、参考資料や担当外の兄弟Issueは含めない。
   Issueのない手動登録は台帳の `manual:名前` を使う。
   Owner が設定した定時実行では、承認済みの台帳キーと依頼を `scope` に記し、実装先を `repositories` に含める。起動失敗時の占有を残すため、対象を `issues` に一括登録しない。
   合意した期限は UTC の `expiresAt`、ほかの終了条件と確認方法は `scope` に記す。
   返った `threadId` と `active` を確かめる。
   同じ開始依頼なら既存の有効な登録が返る。
3. 現在の親の実ワークスペースのルートから、同じ実スレッドで `python3 ABSOLUTE_BIND_SCRIPT GENERATION` を実行する。
   `ABSOLUTE_BIND_SCRIPT` はこの Skill に隣接する `../autonomy-wake-setup/bind.py` の実パス、`GENERATION` は開始で返った世代にする。
   初回設定で許可したワークスペースで、対象リポジトリがすべて許可済みなら、この世代に Observer（`observer:<名前>`）を許可する。
   それ以外の場所や範囲では何もせず、許可に失敗しても自律作業は続ける。

再開後、未完の一片は新しい世代で新しい `taskId` の委任として起こす。
古い子やイベントの世代は付け替えない。

## 委任・レビュー・差し戻し

各操作の直前に `harnexus autonomy status` を読み、元の世代が有効で目的と範囲が合うと確かめられたときだけ、以下のコマンドを使う。
世代は開始時か受け取ったイベントの記録を使う。
受理の最終判定はホストが行う。

- **委任:** 親から `harnexus-crew launch --autonomy-generation GENERATION --request REQUEST` を実行する。
  request とモデル指定は通常の `launch` と同じ。
  同じ委任を再実行するときは元の `taskId` と依頼メモを使う。
- **レビュー:** Worker が自分のスレッドから `harnexus-crew review --autonomy-generation GENERATION --request REVIEW_REQUEST` を実行する。
  Worker とレビュアーの手順は起動時の指示文に入る。
  親からレビューを起動しない。
- **差し戻し:** 親から `harnexus autonomy send --request /absolute/path/request.json` を実行する。JSON は `{threadId,prompt}` とし、本人所有のモード 0600 の絶対パス .json ファイルに 128 KiB 以下で保存する。Cursorではホスト提供の `autonomy_send` に同じ JSON を渡す。
  `threadId` は対象の子。
  作成例: サンドボックス内で `umask 077` を指定してから新規ファイルに JSON を書き、送信は別のコマンドで行う。
  未送信と確認された再試行には同じファイルと内容を使う。

## 未完了案件の再確認

Worker やレビューの結果を待つ間は、[モデル外の定期観測](../../docs/autonomy-wake.md)を利用できるか確認する。
同手順の稼働・障害検知条件をすべて満たす間は、無変化時に親を起こす heartbeat を停止する。
条件を満たせない場合は、この親スレッドを起こす heartbeat を `automation_update` で作る。
同じ案件の heartbeat があれば再利用し、作成結果が不明なら既存を確かめて二重に作らない。
親の会話と Crew の起動記録から依頼と対象スレッドを特定し、30分ごとに次を照合するよう指定する。

- 元の世代の状態: `harnexus autonomy status`
- Crew の pending: `harnexus-crew state --request REQUEST`
- 対象スレッドの状態と送達履歴: アプリの実スレッドと `harnexus autonomy history`

未完了のまま1時間進展がなければ対象スレッドを調べる。
送達不明なら、実際の送達を確かめるまで再送しない。
変化がなければ Owner に通知しない。
世代が無効になるか案件が完了したら heartbeat を削除する。
heartbeat はアプリが開いていて Mac が起動中の場合だけ動くため、停止中の検知は保証されない。

## 応答不明と復旧

開始の応答が不明なら `status` を読む。
古い要求に新しい世代を割り当てない。

操作が `not_sent` なら、原因を解消してから同じ世代・内容・ID で再実行する。
送達が分からない場合は `harnexus autonomy history`、アプリの履歴、Crew の pending を照合し、新しい ID で送り直さない。

子の作成結果が不明なら、親で `harnexus-crew state --request REQUEST` と `harnexus autonomy history` を読み、アプリの実スレッドを確かめる。
Owner がその委任で作成されたと確認した子だけを、`harnexus-crew resolve --request REQUEST --sent --thread-id CHILD` で復旧する。

| 復旧する子 | 実行する場所                | `REQUEST`           |
| ---------- | --------------------------- | ------------------- |
| Worker     | 元の親                      | 元の launch request |
| レビュアー | 元の親か依頼元の Worker     | 元の review request |

親と Worker の両方にレビュー記録がある場合は、`workerChatId` に対象の ID を指定する。
結果の `autonomyBound: true` は元の世代への復旧、`false` は終了済み世代の確認記録を示す。
復旧は子の新規作成も turn の起動も行わない。
