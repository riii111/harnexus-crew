///|
/// Filled by `@template.format`, so a literal brace in it must be doubled.
let worker_return_guidance : String =
  #|
  #|
  #|自律委任の返却先（固定）: {envelope}
  #|この自律案件では、起動・レビュー・PR監視の通常手順よりこの指示を優先する。
  #|追加の worker、通常経路の reviewer、PR監視は起動しない。
  #|親への相談と完了の報告は通常の返信手順と重ねず、固定した返却先に eventId と prompt（結論と根拠の参照）を加える。Cursorでは自分の実スレッドからホスト提供の autonomy_event に渡し、それ以外では自分の実スレッドから harnexus autonomy event の標準入力に JSON を渡して送る。
  #|eventId は task・round・candidate・報告種別で決めて送信前に記録し、再送でも変えない。
  #|レビューは自分のスレッドから harnexus-crew review --request <依頼JSON> --autonomy-generation {generation} で依頼し、修正後も同じ reviewer へ再依頼する。
  #|Cursorでは current_thread_id の結果をこのコマンドだけの CODEX_THREAD_ID に渡す。CLIを使えなければレビューを依頼済みにせず、固定した返却先に状況を報告する。
  #|返った結果の送信元と base・head を harnexus-crew state --request <依頼JSON> と照合し、現在の HEAD が固定 head と一致することも確かめる。
  #|停止・世代違い・送達不明のときは、別の ID での再送も別経路での送信・起動もしない。
  #|レビューでそうなったときは、固定した返却先で親へ状況を報告する。

///|
/// Filled by `@template.format`; reviewer templates link to its heading as `#autonomy-review-return`.
let reviewer_return_guidance : String =
  #|## autonomy-review-return
  #|
  #|読み取りだけで検証し、結果の返却先と送信方法はこの節に従う。
  #|返却先の worker（固定）: {envelope}
  #|固定された親: {parent}
  #|固定 base・head、判定、根拠を prompt に入れ、返却先に parentThreadId（固定された親）・eventId・prompt を加える。Cursorでは自分の実スレッドからホスト提供の autonomy_event に渡し、それ以外では自分の実スレッドから harnexus autonomy event の標準入力に JSON を渡す。
  #|eventId は候補ごとに送信前に決め、再送でも変えない。
  #|停止・世代違い・送達不明のときは、別の ID での再送も別経路への転送もしない。
  #|
  #|
