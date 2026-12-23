# 予約候補の観測

`harnexus-crew reservation-observe` は `~/agent-desk/` の固定された記録を読み、候補と起動直前の競合を照会する。本人による当該予約版の承認、親の確保、消費や起動はホストが扱う。実行には `yq`、`gh-loupe`、`gh`、`harnexus` が必要。

## 本人が管理する許容上限の例

以下は `~/agent-desk/reservation-policy.yaml` の架空の例で、予約の承認ではない。実際に利用する場合は本人が内容を確認して作成する。

```yaml
slots:
  - id: morning
    startsAt: "2026-12-24T05:00:00+09:00"
    endsAt: "2026-12-24T06:00:00+09:00"
    slotLimit: 1
    continuationLimit: 2
candidates:
  - taskId: org/repo#7
    identities:
      - gh:org/repo#7
      - manual:example
    repositories:
      - org/repo
    issues:
      - org/repo#7
    operations:
      - research
    slots:
      - morning
```

候補照会と起動直前の照会は、標準入力で識別子だけを渡す。

```json
{"kind":"candidate","taskId":"org/repo#7","slotId":"morning"}
```

```json
{"kind":"preflight","taskId":"org/repo#7","slotId":"morning","reservationId":"reservation-1","revision":"revision-1"}
```

候補応答は `candidate`、起動直前の応答は `candidate`・`reservationId`・`revision`・`clear`・`observedAt`・`validUntil` を含む。時刻はUnixミリ秒。`observedAt` は照合開始時刻、`validUntil` はその15秒後。ホストは呼び出しを15秒で打ち切り、応答は128 KiBまで受け付ける。`clear: false` は競合あり、失敗終了は観測不能を表す。観測結果だけでは予約を開始できない。

## 照合範囲

- `config.yaml` の上限、全 `items/*.yaml`、本人管理の設定を照合する。設定の欠落・重複、別名や枠の曖昧さ、対象の実装先と許容リポジトリの不一致は失敗する。
- Issueの候補は、現在の `sources` の `add` または同じリポジトリに限定された `query` に含まれる必要がある。検索の途中欠落や100件を超える結果は失敗する。未割当の子Issueは `add` か検索結果で確認できなければ保留する。
- 起動直前は本人の認証、Issueの状態・担当・依存先、対象と実装先のopen PR、Crewの起動記録と自律委任を確認する。PRは各リポジトリ100件、関連Issueは各PR99件まで扱う。関連を特定できないPRや終了を証明できない同一案件の起動履歴は保留する。
- 読み取り中に台帳や起動記録が変化した場合、再照会を必要とする。登録情報に案件を特定できない稼働中の自律委任がある場合も保留する。

既存の台帳や設定は変更しない。旧予定の承認は、この候補設定や予約版の承認として扱わない。
