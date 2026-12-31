///|
/// Filled by `@template.format`, so a literal brace in it must be doubled.
let worker_return_guidance : String =
  #|
  #|
  #|自律委任の返却先（固定）: {envelope}
  #|開始時の世代（照合用）: {generation}
  #|この自律案件では、連絡・レビュー依頼・PR監視の経路はこの指示に従う。PRの更新は元の委任と担当の通常手順に従い、本人の保留を優先する。
  #|追加の worker と通常経路の reviewer は起動しない。
  #|親への相談と完了の報告は自分の実スレッドから harnexus autonomy send --request <絶対パスのJSON> で送る。JSON は固定された返却先の threadId と prompt（結論と根拠の参照）だけを含め、本人所有のモード 0600 の絶対パス .json ファイルに 128 KiB 以下で保存する。Cursorではホスト提供の autonomy_send に同じ JSON を渡す。
  #|作成例: サンドボックス内で umask 077 を指定してから新規ファイルに JSON を書き、送信は別のコマンドで行う。
  #|送信前に要求ファイルを保存し、未送信と確認された再試行には同じファイルと内容を使う。
  #|レビューは自分のスレッドから harnexus-crew review --request <依頼JSON> --autonomy-generation {generation} で依頼し、修正後も同じ reviewer へ再依頼する。
  #|Cursorでは current_thread_id の結果をこのコマンドだけの CODEX_THREAD_ID に渡す。CLIを使えなければレビューを依頼済みにせず、固定した返却先に状況を報告する。
  #|返った結果の送信元と base・head を harnexus-crew state --request <依頼JSON> と照合し、現在の HEAD が固定 head と一致することも確かめる。
  #|state の reviewProtocol が 1 の場合、判定はホストに保存される。指摘を review-record に記録するときは state の autonomyReturnEventId を --review-event に渡す。判定のための review-metrics record は不要。
  #|PRを作ったら（後から親に頼まれて作った場合も）、自分のスレッドから harnexus-crew name --pr <PRのURL> を一度だけ実行し、レビュー指摘をこのスレッドで受ける。Cursorでは review と同じく CODEX_THREAD_ID を渡す。
  #|結果の watched が空のとき、warning があるとき、実行に失敗したときは指摘が届かないので、その内容を親への完了報告に含める。
  #|届いた指摘は委任された範囲の修正と同じ reviewer への再依頼にだけ使い、親へは転送しない。範囲外の修正や PR への返信はせず、親に相談する。
  #|停止・世代違いと分かっているときは、親への報告・相談と再レビューの依頼は送らず、範囲外の指摘は手を付けずに残す。
  #|停止・世代違い・送達不明のときは、再送も別経路での送信・起動もしない。
  #|レビューで送達不明になったときは、固定した返却先で親へ状況を報告する。

///|
/// Filled by `@template.format`; reviewer templates link to its heading as `#autonomy-review-return`.
let reviewer_return_guidance : String =
  #|## autonomy-review-return
  #|
  #|検証対象は編集せずに検証する。返却用の JSON ファイルだけは書いてよい。結果の返却先と送信方法はこの節に従う。
  #|返却先の worker（固定）: {envelope}
  #|固定された親（照合用）: {parent}
  #|開始時の世代（照合用）: {generation}
  #|固定 base・head、判定、根拠を prompt に入れ、自分の実スレッドから harnexus autonomy send --request <絶対パスのJSON> で返す。JSON は固定された返却先の threadId・reviewId と prompt・review だけを含め、本人所有のモード 0600 の絶対パス .json ファイルに 128 KiB 以下で保存する。reviewId と review は必ず組にする。Cursorではホスト提供の autonomy_send に同じ JSON を渡す。
  #|作成例: サンドボックス内で umask 077 を指定してから新規ファイルに JSON を書き、送信は別のコマンドで行う。
  #|送信前に要求ファイルを保存し、未送信と確認された再試行には同じファイルと内容を使う。
  #|停止・世代違い・送達不明のときは、再送も別経路への転送もしない。
  #|
  #|
