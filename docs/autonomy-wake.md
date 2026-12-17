# 自律作業の定期観測

Crewの起動記録、Observerの子スレッド観測、登録済みPR、送達履歴をモデル外で確認する。
正常な進行やCI成功は通知せず、1時間の停滞、CIの失敗、未解決の指摘、送達不明、取得不能をObserver経由で親に届ける。
通常の相談や完了報告は従来どおり直接届ける。

この手順には `harnexus observer progress`、`harnexus-crew`、`gh-loupe`、Python 3が必要である。
Observerの登録と親の世代への許可は [初回設定](../skills/autonomy-wake-setup/SKILL.md) に従う。
対応する `progress` が未導入なら監視不能として扱う。

## 対象の指定

親は対象・PRの網羅性・完了報告の受理をJSONで明示する。
`tasks` のキーはCrewに記録されたtask ID、`worker` はその実スレッドIDである。
全タスクの記録がそろうまで `prsKnown` を `false` にする。
PRがまだないと確認できた場合は `prsKnown: true`、`prs: []` にする。
新たなPRは `prs` に追加する。pr-wakeに正しいworkerで登録されたPRも自動的に確認する。
親が最終報告を受理したタスクだけ `acknowledged` を `true` にする。
子のturn終了だけではタスク完了にならない。
レビュー結果をworkerが受理したら、そのレビューの固定baseとheadを `acceptedReviews` に記録する。
同じ版で終了したreviewerは停滞とせず、別の版への再レビューは引き続き監視する。

```json
{
  "parent": "親スレッドID",
  "generation": "開始時の世代",
  "observer": "登録済みObserver名",
  "historyReconciled": "確認記録の識別子",
  "resolvedEvents": [],
  "tasks": {
    "TASK-1": {
      "worker": "workerの実スレッドID",
      "prsKnown": true,
      "prs": ["https://github.com/owner/repo/pull/1"],
      "acceptedReviews": [{"base": "レビュー基点のSHA", "head": "レビュー対象のSHA"}],
      "acknowledged": false
    }
  }
}
```

`historyReconciled` は、開始前に元の世代の送達履歴と未解決の送達不明を確認した記録を識別する文字列にする。
履歴200件の範囲を超えて確認が途切れたら、実際の送達を照合してから別の識別子に更新する。
送達不明を解決した場合だけ、`resolvedEvents` に `[caller, kind, eventId]` を追加する。
履歴から消えたことは解決の証拠にならない。
ファイルは本人だけが読める場所に置き、更新時は一時ファイルから原子的に置き換える。

## 実行

リポジトリのルートを作業ディレクトリとし、絶対パスを指定する。
世代ごとに新しい状態ファイルを一度だけ初期化する。
状態ファイルが消失・破損した場合は同じ世代で再初期化せず、送達履歴と実際のスレッドを照合する。

```sh
python3 -m scripts.autonomy_wake init --manifest /absolute/manifest.json --state /absolute/state.json
python3 -m scripts.autonomy_wake run --manifest /absolute/manifest.json --state /absolute/state.json
```

`run` は1回分の観測を行う。
状態と送信内容は送信前に保存され、`not_sent` のときだけ同じ内容を再送する。
結果不明や送信途中の終了では同じ事象を自動再送せず、別の事象は別に届ける。
元のイベントの `done` を履歴で確認するか、照合済みの識別子を `resolvedEvents` に追加すると保留を解消する。
出力の `coverage: incomplete`、不明な配送、コマンドの失敗は従来のheartbeatで調べる。
`coverage: observed` はその回の取得結果であり、親のturn開始や通知の受理を保証しない。

macOSではLaunchAgentの `StartInterval` を1800秒にして `run` を定期実行できる。
`ProgramArguments` にPythonの絶対パス、`-m`、`scripts.autonomy_wake`、`run`、上記の引数を順に指定し、`WorkingDirectory` を安定したこのチェックアウトの絶対パスにする。
LaunchAgentの `PATH` に各コマンドを含め、標準エラーを確認できる場所に保存する。
同時実行は状態ファイルのロックで拒否する。

次の条件をすべて満たした場合は、既存のheartbeatを停止できる。
この間は変化のない定期観測でモデルを起動しない。

- 対象とPRの一覧、各レビューの受理、送達履歴を親が維持できる。
- 隔離環境で定期実行、無変化時の無送信、停滞時の配送、親のturn開始、世代違いの拒否を確認した。
- 監視処理そのものと配送経路の停止を別の仕組みで検知し、親または本人に知らせる動作を確認した。
- 最新の実行が `coverage: observed` で完了し、結果不明の配送が残っていない。

条件を満たせないときや途中で崩れたときはheartbeatを維持または再開する。
このコマンドだけではプロセスが起動しなかったことや、配送経路とObserverが同時に停止したことを親に知らせられない。
