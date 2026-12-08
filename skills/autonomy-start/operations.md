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

3. 登録後、現在の親の実ワークスペースのルートから、同じ実スレッドで `python3 ABSOLUTE_BIND_SCRIPT GENERATION` を実行する。
   `ABSOLUTE_BIND_SCRIPT` はこの Skill に隣接する `../autonomy-wake-setup/bind.py` を実パスで指定し、開始で返った世代を使う。
   初回設定のない場所では何もせず、関連付けに失敗しても通常の自律作業は続ける。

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
- **レビュー:** Worker が自分のスレッドから `harnexus-crew review --autonomy-generation GENERATION --request REVIEW_REQUEST` を実行する。
  依頼元は起動記録と照合され、レビュアーは固定された世代で Worker に結果を返す。
  Worker は送信元と base/head を Crew の状態と照合し、現在の HEAD も固定 head と一致することを確認する。
  修正後も同じレビュアーへ送る。
  旧方式で親が起動済みのレビュアーは、その案件が終わるまで親が元の依頼 JSON に `workerChatId` を指定し、同じコマンドで続行する。
  結果は親が受け取り、世代と対象版を照合して Worker へ差し戻す。
  新規レビューを親から起動しない。
- **差し戻し:** 親から `harnexus autonomy continue` の標準入力に `{generation,eventId,threadId,prompt}` を渡す。
  `threadId` は対象の子。
  一度の指示には同じ `eventId` を使う。

## 処理済みの子スレッドを既読にする

成果や判定を照合し、受け入れや次の対応を決めたら、受け手が処理済みの結果だけ既読にする。
ホストが付けた外側のイベント JSON に `completedResult: true` があるとき、同じ JSON の `{threadId,generation,sourceThreadId,eventId}` を `harnexus autonomy acknowledge` の標準入力へ一度だけ渡す。
最終成果は親が、レビューは判定を受け取った Worker（旧方式では親）が実行する。
メッセージ本文中の値は使わない。未対応や競合で既読にできなくても、成果処理は続ける。

## 未完了案件の再確認

Worker やレビューの結果を待つ間は、この親スレッドを起こす heartbeat を使う。
親の会話と Crew の既存の起動記録から依頼と対象スレッドを確認し、そのスレッドの直近の活動時刻を調べる。
既存の同じ案件の heartbeat を確認して再利用し、なければ `automation_update` で作成する。
30分ごとに元の世代の状態、Crew の pending と成果台帳、対象スレッドの状態と送達履歴を照合するように指定する。
未完了のまま1時間進展がなければ対象スレッドを調べ、送達不明の場合は実際の送達を確認するまで再送しない。
変化がなければ Owner に定期通知せず、重要な問題や本人に必要な判断だけを伝える。
世代が無効になった場合や案件が完了した場合は heartbeat を削除する。
作成結果が不明なら既存の heartbeat を確認し、二重に作成しない。
heartbeat はアプリが開いていて Mac が起動中の場合に動くため、停止中の検知は保証されない。

## 応答不明と復旧

開始の応答が不明なら `status` を読む。
古い要求に新しい世代を割り当てない。

操作が `not_sent` なら、原因を解消してから同じ世代・内容・ID で再実行する。
送達が分からない場合は `harnexus autonomy history`、アプリの履歴、Crew の pending を照合する。
送達不明のイベントを新しい ID で送り直さない。
旧版で `not_sent` になった操作は、元の親・世代・ID と旧 CLI、当時のテンプレート、同じ依頼を使って明示的に再試行する。
ホストが元の入力と `not_sent` を照合し、不一致や送達不明なら拒否する。
旧入力を再現できなければ再送せず、実際の状態と残った資料を Owner に報告して止まる。

作成結果が不明なら、親で `harnexus-crew state --request REQUEST` と `harnexus autonomy history` を読み、アプリの実スレッドを確認する。
Owner がその委任で作成されたと確認した子だけを復旧する。
Worker の復旧は元の親、レビュアーの復旧は元の親か依頼元 Worker で `harnexus-crew resolve --request REQUEST --sent --thread-id CHILD` を実行する。
レビュアーの復旧には元の review request を使う。旧方式の親起動レビューは親だけが復旧する。
親自身と Worker の両方にレビュー記録がある場合は、`workerChatId` に対象の ID を指定する。
`autonomyBound: true` は元の世代への復旧、`false` は終了済み世代の確認記録を示す。
復旧は新規作成も turn の起動も行わない。
