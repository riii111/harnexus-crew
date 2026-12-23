# 予約候補の比較

`harnexus-crew dispatch-compare` は標準入力の JSON スナップショットを比較し、予約ごとの候補判定と除外理由を標準出力に返す。台帳の読み書き、承認、消費、起動は行わない。入力例は架空のデータである。

```json
{
  "now": "2026-12-23T06:00:00+09:00",
  "aliases": [{"key":"gh:org/repo#7","aliases":["manual:example"]}],
  "assignments": [],
  "conflicts": [],
  "slots": [{"id":"morning","limit":2,"used":0,"startsAt":"2026-12-23T06:00:00+09:00","endsAt":"2026-12-23T07:00:00+09:00"}],
  "reservations": [{
    "reservationId":"reservation-1", "revision":"v1", "selectedRevision":"v1",
    "key":"https://github.com/org/repo/issues/7", "selected":true, "cancelled":false,
    "slot":"morning", "startsAt":"2026-12-23T06:00:00+09:00",
    "endsAt":"2026-12-23T07:00:00+09:00", "expiresAt":"2026-12-23T07:00:00+09:00",
    "permission":{"autonomy":true,"scope":{"repositories":["org/repo"]},"target":"draft_pr"},
    "requested":{"scope":{"repositories":["org/repo"]},"target":"draft_pr"},
    "legacy":{"item":{"status":"ready","worker_thread":"","attempts":[{"result":"planned"},{"result":"approved"}]},"checksPassed":true,"autonomyClear":true,"handoff":false}
  }]
}
```

出力例は `{"reservations":[{"reservationId":"reservation-1","key":"gh:org/repo#7","eligible":true,"reasons":[],"legacy":{"status":"eligible","reasons":[]}}]}`。`legacy` は旧台帳の予定・承認・状態と、呼出元が渡した旧起動確認の結果だけを比較する。値が欠けるか解釈できなければ `unknown`。旧起動確認の再実行や GitHub の照会は行わない。旧承認だけでは自律委任を許可しない。

- `reservationId`、最新版 `revision`、選択時の `selectedRevision` は空でない文字列。版を比較し、異なれば除外する。
- `key` は Issue の URL または `gh:owner/repo#番号`、`manual:登録名`。前後の空白と `gh:manual:...` は無効。Issue は大文字小文字を区別せず正規化する。`aliases` は同一案件の別名と正規キーの対応で、曖昧な対応は対象を除外する。
- `assignments` は `harnexus autonomy list` と同じ登録配列。無効な入力や照合不能な稼働登録があれば比較全体を失敗させる。`conflicts` は未解決の PR・担当を `{"key":"manual:example","kind":"pr"}` または `kind: "worker"` で表す。呼出元は両方の完全な観測を渡す。空配列は確認済みで対象がない場合に限る。
- `selected` は明示選択、`cancelled` は取消の有無。両方とも真偽値が必要。`permission` は本人の明示的な自律許可、空でない `scope`、`target` を含み、`requested` の `scope` と `target` が完全一致する必要がある。予約の候補は `research`、`implementation`、`draft_pr`。`merge` は常に除外する。
- 時刻はタイムゾーン付き RFC3339、小数秒は最大6桁。7桁以上は切り捨てず無効とする。`now` は運用上の現地時刻のオフセットで渡し、22時から翌5時まで GitHub 書き込みが制限されるため、この比較では安全側に倒して全候補を除外する。開始を含み終了と期限を含まない。
- `slots` は時間帯の上限 `limit` と使用済み数 `used` を表す。時間帯は重複できず、予約の開始・終了と一致する。候補に限り入力順で枠を割り当て、同じ案件は一度だけ選ぶ。旧予定の持越しは入力側で最新版と選択状態を反映する。

`reasons` は複数あり得る。`missing_identity`、`duplicate_reservation`、`duplicate_task`、`revision_changed`、`ambiguous_alias`、`not_selected`、`cancelled_or_unknown`、`permission_mismatch`、`merge_not_permitted`、`night_write_restriction`、`invalid_time`、`outside_window`、`expired`、`unknown_slot`、`slot_full`、`slot_window_mismatch`、`active_assignment`、`pr`、`worker` を返す。旧判定は `legacy_approval`、`legacy_checks`、`legacy_assignment`、`legacy_item_state`、`legacy_evidence_missing`、`legacy_evidence_invalid` を返す。

この結果は入力時点の比較であり、予約や観測の完全性・最新性を保証しない。実行するホストは承認範囲・版・取消・期限・枠・重複と親世代を実行直前に再照合し、確保と消費を原子的に行う。H4 の契約と隔離結合が確定するまで起動経路に接続しない。
