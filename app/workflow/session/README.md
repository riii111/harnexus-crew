# 起動とローカルレビューの状態遷移

`launch`・`review`（AppとT3 Code）・`state --request`・`resolve`・`name` と、それらが共有するセッションの状態遷移。
Cloudでのレビュー（Codex CLI）と `cloud` コマンドは含まず、`review` が `cloud` 引数で受け取る関数（`cloud` パッケージ）に渡す。

| 公開する関数・型                        | 内容                                              |
| --------------------------------------- | ------------------------------------------------- |
| `launch(args, env, which~)`             | `launch`                                          |
| `review(args, env, which~, cloud~)`     | `review`                                          |
| `show_request_state(path, env, which~)` | `state --request`                                 |
| `resolve(args, env, which~)`            | `resolve`                                         |
| `name(args, env, which~)`               | `name`                                            |
| `check_kept(previous, current, keys)`   | `review` と `cloud-review` の「元の値を保つ」検査 |
| `Ports`、`ports_of(host)`               | Appの呼び出しと状態の保存                         |

`which` は `cli/registry.mbt` の分岐が `@which.in_env(env)` を渡す。
`review` の `cloud` は、`HARNEXUS_EXECUTION_ENV` などが Claude Code または Codex のCloudと宣言する場合に呼ばれ、ホスト不明のCloudは `review` の拒否になる。

## セッションの記録

1つのセッションは、`state.json`（確認済みの内容）、`pending.json`（結果が分からない送信）、`history.json`（再実行を諦めた拒否の履歴）を持つ。
保存先は `<state root>/<kind>/<sha256(キー)の先頭16桁>/` で、キーは `launch` が `<projectId>\n<taskId>`、`review` が `<checkout>\n<workerChatId>`。
状態の保存・読み込み・排他作成は `store` が行い、このパッケージは書き込みの順序と内容を決める。

送信の流れ:

1. `pending.json` が残っていれば、送らずに失敗する。残っている理由（結果不明・拒否）と、`resolve` の手順を示す。
2. `pending.json` を `status: "sending"` で排他的に作る。同時に動いた別の実行が先に作っていれば、`another harnexus-crew run is sending; inspect <path>` で失敗し、Appは呼ばない。
3. `state.json` が読み込み時と変わっていれば、記録を消して失敗する。別の実行が状態を書いたため、読み直させる。
4. Appを呼ぶ。答えで分かれる。

| 答え                                                     | 記録                                                     | 結果                                      |
| -------------------------------------------------------- | -------------------------------------------------------- | ----------------------------------------- |
| `done`                                                   | `state.json` を更新し、`pending.json` を消す             | 成功                                      |
| `done` でもスレッドIDが使えない・`state.json` を書けない | `pending.json` を `unknown` にしてスレッドIDと答えを残す | 失敗。`resolve --sent` で確定する         |
| `model_mismatch`・`first_turn_refused`                   | `pending.json` を `refused` にする                       | 失敗。`resolve --not-sent` でだけ解く     |
| `not_sent`・`rejected`・`invalid`・`unsupported`         | `pending.json` を消す                                    | 失敗（未送信）。もう一度送れる            |
| それ以外（`unknown`、未知の結果名など）                  | `pending.json` を `unknown` にして答えを残す             | 失敗。再送せず、Appで確かめるよう案内する |

2つの実行が同時に始まっても、`create_thread` を送るのは1つだけである。
送信中に実行が死んだときの `pending.json`（`sending`）は自動では回収せず、`resolve --sent` または `--not-sent` で解く。
`launch`・`review` はロックファイルを使わず、この排他作成が使用中の判定を兼ねる。
ロックの待機・回収（`store::with_lock`・`acquire`）は、Cloudレビューとアダプターだけが使う。

## 共有する検査

