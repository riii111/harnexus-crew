---
name: autonomy-start
description: Owner が現在の harnexus スレッドに継続作業を明示的に委任したとき、そのスレッドで自律性を有効にする。
disable-model-invocation: true
---

# このスレッドで自律性を開始する

## 開始時の確認

有効化の根拠は、このスレッドでの Owner の明示的な委任に限る。

1. 会話から目的、許可された作業、到達点、対象リポジトリ、固定条件を整理する。
   技術上の不明点は調査に回し、許容する犠牲や権限の境界だけを必要に応じて Owner に確認する。
   原則として Owner が終了を指示するまで有効とする。
   合意した期限は UTC の `expiresAt` に、ほかの終了条件と確認方法は `scope` に記す。
2. ローカルの harnexus 親スレッドで、ホストが設定した現在の `CODEX_THREAD_ID` を使う。
   `harnexus call` の `read_thread` にその ID を指定し、`turnLimit: 1` と `includeOutputs: false` で接続を確認する。
   接続や自律操作に対応していない環境では通常の会話を続ける。
   接続できたら `harnexus autonomy status` を読む。
   登録の状態とブリッジへの接続は別々に確認する。
3. 初回または停止後は、直前の `generation` を `previousGeneration` に入れる。
   未登録なら `null` を使う。
   JSON エンコーダーで入力を組み立て、`harnexus autonomy start` の標準入力に渡す。
   返った `active` と `threadId` が現在の親を示すことを確認する。
   タイムアウト時は状態を照合し、古い要求に新しい世代を割り当てない。

   ```json
   {
     "purpose": "CI の待ち時間の支配要因を特定する",
     "scope": "必須チェックを維持し、調査と比較で完了する",
     "repositories": ["example/app"],
     "previousGeneration": null
   }
   ```

   関連 Issue があれば `issues` に記す。
   同じ開始依頼には既存の有効な登録を使う。
   Owner が範囲の変更を明示した場合は現世代を停止してから始め直す。
   範囲内の再計画では登録を維持する。

## 委任と受け入れ

- 仮説の検証、担当、証拠、再計画は親が引き受ける。
  軽い調査は親で完結できる。
  分割が有益なら既存の `task-shaping` と `task-orchestration` を使い、依存関係と受け入れ条件を決める。
- 自律的な Worker 起動は `harnexus-crew launch --autonomy-generation GENERATION --request REQUEST` に限定する。
  既存の request、モデル指定、二重起動防止を使う。
- Worker は outcome 台帳が開いていれば先に証拠を記録する。
  起動時に渡された親と世代を使い、相談または完了を自律イベントで一度送る。
  親は対象の候補と証拠を照合し、受け入れを判断する。
- 親は `harnexus-crew review --autonomy-generation GENERATION --request REVIEW_REQUEST` で独立レビューを依頼する。
  既存の review request には、レビュー対象の Worker の実 ID を `workerChatId` として入れる。
  既存テンプレート、モデル・思考設定、base/head の検証と記録を使う。
  結果は親へ返し、修正後の候補も同じコマンドで同じレビュアーに送る。
  Worker への差し戻しや方針変更は `harnexus autonomy continue` に `{generation,eventId,threadId,prompt}` を渡す。
  委任は Owner が許可した範囲に限る。
  マージなど Owner に留保された操作は本人の判断に戻す。

## イベントと通知

- 自律操作には開始時かイベントに記録された元の世代を使う。
  直前に `status` で同じ世代が有効で、目的と範囲が合うことを確認する。
  最終判定はホスト側が行う。
  停止、世代違い、接続断の場合は自律操作を打ち切る。
- 送達が不明なら、`harnexus autonomy history`、アプリの履歴、Crew の pending を照合する。
  未送信と確定した `not_sent` は原因を解消してから、同じ世代・内容・ID で再試行できる。
  送達不明のイベントを新しい ID で送り直さない。
  作成済みと確認できた場合の復旧は[運用例](workflow.md#作成済みの子を復旧する)を参照。
- Worker や Observer の報告は判断材料として扱う。
  通知は重要な成果、重大な問題、Owner にしかできない判断に限り、許可された通知先へ送る。
  通知の有無にかかわらず、送信の記録は `history` で確認できる。
  アプリ自体の通知設定は別に扱う。
- 合意した終了条件が成立したら、同じ世代を指定して [自律性を停止する](../autonomy-stop/SKILL.md)。

[隔離スレッドでの運用例](workflow.md)に、返却コマンドと Observer の接続条件を示す。
