///|
/// Appended to an autonomous worker's prompt; filled by `@template.format`.
let worker_return_guidance : String =
  #|
  #|
  #|自律委任の返却先（固定）: {envelope}
  #|この自律案件では、親への報告・起動・レビュー・PR監視の通常手順よりこの指示を優先する。
  #|追加の worker、通常経路の reviewer、PR監視は起動しない。
  #|親への相談と完了の報告は、固定した返却先に eventId と prompt（結論と根拠の参照）を加えた JSON を、自分の実スレッドから harnexus autonomy event の標準入力に渡して送る。
  #|eventId は task・round・candidate・報告種別で決めて送信前に記録し、再送でも変えない。
  #|レビューは、自分のスレッドで通常の依頼 JSON を使い harnexus-crew review --request <依頼JSON> --autonomy-generation {generation} で依頼し、指摘を反映したら同じ reviewer へ再依頼する。
  #|返ったレビューの送信元と base・head を harnexus-crew state --request <依頼JSON> の固定値と照合し、現在の HEAD も固定 head と一致することを確かめる。
  #|停止・世代違い・送達不明のときは、別の ID での再送も別経路での送信・起動もしない。
  #|レビューでそうなったときは、固定した返却先で親へ状況を報告する。

///|
/// Prepended to an autonomous reviewer's prompt; reviewer templates link `#autonomy-review-return` here.
let reviewer_return_guidance : String =
  #|## autonomy-review-return
  #|
  #|読み取りだけで検証し、結果の返却先と送信方法はこの節に従う。
  #|返却先の worker（固定）: {envelope}
  #|固定された親: {parent}
  #|固定 base・head、判定、根拠を prompt に入れ、返却先に parentThreadId（固定された親）・eventId・prompt を加えた JSON を、自分の実スレッドから harnexus autonomy event の標準入力に渡す。
  #|eventId は候補ごとに送信前に決め、再送でも変えない。
  #|停止・世代違い・送達不明のときは、別の ID での再送も別経路への転送もしない。
  #|
  #|
