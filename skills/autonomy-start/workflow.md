# 起動と観測を試す

autonomy 対応の harnexus CLI・ホストを先に用意する。実行例はそのホスト上の**隔離した、使い捨て可能な親スレッド**を想定する。生のユーザースレッド相手に疑似イベントを送らない。

### 軽量: Issue のない調査

親で「`$autonomy-start`。CI の最長ジョブを調査。変更・PR はなし」と依頼する。登録の目的・範囲を読み返す。Issue も worker も作らなくてよい。調査だけを worker に切り出す場合、親がローカルの短い依頼メモを用意する。例えば次が worker 用の request（親が実在する絶対パスと harnexus の projectId に置き換える）。

```json
{"taskId":"ci-baseline-01","projectId":"<projectId>","completionTarget":"implementation","documentRefs":["/absolute/path/ci-baseline.md","/absolute/path/task-worker/references/research.md"]}
```

この例では既存の research.md を含めることで、調査結果の記録だけを行い、commit・push・PR はしない。同じ仕事なら taskId と依頼メモのパスを固定する。Owner に Issue テンプレートを埋めてもらう必要はない。既存 worker の ID を読み直せても、現在の自律権限の証明にはならない。

同じ開始依頼を繰り返しても `status` の世代は同じ。`$autonomy-stop` 後は inactive。通常の相談を続けても自律性は戻らない。

### 本格: Worker からの返却で同じ親を再開する

1. 親で対象範囲と到達点を合意して開始。既存の手順で request を作り、下準備・調査用 worker を `launch --autonomy-generation` で起動する。親 ID と開始世代は worker の最初の依頼に入る。
2. worker が確かめた結果または相談を入れた JSON `{threadId,generation,eventId,prompt}` を、自身の実スレッドで `harnexus autonomy event` の stdin に渡す。同一報告には同一 eventId を使う（例: 1 つの task・round・candidate につき固定した report ID）。`done` は送信結果であり、成果の受け入れでも Owner 通知でもない。送信前に停止されていたら歴史として結果を残し、起動しない。
3. 親が同じスレッドで報告と対象 head を確認。技術上の疑問は差し戻し・独立レビューで解決し、該当するなら outcome 台帳に最終判断を残す。Owner の指定が Draft PR までならリンクで止める。`history` は送信のメタデータで、計画・証拠・会話の複製ではない。
4. 停止し、古い世代の報告が親を起動しないことを隔離先で確認する。再度開始した後もその古い報告を新しい世代に付け替えない。すでに始まった処理までキャンセルしたとは見なさない。

### Dots による観測

- 新しい常駐サービスや必須の定時報告はない。Dots が許可されたホストの状態を読める場合のみ、`harnexus autonomy list`（active のみ）→ `status THREAD` で目的・範囲・世代を確認して案件固有の探索に着手する。情報がない場合は起動しない。
- 親がその案件について信頼する **実在の** Observer スレッドを `harnexus autonomy bind` の stdin `{generation,sourceThreadId}` で関連付ける。bind は owner の権限を増やさない。同じ OS アカウント内の識別子であり、敵対的な同居プロセスを隔離するセキュリティ境界ではない。
- 発見は「根拠・なぜ今この判断に効くか」で選別し、共有の直前にも `status THREAD` で**元の**世代が有効であることを確かめる。関連付けた Observer 自身のスレッドから gated event を送る。通常の技術判断は親に任せ、別経路からも同じ指示を送らない。
- Dots Cloud からホストの状態を読めない、実スレッドとして関連付けできない、または無効・世代違いなら、案件固有の探索・共有・起動を行わない。ID の偽装、コピーした台帳、生のスレッド送信で迂回しない。必要なら Owner が通常の会話として知見を親に渡せる。一般的な OSS の情報収集とは別。
