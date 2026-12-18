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
レビュー結果の返却を確かめたreviewerは停滞とせず、別の依頼への再レビューは引き続き監視する。
確かめ方は [レビュー結果の返却の判定](#レビュー結果の返却の判定) に従う。

```json
{
  "parent": "親スレッドID",
  "generation": "開始時の世代",
  "observer": "登録済みObserver名",
  "historyReconciled": "確認記録の識別子",
  "resolvedEvents": [],
  "automaticReviewReturn": false,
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

## レビュー結果の返却の判定

`automaticReviewReturn` を `true` にすると、`harnexus-crew state --parent` が示す最新の依頼の [`returnDelivery`](autonomy-workflow.md#レビュー結果の返却の照合) でreviewerの停滞通知を抑える。
既定は `false` で、実依頼での一致率と照合できなかった理由を確かめてから有効にする。
抑えるのはそのreviewerの停滞通知だけである。
workerの停滞、PR、送達不明などの検知と、タスクの完了に必要な `acknowledged` は変わらない。

| `returnDelivery` の `status`                      | 停滞通知を抑える条件（いずれもreviewerの最新ターンが `completed`）                | 根拠（`basis`） |
| ------------------------------------------------- | --------------------------------------------------------------------------------- | --------------- |
| `processed`                                       | `automaticReviewReturn` が `true`                                                 | `automatic`     |
| `processed`                                       | `automaticReviewReturn` が `false` で、その依頼の手動確認が `acceptedReviews` にある | `manual`        |
| `no_record`                                       | その依頼の手動確認が `acceptedReviews` にある                                     | `manual`        |
| `not_applicable`、または項目がない                | 同じbaseとheadが `acceptedReviews` にある                                         | `legacy`        |
| `pending`・`not_sent`・`unknown`・`unverifiable`  | 抑えない。要照合（`reconcile: true`）として、返却先と対象版を実スレッドで確かめる | なし            |

再依頼は返却用IDが変わるため、同じ版でも以前の結果や手動確認を引き継がない。
この依頼単位の照合は `automaticReviewReturn` の値によらず適用する。

手動確認は、reviewerが指定と異なるIDで返却した場合と、自動判定を有効にする前の `processed` のためにある。
`no_record` は、今回の依頼の送信記録から現在までの履歴にその返却用IDの受領記録がないことを示す。
親が実際の返却先と結果を確かめたら、base・head・実際のreviewerのスレッドID・`returnDelivery.eventId` を記録する。

```json
{"base": "レビュー基点のSHA", "head": "レビュー対象のSHA", "reviewer": "reviewerの実スレッドID", "returnEventId": "今回の返却用ID"}
```

返却用IDを持つ依頼では、baseとheadだけの記録で停滞通知を抑えない。
履歴が途切れた場合（`history_out_of_range`・`history_unavailable`）は手動確認を使わず、送達履歴と実スレッドを先に照合する。
手動確認は監視の判定だけに使い、`returnDelivery` が示すホストの送達結果を変えない。

`run` の出力の `reviews` は、レビューごとに次を示す。

| 項目             | 内容                                                                 |
| ---------------- | -------------------------------------------------------------------- |
| `return`         | `returnDelivery` の `status`                                         |
| `reason`         | `returnDelivery` に理由がある場合の `reason`                         |
| `turn`           | reviewerの最新ターンの状態。取得できなければ `null`                  |
| `basis`          | 停滞通知を抑えた根拠。抑えていなければ `null`                        |
| `automaticMatch` | `processed` かつ `completed` か。自動判定が無効の間も一致率を測れる  |
| `reconcile`      | 要照合か                                                             |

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

- 対象とPRの一覧、要照合のレビューの確認、送達履歴を親が維持できる。
- 隔離環境で定期実行、無変化時の無送信、停滞時の配送、親のturn開始、世代違いの拒否を確認した。
- 監視処理そのものと配送経路の停止を別の仕組みで検知し、親または本人に知らせる動作を確認した。
- 最新の実行が `coverage: observed` で完了し、結果不明の配送が残っていない。

条件を満たせないときや途中で崩れたときはheartbeatを維持または再開する。
このコマンドだけではプロセスが起動しなかったことや、配送経路とObserverが同時に停止したことを親に知らせられない。

## 自分の番の一覧

`list` は `run` と同じ観測と[工程別の判定](#工程別の判定)を使い、タスク・工程・次に動く一者ごとの行を表示する。
通知・再送・状態ファイルの更新を行わず、ロックも取らないため、定期実行中でも照会できる。
停滞は状態ファイルに残る前回の観測と比べて判定する。

```sh
python3 -m scripts.autonomy_wake list --manifest /absolute/manifest.json --state /absolute/state.json --actor orchestrator
```

- `--actor <誰の番か>`: その一者の行だけを表示する
- `--all`: 誰の番でもない行（`actor: none`）も表示する

| 項目                 | 内容                                                                             |
| -------------------- | -------------------------------------------------------------------------------- |
| `observedAt`         | 今回の観測時刻（Unix秒）                                                         |
| `previousObservedAt` | 停滞の判定に使った前回の `run` の観測時刻。なければ `null`                       |
| `coverage`           | `gaps` が空で、取得できない行もなければ `observed`。それ以外は `incomplete`      |
| `gaps`               | 取得・判定できなかった範囲                                                       |
| `tasks`              | タスクごとの全体の状態                                                           |
| `rows`               | 行。`task`・`overall`・`step`・`status`・`count`・`actor`・`breakdown` を持つ    |

`breakdown` は行の内訳で、状況と理由ごとに `count` と根拠の参照（`refs`）を持つ。
`refs` はCrewの記録のキー（`session`）と対象版、PRのURLと対象版または指摘ID、送達履歴の記録を指す。
内訳の状況が複数あれば行の `status` は `mixed` になる。
`count` が `null` の行や内訳は件数を取得できていないことを示し、0件ではない。
`carried: true` の内訳は、今回その対象を取得できず、通知済みの前回までの検知を引き継いだもので、現在の件数や現行版の結果ではない。
`run` の出力の `rows` も同じ行を示す。

| `gaps` の `scope` と `reason`            | 取得・判定できない範囲                                                         |
| ---------------------------------------- | ------------------------------------------------------------------------------ |
| `targets`・`collection_unavailable`      | Observerが未設定、または対象を取得できず、今回の担当とPRの状態が分からない     |
| `stall`・`first_observation`             | 前回の観測がなく、停滞を判定できない                                           |
| `history`・`unavailable`                 | 送達履歴を取得できない                                                         |
| `history`・`coverage_unknown`            | 送達履歴の確認が途切れている                                                   |
| `independent_review`・`version_changed`  | 最新の独立レビューの対象版がPRの現行版と異なり、現行版のレビューの記録がない   |

再起動や会話の圧縮の後は、次の順で入力ファイルを見つける。

1. 定期実行の設定（LaunchAgentなら `~/Library/LaunchAgents` のplistの `ProgramArguments`）から `--manifest` と `--state` の絶対パスを読む。
2. 両方のファイルの `parent` と `generation` が、現在の親スレッドIDと開始時の世代に一致することを確かめる。
3. 一致しない、またはファイルがなければ `list` を使わず、`harnexus-crew state --parent <親ID> --generation <世代>` と実スレッドで照合する。

### 工程別の判定

全体の状態（`tasks` と行の `overall`）は上から順に判定する。

| `overall`  | 条件                                                                 |
| ---------- | -------------------------------------------------------------------- |
| `finished` | 親が完了報告を受理した（`acknowledged: true`）                       |
| `working`  | workerかreviewerの最新ターンが実行中                                 |
| `waiting`  | workerとreviewerの最新ターンをすべて取得でき、実行中のものがない     |
| `unknown`  | 上のいずれも確かめられない                                           |

| `step`               | `status`             | `actor`        | 根拠                                                         |
| -------------------- | -------------------- | -------------- | ------------------------------------------------------------ |
| `handoff`            | `pending`            | `orchestrator` | Crewの操作に未確定の記録がある                               |
| `handoff`            | `unconfirmed`        | `orchestrator` | 委任の紐付けを確認できない                                   |
| `implementation`     | `working`            | `worker`       | 引き継ぎを確認でき、workerの最新ターンが実行中               |
| `independent_review` | `requested`          | `reviewer`     | 引き継ぎを確認でき、reviewerの最新ターンが実行中             |
| `review_return`      | `unconfirmed`        | `orchestrator` | reviewerの応答が終わり、停滞通知を抑える条件を満たさない     |
| `review_return`      | `processed`          | `none`         | [停滞通知を抑える条件](#レビュー結果の返却の判定)を満たす    |
| `review_threads`     | `unresolved`         | `unknown`      | PRの未解決スレッド。`count` はスレッド数                     |
| `conflict`           | `conflicting`        | `worker`       | PRの競合判定                                                 |
| `ci`                 | `pending`            | `ci`           | 対象版の必須検査が待機中・実行中。`count` はその数           |
| `ci`                 | `failed`             | `worker`       | 対象版の必須検査の失敗。`count` はその数                     |
| `ci`                 | `required_unknown`   | `orchestrator` | 必須検査がなく、成否を判定できない                           |
| `ci`                 | `passed`             | `none`         | 対象版の必須検査に失敗・保留がない                           |
| `completion`         | `report_unconfirmed` | `orchestrator` | PRが終了し、親が完了報告を受理していない                     |
| `completion`         | `accepted`           | `none`         | 親が完了報告を受理した                                       |
| 対象の工程           | `stalled`・`failed`・`interrupted` | `orchestrator` | 1時間進展がない、またはターンが失敗・中断した  |
| 対象の工程、`pr`、`all` | `unobservable`    | `orchestrator` | 進捗・PR・PRの監視・送達履歴を取得できない、または未確定     |

`review_return` の `unconfirmed` では、内訳の `reason` に `returnDelivery` の `status` と理由が入る。
未解決スレッドは、修正後に残っていても次の担当を決めず `unknown` とする。
引き継ぎを確認できない間は、実行中のターンがあってもその担当の番としない。
PRレビューの依頼と提出、相談、マージ判断、指摘対応の担当の区別、完了報告の受理待ちは判定しない。