`check_kept` は、前回の候補と今回の候補が指定した項目を保っているかを調べる。
`checkout` は実パスで比べる。
Cloudレビューは `taskId`・`workerAI`・`checkout` を、Appのレビューはさらに `workerChatId`・`projectId` を渡す。

## 試験

- `moon test` の `session`: 模擬のApp・Git・テンプレート・pr-wakeを注入し、実際のファイルへ状態を保存して、送信の順序、排他作成の競合、状態が書き換わった場合、記録を残す失敗、拒否、`resolve`、レビューの継続、`name` を確かめる。
- `test/cases`: `launch-*`、`resolve-*`、`state-request-*`、`name-*`、`review-*` を、期待値と照らす（stdout・stderr・終了コード・状態・Appへの要求・pr-wakeとT3 CLIの呼び出し）。
- `test/test_session.py`: 複数の実行にまたがる流れ（結果不明からの再開、レビューの継続、拒否、送信中に死んだ実行、同時起動）を、同じ期待値と照らす。

## 親への成果返却

親スレッドは、新規タスクを `launch --request REQUEST --record-parent` で起動する。既存の起動依頼JSONは変えない。親IDを送信前の記録から確認済みの記録へ引き継ぐ。送信が未確定の間は成果台帳を操作できない。旧記録・フラグなしで起動済みのタスクに親IDを後付けしない。

同じホスト・同じ状態ディレクトリに接続できる親とworkerが、起動時のファイルを用いて `outcome --request REQUEST --operation MODE [--input FILE]` を実行する。入力はJSONオブジェクト。以下のすべてのフィールドは空でない1行の文字列で、対象版は40桁の小文字Git SHA。

| MODE | 実行元 | 入力と結果 |
| --- | --- | --- |
| `open` | 起動元の親 | `grantRef`・`grantVersion`（ownerが確定した許可文書の参照と版）、`planRef`（別の計画）、`round`・`candidate`（最初の評価の識別子と評価対象版）を固定する。 |
| `report` | 起動済みのworker | `round`・`candidate`・`status`（`ready`、`blocked`、`stopped`）・`evidence`（再現や比較を記した成果の参照）を1件保存する。 |
| `show` | 親またはworker | 入力なし。現在の評価対象・成果・過去の判断を読む。 |
| `decide` | 起動元の親 | `round`・`candidate`・`verdict`（`accept`、`revise`、`stop`）・`reason`。受け入れは `ready` のみ。差し戻し時だけ未使用の `nextRound` と `nextCandidate` が必要。 |

計測が2版の比較なら、対象版を `candidate`、基準版とその条件を `evidence` へ記載する。初回の調査から見直す場合は、調査対象の版で報告し、親が次に検証する版を確認して新しいroundへ進む。実装の候補版がまだ存在しないなら、先に既存経路で差し戻し内容と実装対象を決め、候補版ができてから親が受入用のroundを記録する。親は受け入れる直前に実際のheadと `candidate`、検証結果の版を照合する。CLIはGitのhead、許可の真正性・期限、証拠の正しさを検証しない。

同一round・版の同じ報告と判断は二重に保存しない。置き換えと古い版の報告は拒否し、差し戻しても結果と判断を残す。親の同じスレッドを再開して読み取れるが、別のスレッドへの親交代は扱わない。スレッドIDは同じホストの取り違えを防ぐための識別子で、OSアカウント内のアクセス制御ではない。

成果はローカルの台帳へ保存するだけで、通知は試行しない（`delivery: "not_attempted"`）。`changed` は台帳の変更を表し、続行指示が届いた証拠ではない。オーケストレーターは判断と既存の続行経路の送信記録を分け、送る前に同じroundの送信履歴とAppの状態を照合する。判断直後に停止したか、送信後に返答がなく結果を確認できない場合は、Appで実際の送達を確認するまで再送しない。dispatchから並行して続行を送らない。成果の報告、親の受け入れ、Draft PR作成、merge許可は別であり、この台帳は権限を追加しない。
