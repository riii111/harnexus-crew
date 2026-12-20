# pr-wakeへの委譲

PRの監視をpr-wakeへ渡す層。
監視の常駐処理、LaunchAgent、pr-wakeの保存状態には触れない。

公開する関数は `call(env, args)`。
`watch` の操作選択とPR URLの判定は `app/workflow/supervision/watch` が持つ。

`call` は `name` と `watch --link` の共通処理から `["link", pr]` で使う。自律 worker のときは、その前後に `["status", "--json"]` で監視先を照合する。
返す値は、pr-wakeが標準出力に書いたJSONオブジェクト。

## 契約

- pr-wakeは `HARNEXUS_CREW_PR_WAKE`（絶対パス）、未設定または空ならPATH上の `pr-wake`。相対パスは何も起動せずに拒否する。
- `call` は `pr-wake watch <args>` を子の環境にこのプロセスの環境をそのまま渡して実行する。締切は1分。
- 終了コードが0以外なら、標準エラーを `trim` して失敗に添える。0でも、標準出力が1つのJSONオブジェクトでなければ失敗にする。
- 起動できない・締切・出力超えの失敗には、インストールまたは `HARNEXUS_CREW_PR_WAKE` の指定を促す文を付ける。
- `watch --status` は `status --json`、`watch --link PR` は `link PR` を呼ぶ。`--link` は github.com のPRのURLだけを受け付ける。
- Cloudで `watch` を拒否する判断はworkflowが行う。

## 試験

`moon test` の `prwake` は、`test/native/mocks/pr-wake.sh`（pr-wakeの代役）を実際の子プロセスとして動かす。
代役は引数と環境を記録し、計画した出力・終了コード・待ちを返す。
締切の試験は、`call` の内側の関数に短い締切を渡す。

CLI全体の照合は `test/recordings/watch.py` で行う。
