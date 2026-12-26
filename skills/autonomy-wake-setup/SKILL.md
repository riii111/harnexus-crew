---
name: autonomy-wake-setup
description: Dotsが有益な発見で元のオーケストレーターを起こせるよう、harnexus の Observer の受け口を初回設定し、定期実行に渡す手順と確認を示す。「Dotsから親を起こしたい」「案件リンクを毎回貼らずに観測させたい」と頼まれたときに使う。
disable-model-invocation: true
---

# Dotsとの初回接続を設定する

初回設定の後は、日常操作を親での `$autonomy-start` と `$autonomy-stop` に集約する。
開始のたびに、承認したワークスペースの親が現世代で Observer を許可し、Observer はリンクなしでその親を見つけて発見を届ける。

## 初回設定

Owner がサンドボックスの外で一度だけ行う。

1. 受け口を有効にし、Observer を登録する。

   ```sh
   harnexus observer enable
   # app を終了し、harnexus open-app で開き直す
   harnexus observer register dot
   ```

   `register` が `"sourceThreadId":"observer:dot"` を返し、`harnexus observer status` の `observers` に `dot` が並ぶことを確かめる。
   やめるときは `harnexus observer unregister dot` で解除する。
2. Observer に見せる親の範囲を Owner と決める。
   業務データを承認された環境の外へ出さないため、許可したワークスペースで開始した親のうち、対象リポジトリがすべて許可リポジトリに含まれる親だけを Observer に許可する。
   `${XDG_CONFIG_HOME:-$HOME/.config}/harnexus/autonomy-observers.json` に、ワークスペースの正規化済み絶対ルートをキーとして記録する。
   値は実際に許可した対象に置き換える。

   ```json
   {
     "/absolute/workspace/path": {
       "observer": "dot",
       "repositories": ["example/app"]
     }
   }
   ```

   設定は本人所有の通常ファイル（0600）としてこのパスに保存する。
   `harnexus-crew bind-observer` は設定ファイル自体がシンボリックリンクなら許可を拒否する。
   再設定では別のワークスペースの記録を上書きしない。
3. 次節を Dots の定期実行の指示文に加える。

## Observer の定期実行に渡す手順

各実行で次の順に進める。

1. **親の発見:** `harnexus observer parents dot` を読む。
   `outcome` が `done` で、`parents` に並んだ親だけを対象にする。
   空ならこの実行を終える。
   リンクやスレッドIDを推測して補わない。
2. **探索:** 親ごとに `purpose`・`scope`・`repositories`・`issues`・`expiresAt` を読み、その範囲で許可された情報源だけを調べる。
   親の判断を変える新事実だけを発見とし、通常の進捗や既知の情報は送らない。
3. **配送:** 送る直前に `parents` を読み直し、同じ `threadId` と `generation` が残っているときだけ送る。
   `eventId` は発見ごとに一度だけ作り、入力と一緒に次の実行でも読める場所に残す。
   `prompt` には根拠と、どの判断に効くかを書く。
   入力は JSON エンコーダーで組み立て、標準入力に渡す。

   ```sh
   printf '%s\n' '{"threadId":"<親>","generation":"<世代>","eventId":"<ID>","prompt":"<発見>"}' | harnexus observer event dot
   ```

4. **結果:** `done` は送信の受付であり、親の起動の証明ではない。
   再送してよいのは `not_sent` のときだけで、同じ `eventId` と同じ入力で送る。
   `pending`・`unknown` は送達が不明なので、新しい ID でも送り直さない。
   `rejected` と `invalid` はその発見を捨てる。
   拒否や失敗を通常のメッセージ送信で代えない。

## 完了の確認

承認したワークスペースで、許可リポジトリだけを対象にした隔離テスト用の親を `$autonomy-start` で開始し、実際の Dots の定期実行から次を順に確かめる。

1. `harnexus observer probe` が終了コード0で終わる。
   失敗したら出力の `step` と `code` を [harnexus の仕様](https://github.com/riii111/harnexus/blob/main/docs/thread-autonomy.md#observer-inbox) と照らす。
2. リンクを渡さずに、`parents` にテスト用の親が並ぶ。
3. 発見を送ると `done` が返る。
   別に、親に turn が始まり、そのスレッドに判断が残ったことを確かめる。
4. 親で `$autonomy-stop` した後、`parents` から消える。
   停止前の世代あてに新しい発見を送ると `rejected` になり、親が起きない。

通った項目を短く報告する。
受付と起動のうち未確認のものを明示し、Owner の操作が必要なら次の一手を一つだけ伝える。
