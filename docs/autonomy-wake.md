# 自律作業の定期観測

Crewの起動記録、Observerの子スレッド観測、登録済みPR、送達履歴をモデル外で確認する。
正常な進行やCI成功は通知せず、1時間の停滞、CIの失敗、未解決の指摘、送達不明、取得不能をObserver経由で親に届ける。
通常の相談や完了報告は従来どおり直接届ける。

監視には `monitor` を含む `harnexus-crew`、`harnexus observer progress`、`pr-wake`、`gh-loupe` を使う。
インストールしたCrewから直接実行でき、監視のたびにPythonやチェックアウトを用意する必要はない。
Observerの登録と親の世代への許可は [初回設定](../skills/autonomy-wake-setup/SKILL.md) に従う。
通常のCrewコマンドにはObserverの許可も定期実行の設定も不要である。
Observerを許可しても定期実行は始まらない。
対応する `progress` が未導入なら監視不能として扱う。

## 旧版からの移行

1. 旧版の定期実行を停止し、実行中の処理が終わるまで待つ。新旧のジョブを並行して動かさない。
2. `monitor` を含むCrewを導入し、旧設定の `--manifest` と `--state` の絶対パスを引き継ぐ。
   親と世代が一致する既存の状態ファイルには、停滞の計時と送達履歴が残っているため、`init` を実行しない。
