# Codex Appとの通信

Codex Appのブリッジへタスクの操作を送る。
セッションの状態遷移は持たず、呼び出しの結果を `CallAnswer` で返すだけにとどめる（状態遷移は `delegation`）。

| 公開する関数・型                                                |
| --------------------------------------------------------------- |
| `call_app(env, caller, tool, args, timeout_ms?)`                |
| `find_project_id(result, directory)`                            |
| `CallAnswer`、`CallOutcome`                                    |

ソケットのパスは `infra/environment` で解決し、呼び出し元のチャットIDはワークフローから受け取る。

## 通信と再送の判断

`call_app` はプロトコル1の行 `{version:1, threadId, tool, arguments}` を1回だけ送る。
接続前の失敗は `not_sent`、接続後の失敗と締切は `unknown` として返す。
応答からは `version` だけを除き、未知の結果名や追加の項目も保持する。

## 試験

`call_wbtest.mbt` は模擬ブリッジをUnixソケットで動かし、送信内容、応答の保持、無応答、切断、ソケットの不在・無効化・相対パスを確かめる。