3. 同じ実行ユーザーと環境で [`monitor list`](#自分の番の一覧) を実行し、対象と取得できない範囲を確認する。
4. [定期実行の設定](#実行)を `harnexus-crew monitor run` に切り替え、1つのジョブだけを再開する。

旧版の進捗記録を読み替える処理は、旧版で監視を始めたすべての世代が終了するまで残す。

## 対象の指定

同じ親・世代に属する一意の確定起動記録は、`list` と `run` が自動で対象に加える。
明示設定はPR一覧やレビュー条件の管理に使う。
`tasks` のキーはCrewに記録されたtask ID、`worker` はその実スレッドIDである。
PRの一覧が確定していないタスクだけ `prsKnown` を `false` にする。
同じ親・世代でのタスクIDの重複やworkerの不一致があると、該当タスクの観測を保留する。
PR一覧の未確定は `prs_unconfirmed` として示し、workerの進捗は引き続き観測する。
全体の `coverage` は `incomplete` となり、他のタスクの進捗やCI失敗の通知は継続する。
親・世代への許可を確認できない場合は `run` 全体を停止する。
PRがまだないと確認できた場合は `prsKnown: true`、`prs: []` にする。
新たなPRは `prs` に追加する。pr-wakeに正しいworkerで登録されたPRも自動的に確認する。
親は成果と到達点を確認してから、親スレッドで次を実行する。

```sh
harnexus-crew monitor accept TASK_ID --worker WORKER_THREAD_ID --manifest /absolute/manifest.json --state /absolute/state.json
```

受理は親・世代・タスク・一意の確定起動とworkerを照合し、状態ファイルへ記録する。
同じ受理の再実行は安全であり、従来の `acknowledged: true` も有効である。
Workerがレビュー依頼に書いた[条件](#影響の調査結果と条件)のうち、親が完了を受理したものだけ、そのIDを `acceptedConditions` に追加する。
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
      "acceptedReviews": [
        { "base": "レビュー基点のSHA", "head": "レビュー対象のSHA" }
      ],
      "acceptedConditions": [],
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

定期監視は、`harnexus-crew state --parent` が最新の依頼について示す [`returnDelivery`](autonomy-workflow.md#レビュー結果の返却の照合) を使い、返却を確かめたreviewerの停滞通知を抑える。
抑えるのはそのreviewerの停滞通知だけである。
workerの停滞、PR、送達不明の検知と、タスクの完了に必要な `acknowledged` は変わらない。

停滞通知を抑えるには、reviewerの最新ターンが `completed` で、次のいずれかの行に当てはまる必要がある。
`basis` は `run` の出力に表示される根拠である。

| `status`         | `automaticReviewReturn` | `acceptedReviews` に必要な記録 | `basis`     |
| ---------------- | ----------------------- | ------------------------------ | ----------- |
| `processed`      | `true`                  | なし                           | `automatic` |
| `processed`      | `false`                 | その依頼の手動確認             | `manual`    |
| `no_record`      | 問わない                | その依頼の手動確認             | `manual`    |
| `not_applicable` | 問わない                | 同じbaseとheadの記録           | `legacy`    |

`automaticReviewReturn` の既定は `false` である。
実依頼での一致率と照合できなかった理由を確かめてから `true` にする。
`returnDelivery` を出力しない旧版のCrewの依頼は `not_applicable` と同じに扱う。

`status` が `pending`、`not_sent`、`unknown`、`unverifiable` の依頼は要照合である。
停滞通知を抑えず、出力の `reconcile` を `true` にする。
親は返却先と対象版を実スレッドで確かめる。
`reason` が `history_out_of_range` か `history_unavailable` の依頼では、履歴から記録の欠落を証明できない。
手動確認を使わず、送達履歴の照合を先に行う。

手動確認は、reviewerが指定と異なるIDで返却した依頼と、自動判定を有効にする前の `processed` の依頼に使う。
親が実際の返却先と結果を確かめ、base、head、reviewerの実スレッドID、`returnDelivery.eventId` を記録する。

```json
{
  "base": "レビュー基点のSHA",
  "head": "レビュー対象のSHA",
  "reviewer": "reviewerの実スレッドID",
  "returnEventId": "今回の返却用ID"
}
```

再依頼では返却用IDが変わるため、同じ版でも以前の結果と手動確認は使われない。
返却用IDを持つ依頼では、baseとheadだけの記録で停滞通知を抑えない。
手動確認は監視の判定だけに使い、`returnDelivery` が示すホストの送達結果を変えない。

`run` の出力の `reviews` は、レビューごとに次を示す。

| 項目             | 内容                                                             |
| ---------------- | ---------------------------------------------------------------- |
| `return`         | `returnDelivery` の `status`                                     |
| `reason`         | `returnDelivery` に理由がある場合の `reason`                     |
| `turn`           | reviewerの最新ターンの状態。取得できなければ `null`              |
| `basis`          | 停滞通知を抑えた根拠。抑えていなければ `null`                    |
| `automaticMatch` | `processed` かつ `completed` なら `true`。自動判定が無効でも示す |
| `reconcile`      | 要照合なら `true`                                                |

## 実行

対象と状態のファイルは絶対パスで指定する。
世代ごとに新しい状態ファイルを一度だけ初期化する。
状態ファイルが消失・破損した場合は同じ世代で再初期化せず、送達履歴と実際のスレッドを照合する。

```sh
harnexus-crew monitor init --manifest /absolute/manifest.json --state /absolute/state.json
harnexus-crew monitor run --manifest /absolute/manifest.json --state /absolute/state.json
```

`run` は1回分の観測を行う。
送信前に状態と通知内容を保存し、`not_sent` のときだけ再送する。
通知に含まれる事象がすべて継続していれば、元のイベントIDと本文で再送する。
一部だけ継続を確認でき、残りを観測できない場合は、それぞれに新しいイベントIDを割り当て、確認できた分を送り、未確認分を保留する。
結果不明や送信途中の終了では同じ事象を自動再送せず、別の事象は別に届ける。
元のイベントの `done` を履歴で確認するか、照合済みの識別子を `resolvedEvents` に追加すると保留を解消する。
`run` は、対象・進捗・委任の紐付け・PR・必須CI・送達履歴のいずれかを確認できない場合や、送達の保留が残る場合に `coverage: incomplete` を返す。
`incomplete` やコマンドの失敗は従来のheartbeatで調べる。
`coverage: observed` はその回の取得結果であり、親のturn開始や通知の受理を保証しない。

macOSではLaunchAgentの `StartInterval` を1800秒にして `run` を定期実行できる。
`ProgramArguments` に `harnexus-crew` の絶対パス、`monitor`、`run`、上記の引数を順に指定する。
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

`list` は、タスクと工程と次に動く一者の組ごとに1行を表示する。
観測と[工程別の判定](#工程別の判定)は `run` と共通で、`run` の出力の `rows` も同じ行を示す。
`list` は通知も再送も状態ファイルの更新もせず、ロックも取らないため、定期実行中でも照会できる。
停滞は、状態ファイルに残る前回の `run` の観測と比べて判定する。
`list` は初回の観測や着目点の記録漏れも `gaps` に含めるため、`run` と `coverage` が異なることがある。

```sh
harnexus-crew monitor list --manifest /absolute/manifest.json --state /absolute/state.json --actor orchestrator --compact
```

- `--actor <誰の番か>`: その一者の行だけを表示する
- `--all`: 誰の番でもない行も表示する
- `--compact`: 一覧から `tasks` と `evidence` を省き、行の内訳に次の行動を示す `nextAction` を添える。監視コマンドでは `list` だけで使える

短縮表示では `breakdown[].refs` で対象を確認する。
たとえば `verify_completion` は完了報告の確認、`verify_return` はレビュー返却の照合、`restore_observation` は観測の復旧を促す。
担当で絞っても `coverage` は全体を示し、表示対象外の行で観測できなかった対象と理由も `gaps` に残る。
マージを判断するときは `--compact` を外して根拠を取得する。

短縮表示の `reviewProgress` は、担当者で絞り込んでも監視中の独立レビューをセッションごとに示す。
`round` は拒否された依頼も含む依頼回、`turn` はレビュー担当の直近の状態、`elapsedSeconds` は初回依頼から一覧の観測時点までの累計秒数を示す。
修正中や返却後の時間も含み、再依頼でリセットされない。旧記録などで初回時刻が分からない場合や初回時刻が未来の場合は `null` になる。
`workerTurn` は作業担当の直近の状態、`return` は返却の送達状態を示す。
`next` は返却と担当状態に基づく確認先であり、操作の実行や許可を意味しない。
返却済みで担当が作業中なら `wait`、担当のターンが終了・失敗・中断していれば `check_worker`、観測できなければ `restore_observation` を示す。
返却や依頼が確認できなければ `verify_return` を示し、再送を判断しない。
`previousInterruption`、`resumeReason`、`ownerHold` は現在の観測元から取得できないため `unknown` とする。
本人の保留、対象版、レビュー判定や未解決事項を別途確認する。
長引いた案件は通常表示で対象版や判定の変化を確認する。

一覧は親と世代ごとに構造化レビューの返却をまとめて確認する。
判定を載せる際にもう一度まとめて照会し、依頼、対象版、保留記録、指摘が変わった場合や送達を確認できない場合は合格としない。
定期監視の `run` はGitHubの提出済みレビュー一覧の取得を省く。
独立レビューの返却、CI、競合、未解決の指摘ID、取得前後のPRの版は引き続き確認する。

通常の出力は次の項目を持つ。

| 項目                 | 内容                                                               |
| -------------------- | ------------------------------------------------------------------ |
| `observedAt`         | 今回の観測時刻をUnix秒で示す                                       |
| `previousObservedAt` | 停滞の判定に使った前回の観測時刻。前回の観測がなければ `null`      |
| `coverage`           | 絞り込み前に `gaps` または `unobservable` の内訳があれば `incomplete`、なければ `observed` |
| `gaps`               | 取得または判定できなかった範囲                                     |
| `tasks`              | タスクごとの全体の状態                                             |
| `rows`               | 行                                                                 |
| `evidence`           | PRごとの[マージ判断の根拠](#マージ判断の根拠)                      |

行は次の項目を持つ。

| 項目        | 内容                                                              |
| ----------- | ----------------------------------------------------------------- |
| `task`      | タスクID。特定のタスクに属さない行は `null`                       |
| `overall`   | そのタスクの全体の状態                                            |
| `step`      | 工程                                                              |
| `status`    | 状況。内訳の状況が複数あれば `mixed`                              |
| `count`     | 件数。取得できていなければ `null` で、0件を意味しない             |
| `actor`     | 次に動く一者。誰の番でもなければ `none`                           |
| `breakdown` | 状況と理由ごとの内訳。それぞれ `count` と根拠の参照 `refs` を持つ |

`refs` は、Crewの記録のキーと対象版、PRのURLと対象版または指摘ID、送達履歴の記録のいずれかを指す。
内訳の `carried` が `true` なら、今回その対象を取得できず、通知済みの検知を前回までの観測から引き継いでいる。
引き継いだ内訳は、現在の件数も現行版の結果も示さない。

`gaps` は、取得または判定できなかった範囲を `scope` と `reason` で示す。
タスク単位の欠落には `task` が付く。
対象全体を取得できない場合、`list` は `collection_unavailable` の `detail` に、`run` は `collectionError` に原因を示す。
取得不能が続く間に原因だけが変わっても、通知は繰り返さない。

| `scope`              | `reason`                  | 取得または判定できない範囲                                                   |
| -------------------- | ------------------------- | ---------------------------------------------------------------------------- |
| `targets`            | `collection_unavailable`  | Observerが未設定、または対象を取得できず、担当とPRの今回の状態が分からない   |
| `targets`            | `prs_unconfirmed`         | このタスクのPR一覧が未確定                                                   |
| `targets`            | `worker_mismatch`         | 起動・レビュー記録の担当と指定したworkerが一致しない                         |
| `targets`            | `task_ambiguous`          | 同じタスクIDに複数の起動記録などがあり、担当を特定できない                   |
| `targets`            | `task_unregistered`       | Crewに記録されたタスクが対象ファイルにない                                   |
| `targets`            | `session_missing`         | 対象ファイルのタスクに対応するCrewの記録がない                               |
| `stall`              | `first_observation`       | 前回の観測がなく、停滞を判定できない                                         |
| `history`            | `unavailable`             | 送達履歴を取得できない                                                       |
| `history`            | `coverage_unknown`        | 送達履歴の確認が途切れている                                                 |
| `independent_review` | `version_changed`         | 最新の独立レビューの対象版がPRの現行版と異なり、現行版のレビューの記録がない |
| `independent_review` | `request_missing`・`request_unconfirmed` | 依頼がないか、依頼時刻・担当・対象版・ターン完了を確認できない |
| `independent_review` | `return_unconfirmed` | 返却を確認できない。返却状況を照合する |
| `independent_review` | `metrics_unavailable`・`verdict_missing` | 記録ファイルを読めないか、今回の判定が見つからない |
| `independent_review` | `invalid_verdict`・`ambiguous_verdict`・`verdict_version_mismatch` | 判定の形式・一意性・対象版のいずれかを確認できない |
| `pr_review`          | `unavailable`             | PRのレビュー提出を取得できない                                               |
| `pr_review`          | `approved_outdated`       | 承認の対象コミットがPRの現行版と異なる                                       |
| `pr_review`          | `approved_commit_unknown` | 承認の対象コミットが分からない                                               |
| `pr_review`          | `dismissed`               | 提出者の最新のレビューが取り消されている                                     |
| `review_material`    | `unreadable`              | 独立レビューの依頼資料のうち、この端末の絶対パスで読めないものがある         |
| `impact`             | `not_recorded_for_head`   | 現行版の独立レビューの依頼に、調査結果の記録がない着目点がある               |

### マージ判断の根拠

`evidence` は、未受理のタスクのPRごとに、観測した事実を1件ずつ示す。
マージの可否、承認の充足、次に動く一者は判定しない。
統括AIは、Approveの通知・担当の報告・再開のたびに照会し直し、`observedAt` の古い結果を使わない。

| 項目                  | 内容                                                                              |
| --------------------- | --------------------------------------------------------------------------------- |
| `task`・`pr`          | タスクIDとPRのURL                                                                 |
| `observedAt`          | このPRを観測した時刻（Unix秒）                                                    |
| `head`・`base`        | PRの現行版と基点のコミット                                                        |
| `state`・`draft`      | PRの状態と、Draftかどうか                                                         |
| `mergeState`          | GitHubが示す競合と反映可否の状態                                                  |
| `reviewDecision`      | GitHubが示すレビューの総合状態。保護設定がなければ `null`                         |
| `checks`・`allChecks` | 必須検査と全検査の件数。必須検査が0件なら、全検査の成功は必須条件の充足を示さない |
| `unresolvedThreads`   | 未解決スレッドの数                                                                |
| `reviews`             | 提出者ごとの最新のレビュー。取得できなければ `null`                               |
| `independentReviews`  | このPRに対応する独立レビューの依頼                                                |
| `unavailable`         | 取得できなかった範囲。`pr` ならPR全体、`reviews` ならレビュー提出                 |

`reviews` は、提出者ごとに、承認・変更要求・取り消しのうち最新の1件を `author`・`status`・`commit`・`submittedAt` で示す。
コメントだけのレビューは、それ以前の承認や変更要求を置き換えない。

| `status`                  | 状況                           |
| ------------------------- | ------------------------------ |
| `approved_current`        | 現行版への承認                 |
| `approved_outdated`       | 現行版より前のコミットへの承認 |
| `approved_commit_unknown` | 対象コミットが分からない承認   |
| `changes_requested`       | 変更要求                       |
| `dismissed`               | 取り消されたレビュー           |

`approved_current` があっても、必須の承認がすべてそろったことは示さない。
必要な承認者と人数は、リポジトリの保護設定と委任範囲で確かめる。

`independentReviews` は、Crewの記録にある依頼を次の項目で示す。

| 項目                  | 内容                                                                          |
| --------------------- | ----------------------------------------------------------------------------- |
| `session`             | Crewの記録のキー                                                              |
| `round`               | 依頼回。記録がなければ `null`                                                 |
| `base`・`head`        | レビューの基点と対象版                                                        |
| `matchesHead`         | 対象版がPRの現行版と同じか。PRを取得できなければ `null`                       |
| `return`              | `returnDelivery` の `status`                                                  |
| `returnConfirmed`     | [停滞通知を抑える条件](#レビュー結果の返却の判定)を満たすか                   |
| `worker`・`reviewer` | 作業担当とレビュー担当のスレッドID |
| `requestedAt`・`requestConfirmed`・`turn` | 依頼時刻（Unixミリ秒）、担当への引き継ぎが確定したか、レビュー担当のターンの状態 |
| `verdict` | `lgtm`（合格）、`changes`（修正依頼）、`pending`（保留）、`not_recorded`（照合不能） |
| `source`・`at` | 判定の根拠への参照と記録時刻（Unixミリ秒）。照合不能なら `null` |
| `documentRefs`        | 依頼時の資料の参照。旧版のCrewの依頼では `null`                               |
| `unreadableDocuments` | この端末の絶対パスのうち読めない資料。URLは確かめない                         |
| `impact`              | 依頼に書かれた[影響の調査結果と条件](#影響の調査結果と条件)                   |

旧方式の `monitor list` は `$XDG_STATE_HOME/review-metrics/reviews.jsonl`（未設定時は `~/.local/state/review-metrics/reviews.jsonl`）を読み取る。
PRのリポジトリ、管理元（`documentRefs` の先頭）、タスクID、レビュー担当が一致する記録のうち、依頼時刻より後で一覧取得開始時までの判定が1件で、根拠の識別子に重複がない場合に照合する。
依頼のbase・headと判定のbase・headが一致し、PRの現行headも同じで、返却が処理済みか、履歴にない返却を手動で確認済みの場合に判定を表示する。
依頼時刻がない旧版の記録や照合不能な判定は、必要な原文を確認する。
構造化レビューはホストの固定 ID の返却記録と送達結果、`review-record` の指摘記録を照合し、計測ファイルには依存しない。未記録の指摘や未確認の送達があれば合格を表示しない。
返却の確認だけでは合格を示さない。判定は通知や停滞の判定には使わない。

依頼にPRのURLがあれば、そのPRの現行版だけで根拠と条件を照合する。
対象版を確認できないときは、`gaps` にそのPRと `version_unknown` を示す。

### 影響の調査結果と条件

Workerは、独立レビューの依頼JSONの `impact` に、着目点ごとの調査結果と、マージの前後に残る条件を書く。
Crewはその内容を依頼回・基点・対象版とともに記録し、`state --parent` と一覧に示す。
レビュー担当への依頼文には、参照文書の末尾に `impact` の内容を添える。
`impact` を省いた依頼は、これまでどおり受け付ける。

```json
{
  "impact": {
    "topics": {
      "rollout": { "applies": false, "basis": "マージで配備は始まらない" },
      "prerequisite": {
        "applies": true,
        "basis": "参照先は次のデータ更新で準備される",
        "refs": ["https://github.com/owner/repo/pull/2"]
      }
    },
    "conditions": [
      {
        "id": "screen",
        "when": "after_merge",
        "owner": "worker",
        "trigger": "次のデータ更新の後",
        "done": "対象画面の表示が期待値と一致する",
        "refs": []
      }
    ]
  }
}
```

`topics` のキーは次の4つで、調べたものだけを書く。
各項目は `applies`（該当するか）と `basis`（根拠）を必ず持ち、`refs` に根拠の参照を並べられる。

| キー           | 着目点                   |
| -------------- | ------------------------ |
| `protection`   | 保護の代替               |
| `rollout`      | 反映順と同時変更         |
| `spillover`    | 他の作業への波及         |
| `prerequisite` | 先行条件と利用者への影響 |

`conditions` の各項目は、`id`、`when`（`before_merge` か `after_merge`）、`owner`（`worker`・`orchestrator`・`owner`。`owner` は本人）、`trigger`（実施のきっかけ）、`done`（完了条件）を持つ。
`id` は依頼の中で重複させず、条件が残る間は再依頼でも同じ値を使う。
記録は最新の依頼の内容で置き換わるため、残っている条件は再依頼にも書く。
同じ版は再依頼できないため、内容を直すときは新しい版で依頼する。

`evidence` の `impact.topics` は、4つの着目点それぞれを次の `status` で示す。

| `status`         | 状況                                         |
| ---------------- | -------------------------------------------- |
| `applies`        | 該当する。`basis` と `refs` を伴う           |
| `not_applicable` | 該当しない。`basis` と `refs` を伴う         |
| `not_recorded`   | 記録がない。調査済みとも該当なしとも扱わない |

`matchesHead` が `false` の依頼の調査結果は、旧版に対するものである。
現行版の依頼に記録のない着目点は、`gaps` に `impact` として出る。

条件は、受理されるまで次の行として一覧に残る。
PRの終了でも `acknowledged` でも消えない。
`acknowledged` のタスクは全体の状態が `finished` のまま、未受理の条件の行だけを示す。
未受理の間は条件の `owner` が担当する。

| `step`            | `status`   | 根拠                             |
| ----------------- | ---------- | -------------------------------- |
| `merge_condition` | `open`     | マージ前の条件が受理されていない |
| `follow_up`       | `open`     | マージ後の対応が受理されていない |
| 上の2つ           | `accepted` | IDが `acceptedConditions` にある |

行の `refs` は、条件のID、`trigger`、`done`、参照、記録した対象版 `recordedFor`、それが現行版か `current` を持つ。
`current` は、PRを観測していなければ `null` である。
条件の成否はCrewが判定しない。
参照が許可済みリポジトリのPRのURLなら、`observed` にそのPRの状態・現行版・観測時刻を添える。
読めなかった参照と許可外のリポジトリの参照は `unavailable` で示す。
未受理の条件は通知を起こさないため、統括AIは一覧で確かめる。

### 先行PRのマージ後に着手する条件

統括役は先行PRのマージとマージコミット、後続PRの現在のheadをGitHubで照合する。
通知は照合の契機であり、マージの証明には使わない。
Crewは渡された観測値を記録し、GitHubへの照会や担当の起動は行わない。
後続担当とPRが未確認なら予約できない。

既存レビューに条件がないPRも扱えるよう、manifestの対象タスクに今回の計画を追加する。
`worker` はCrewが起動を確認できる担当、`prs` は対象PR、`prsKnown` は `true` にする。
条件IDはタスク内で一意にし、同じ条件の再開時には変えない。

```json
{
  "worker": "担当スレッドID",
  "prsKnown": true,
  "prs": ["https://github.com/owner/repo/pull/2"],
  "acknowledged": false,
  "deliveryConditions": [
    {
      "id": "integrate",
      "upstream": "https://github.com/owner/repo/pull/1",
      "downstream": "https://github.com/owner/repo/pull/2"
    }
  ]
}
```

親自身のスレッドから、照合結果をJSONファイルで渡して予約する。
SHAは小文字の40桁、PRは末尾のない `https://github.com/owner/repo/pull/番号` とする。
`mergeEvidence` には照合根拠を記す。

```json
{
  "eventId": "integrate-reserve-1",
  "taskId": "task-2",
  "conditionId": "integrate",
  "upstream": "https://github.com/owner/repo/pull/1",
  "mergeState": "MERGED",
  "mergeCommit": "1111111111111111111111111111111111111111",
  "mergeEvidence": "GitHubでマージ状態とコミットを確認",
  "downstream": "https://github.com/owner/repo/pull/2",
  "head": "2222222222222222222222222222222222222222"
}
```

```sh
harnexus-crew monitor reserve-delivery --manifest manifest.json --state state.json --input reservation.json
```

先行PR・マージコミット・後続PR・条件IDが同じ予約は一つだけ作られる。
`recorded: true` は新しい予約の保存を示す。
`false` は同じイベントの再実行で、担当への再送を許可するものではない。
同じ条件を別のイベントIDで予約し直すこともできない。
予約の結果が不明なら一覧と送達履歴を照合する。

担当への送達と結果は別のイベントとして記録する。
`id` は予約結果のID、`eventId` は変更ごとに一意のID、`previousEventId` は一覧で確認した直前のイベントID、`evidence` は根拠を表す参照または説明とする。
同一イベントを再試行するときは入力全体を変えない。
`previousEventId` は根拠を観測したときに対象だったイベントを指定する。
直前のイベントが変わった場合、古い観測のまま新しいIDへ置き換えず、現在の記録と送達履歴を再照合する。
`reserved`、`started`、`applied`、`accepted` の記録には、統括役が別途確認した現在の版を `observedHead` に指定する。

```json
{
  "id": "予約結果のID",
  "eventId": "integrate-started-1",
  "previousEventId": "integrate-reserve-1",
  "action": "started",
  "head": "2222222222222222222222222222222222222222",
  "observedHead": "2222222222222222222222222222222222222222",
  "evidence": "担当の着手を確認"
}
```

```sh
harnexus-crew monitor record-delivery --manifest manifest.json --state state.json --input event.json
harnexus-crew monitor list-deliveries --manifest manifest.json --state state.json
```

| 状態 | 意味と次の操作 |
| --- | --- |
| `reserved` | 予約済み。担当への送達・着手は未確認 |
| `delivery_unknown` | 送達不明。履歴を調べ、同じ依頼を重ねて送らない |
| `not_sent` | 未送達を確認済み。新しいイベントIDで `reserved` に戻せる |
| `started` | 担当の着手を確認済み |
| `stopped` | 担当の停止を確認済み。再開時は `started` を記録する |
| `applied` | 対象の版への反映を確認済み |
| `accepted` | 統括役が反映結果を受理済み |

`not_sent` や `started` は、送達履歴や担当の実際の状態を確認してから記録する。
統括役の休止中に担当が着手してpushした場合は、着手履歴を確認し、`started` の `head` に着手時の版、`observedHead` に現在の版、`recovery` に `true` を指定する。
この記録は再送ではない。
担当がpushして版を更新した場合、`applied` の `sourceHead` に着手時の版、`head` と `observedHead` に反映後の現在の版を指定する。
統括役はその更新が担当の作業によるものと確認し、`evidence` に根拠を残す。
`accepted` は直前の `applied` の版だけを受け付ける。
他者のpushなどでheadが変わっただけでは、以前の結果を新しい版に引き継がない。
受理後にheadが変わった場合は新しい版で `started` から記録する。
一覧の `matchesHead` は、現在のheadを渡さなければ `null`（不明）である。
次のように統括役が現在値をファイルに保存し、`list-deliveries --input heads.json` に渡すと照合できる。
`false` の場合、過去の `accepted` は現在の版の受理にならない。

```json
{ "https://github.com/owner/repo/pull/2": "3333333333333333333333333333333333333333" }
```

この台帳の受理は、レビューに記録された条件の `acceptedConditions` を自動更新しない。
それぞれの根拠を照合して扱う。
台帳は親と世代ごとに共通のCrew状態ディレクトリへ保存され、manifestを変更しても記録は残る。
同じ案件の統括役は同じ `XDG_STATE_HOME` を使う。
旧版のCrewはこの台帳を参照せず、旧来の手動運用も予約を認識しない。
導入時は旧運用による担当起動を停止し、関係する統括役全員が新版と同じ状態ディレクトリを使ってから予約を始める。
旧版に戻す場合は先に未完の予約と送達を照合し、担当が重複しないよう引き継ぐ。

再起動や会話の圧縮の後は、次の順で入力ファイルを見つける。

1. 定期実行の設定から `--manifest` と `--state` の絶対パスを読む。
   LaunchAgentでは、`~/Library/LaunchAgents` にあるplistの `ProgramArguments` に書かれている。
2. 両方のファイルの `parent` と `generation` が、現在の親スレッドIDと開始時の世代に一致することを確かめる。
3. 一致しない場合やファイルがない場合は `list` を使わず、`harnexus-crew state --parent <親ID> --generation <世代>` と実スレッドで照合する。

### 工程別の判定

全体の状態は、次の表の上から順に判定する。

| `overall`  | 条件                                                             |
| ---------- | ---------------------------------------------------------------- |
| `finished` | 親が完了報告を受理した                                           |
| `working`  | workerかreviewerの最新ターンが実行中                             |
| `waiting`  | workerとreviewerの最新ターンをすべて取得でき、実行中のものがない |
| `unknown`  | 上のいずれも確かめられない                                       |

工程ごとの行は次の根拠で決まる。
各行の担当は[工程・状況・担当の対応表](../README.md#task-states)を参照。

| `step`               | `status`             | 根拠                                                      |
| -------------------- | -------------------- | --------------------------------------------------------- |
| `handoff`            | `pending`            | Crewの操作に未確定の記録がある                            |
| `handoff`            | `unconfirmed`        | 委任の紐付けを確認できない                                |
| `implementation`     | `working`            | 引き継ぎを確認でき、workerの最新ターンが実行中            |
| `independent_review` | `requested`          | 引き継ぎを確認でき、reviewerの最新ターンが実行中          |
| `review_return`      | `unconfirmed`        | reviewerの応答が終わり、停滞通知を抑える条件を満たさない  |
| `review_return`      | `processed`          | [停滞通知を抑える条件](#レビュー結果の返却の判定)を満たす |
| `review_threads`     | `unresolved`         | PRに未解決スレッドがある。`count` はスレッド数            |
| `conflict`           | `conflicting`        | PRに競合がある                                            |
| `ci`                 | `pending`            | 対象版の必須検査が待機中か実行中。`count` はその数        |
| `ci`                 | `failed`             | 対象版の必須検査が失敗した。`count` はその数              |
| `ci`                 | `required_unknown`   | 必須検査がなく、成否を判定できない                        |
| `ci`                 | `passed`             | 対象版の必須検査に失敗も保留もない                        |
| `completion`         | `report_unconfirmed` | PRが終了し、親の受理が未記録。報告の有無は別途確認する    |
| `completion`         | `confirmation_needed` | workerの最新ターンが完了。最終報告かは別途確認する       |
| `completion`         | `accepted`           | 親が完了報告を受理した                                    |

担当の進捗や監視に関する例外は次のように判定する。

| `status`       | `step`               | 根拠                                               |
| -------------- | -------------------- | -------------------------------------------------- |
| `stalled`      | `implementation`     | workerに1時間進展がない                            |
| `stalled`      | `independent_review` | reviewerに1時間進展がない                          |
| `failed`       | 対象の担当の工程     | 最新ターンが失敗した                               |
| `interrupted`  | 対象の担当の工程     | 最新ターンが中断された                             |
| `unobservable` | 対象の担当の工程     | 担当の進捗を取得できない                           |
| `unobservable` | `pr`                 | PRかPRの監視を取得できない、または通知が未処理     |
| `unobservable` | `all`                | 監視対象か送達履歴を取得できない、または送達が不明 |

`review_return` の `unconfirmed` では、内訳の `reason` に `returnDelivery` の `status` と理由が入る。
未解決スレッドは、修正後に残っていても次の担当を決めず `unknown` とする。
引き継ぎを確認できない間は、実行中のターンがあってもその担当の番としない。
次の項目は判定しない。

- PRレビューの依頼と提出
- 相談
- マージ判断
- 指摘対応の担当の区別
- 完了報告の受理待ち
