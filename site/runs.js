// scripts/guide-runs.mjs --write で生成します。
export const sources = {
  "examples/guide/umbrella.j2l": "仕様「雨の日の登校」\n\n  入力\n    雨が降っている は 真偽値\n    日傘を使いたい は 真偽値\n\n  操作\n    傘を持って出る = もし 雨が降っている または 日傘を使いたい なら 1 それ以外 0\n\n  保証\n    雨が降っているならば、傘を持って出る = 1\n",
  "examples/guide/alarm.j2l": "仕様「朝の目覚まし」\n\n  入力\n    月曜から金曜 は 真偽値\n    祝日 は 真偽値\n\n  操作\n    音を鳴らす = もし 月曜から金曜 かつ 否定 祝日 なら 1 それ以外 0\n\n  保証\n    祝日ならば、音を鳴らす = 0\n    月曜から金曜 かつ 否定 祝日ならば、音を鳴らす = 1\n",
  "examples/guide/cold.j2l": "仕様「冷凍品の置き配」\n\n  入力\n    置き配を希望している は 真偽値\n    冷凍品がある は 真偽値\n\n  操作\n    置き配にする = もし 置き配を希望している かつ 否定 冷凍品がある なら 1 それ以外 0\n\n  保証\n    冷凍品があるならば、置き配にする = 0\n",
  "examples/guide/deny.j2l": "仕様「冷凍品の置き配」\n\n  入力\n    置き配を希望している は 真偽値\n    冷凍品がある は 真偽値\n\n  操作\n    置き配にする = 0\n\n  保証\n    冷凍品があるならば、置き配にする = 0\n",
  "examples/guide/delivery.j2l": "仕様「冷凍品の置き配」\n\n  入力\n    置き配を希望している は 真偽値\n    冷凍品がある は 真偽値\n\n  操作\n    置き配にする = もし 置き配を希望している かつ 否定 冷凍品がある なら 1 それ以外 0\n\n  保証\n    冷凍品があるならば、置き配にする = 0\n    置き配を希望している かつ 否定 冷凍品があるならば、置き配にする = 1\n    否定 置き配を希望しているならば、置き配にする = 0\n",
  "examples/guide/washer.j2l": "システム「洗濯機のふた」\n  初期 ふたが開いている = 0\n  初期 回転中 = 0\n  不変 回転中 = 1 ならば ふたが開いている = 0\n\n  操作「回す」\n    前提 ふたが開いている = 0 かつ 回転中 = 0\n    更新 回転中 = 1\n\n  操作「止める」\n    前提 回転中 = 1\n    更新 回転中 = 0\n\n  操作「ふたを開ける」\n    前提 ふたが開いている = 0\n    前提 回転中 = 0\n    更新 ふたが開いている = 1\n    確定後 ふたが開いている = 1\n\n  操作「ふたを閉める」\n    前提 ふたが開いている = 1\n    更新 ふたが開いている = 0\n",
  "examples/guide/elevator.j2l": "システム「エレベーターを呼ぶ」\n  初期 到着待ち = 0\n  初期 他の階に寄った = 0\n  不変 到着待ち = 0 または 到着待ち = 1\n  常にいずれ 到着待ち = 0\n\n  操作「呼ぶ」\n    前提 到着待ち = 0\n    更新 到着待ち = 1\n    更新 他の階に寄った = 0\n\n  操作「他の階に寄る」\n    前提 到着待ち = 1 かつ 他の階に寄った = 0\n    更新 他の階に寄った = 1\n\n  操作「呼んだ階に着く」\n    前提 到着待ち = 1\n    更新 到着待ち = 0\n    確定後 到着待ち = 0\n",
  "examples/guide/market.j2l": "システム「ネットスーパーの注文」\n  # 1件の注文を扱います。請求後、発送前に限りキャンセルできます。\n  初期 注文確定済 = 0\n  初期 請求回数 = 0\n  初期 キャンセル済 = 0\n  初期 返金回数 = 0\n  初期 発送済 = 0\n  不変 請求回数 は 1以下\n  不変 返金回数 = キャンセル済\n  不変 キャンセル済 = 1 ならば 発送済 = 0\n  不変 発送済 = 1 ならば 請求回数 = 1\n\n  操作「注文を確定する」\n    前提 注文確定済 = 0\n    更新 注文確定済 = 1\n\n  操作「カードに請求する」\n    前提 注文確定済 = 1\n    前提 請求回数 = 0\n    更新 請求回数 = 請求回数 + 1\n\n  操作「キャンセルする」\n    前提 請求回数 = 1 かつ 発送済 = 0 かつ キャンセル済 = 0\n    更新 キャンセル済 = 1\n    更新 返金回数 = 返金回数 + 1\n    確定後 返金回数 = 1\n\n  操作「発送する」\n    前提 請求回数 = 1 かつ 発送済 = 0\n    前提 キャンセル済 = 0\n    更新 発送済 = 1\n",
  "examples/guide/stock.j2l": "仕様「アイスの購入」\n\n  入力\n    在庫数 は 0以上の整数（個）\n    注文数 は 1以上の整数（個）\n\n  前提\n    注文数 は 在庫数 以下\n\n  操作\n    購入後の在庫数 = 在庫数 - 注文数\n\n  保証\n    購入後の在庫数 は 0以上\n    購入後の在庫数 + 注文数 = 在庫数\n",
  "examples/guide/stock-bad.j2l": "仕様「アイスの購入」\n\n  入力\n    在庫数 は 0以上の整数（個）\n    注文数 は 1以上の整数（個）\n\n  前提\n    注文数 は 在庫数 以下\n\n  操作\n    購入後の在庫数 = 在庫数 + 注文数\n\n  保証\n    購入後の在庫数 は 0以上\n",
  "examples/guide/alarm-bad.j2l": "仕様「朝の目覚まし」\n\n  入力\n    月曜から金曜 は 真偽値\n    祝日 は 真偽値\n\n  操作\n    音を鳴らす = もし 月曜から金曜 なら 1 それ以外 0\n\n  保証\n    祝日ならば、音を鳴らす = 0\n    月曜から金曜 かつ 否定 祝日ならば、音を鳴らす = 1\n",
  "examples/guide/bath.j2l": "仕様「浴室の照明」\n\n  入力\n    入浴中 は 真偽値\n    動きを検知した は 真偽値\n\n  操作\n    照明をつける = もし 動きを検知した なら 1 それ以外 0\n\n  保証\n    入浴中ならば、照明をつける = 1\n",
  "examples/guide/delivery-bad.j2l": "仕様「冷凍品の置き配」\n\n  入力\n    置き配を希望している は 真偽値\n    冷凍品がある は 真偽値\n\n  操作\n    置き配にする = もし 置き配を希望している なら 1 それ以外 0\n\n  保証\n    冷凍品があるならば、置き配にする = 0\n",
  "examples/guide/deny-bad.j2l": "仕様「冷凍品の置き配」\n\n  入力\n    置き配を希望している は 真偽値\n    冷凍品がある は 真偽値\n\n  操作\n    置き配にする = 0\n\n  保証\n    冷凍品があるならば、置き配にする = 0\n    置き配を希望している かつ 否定 冷凍品があるならば、置き配にする = 1\n    否定 置き配を希望しているならば、置き配にする = 0\n",
  "examples/guide/washer-bad.j2l": "システム「洗濯機のふた」\n  初期 ふたが開いている = 0\n  初期 回転中 = 0\n  不変 回転中 = 1 ならば ふたが開いている = 0\n\n  操作「回す」\n    前提 ふたが開いている = 0 かつ 回転中 = 0\n    更新 回転中 = 1\n\n  操作「止める」\n    前提 回転中 = 1\n    更新 回転中 = 0\n\n  操作「ふたを開ける」\n    前提 ふたが開いている = 0\n    更新 ふたが開いている = 1\n    確定後 ふたが開いている = 1\n\n  操作「ふたを閉める」\n    前提 ふたが開いている = 1\n    更新 ふたが開いている = 0\n",
  "examples/guide/elevator-bad.j2l": "システム「エレベーターを呼ぶ」\n  初期 到着待ち = 0\n  初期 他の階に寄った = 0\n  不変 到着待ち = 0 または 到着待ち = 1\n  常にいずれ 到着待ち = 0\n\n  操作「呼ぶ」\n    前提 到着待ち = 0\n    更新 到着待ち = 1\n    更新 他の階に寄った = 0\n\n  操作「他の階に寄る」\n    前提 到着待ち = 1 かつ 他の階に寄った = 0\n    更新 他の階に寄った = 0\n\n  操作「呼んだ階に着く」\n    前提 到着待ち = 1\n    更新 到着待ち = 0\n    確定後 到着待ち = 0\n",
  "examples/guide/market-bad.j2l": "システム「ネットスーパーの注文」\n  # 1件の注文を扱います。請求後、発送前に限りキャンセルできます。\n  初期 注文確定済 = 0\n  初期 請求回数 = 0\n  初期 キャンセル済 = 0\n  初期 返金回数 = 0\n  初期 発送済 = 0\n  不変 請求回数 は 1以下\n  不変 返金回数 = キャンセル済\n  不変 キャンセル済 = 1 ならば 発送済 = 0\n  不変 発送済 = 1 ならば 請求回数 = 1\n\n  操作「注文を確定する」\n    前提 注文確定済 = 0\n    更新 注文確定済 = 1\n\n  操作「カードに請求する」\n    前提 注文確定済 = 1\n    更新 請求回数 = 請求回数 + 1\n\n  操作「キャンセルする」\n    前提 請求回数 = 1 かつ 発送済 = 0 かつ キャンセル済 = 0\n    更新 キャンセル済 = 1\n    更新 返金回数 = 返金回数 + 1\n    確定後 返金回数 = 1\n\n  操作「発送する」\n    前提 請求回数 = 1 かつ 発送済 = 0\n    前提 キャンセル済 = 0\n    更新 発送済 = 1\n",
  "examples/guide/market-refund-bad.j2l": "システム「ネットスーパーの注文」\n  # 1件の注文を扱います。請求後、発送前に限りキャンセルできます。\n  初期 注文確定済 = 0\n  初期 請求回数 = 0\n  初期 キャンセル済 = 0\n  初期 返金回数 = 0\n  初期 発送済 = 0\n  不変 請求回数 は 1以下\n  不変 返金回数 = キャンセル済\n  不変 キャンセル済 = 1 ならば 発送済 = 0\n  不変 発送済 = 1 ならば 請求回数 = 1\n\n  操作「注文を確定する」\n    前提 注文確定済 = 0\n    更新 注文確定済 = 1\n\n  操作「カードに請求する」\n    前提 注文確定済 = 1\n    前提 請求回数 = 0\n    更新 請求回数 = 請求回数 + 1\n\n  操作「キャンセルする」\n    前提 請求回数 = 1 かつ 発送済 = 0 かつ キャンセル済 = 0\n    更新 キャンセル済 = 1\n    確定後 返金回数 = 1\n\n  操作「発送する」\n    前提 請求回数 = 1 かつ 発送済 = 0\n    前提 キャンセル済 = 0\n    更新 発送済 = 1\n",
  "examples/guide/market-ship-bad.j2l": "システム「ネットスーパーの注文」\n  # 1件の注文を扱います。請求後、発送前に限りキャンセルできます。\n  初期 注文確定済 = 0\n  初期 請求回数 = 0\n  初期 キャンセル済 = 0\n  初期 返金回数 = 0\n  初期 発送済 = 0\n  不変 請求回数 は 1以下\n  不変 返金回数 = キャンセル済\n  不変 キャンセル済 = 1 ならば 発送済 = 0\n  不変 発送済 = 1 ならば 請求回数 = 1\n\n  操作「注文を確定する」\n    前提 注文確定済 = 0\n    更新 注文確定済 = 1\n\n  操作「カードに請求する」\n    前提 注文確定済 = 1\n    前提 請求回数 = 0\n    更新 請求回数 = 請求回数 + 1\n\n  操作「キャンセルする」\n    前提 請求回数 = 1 かつ 発送済 = 0 かつ キャンセル済 = 0\n    更新 キャンセル済 = 1\n    更新 返金回数 = 返金回数 + 1\n    確定後 返金回数 = 1\n\n  操作「発送する」\n    前提 請求回数 = 1 かつ 発送済 = 0\n    更新 発送済 = 1\n",
  "examples/guide/stock-last.j2l": "仕様「アイスの購入」\n\n  入力\n    在庫数 は 0以上の整数（個）\n    注文数 は 1以上の整数（個）\n\n  前提\n    注文数 は 在庫数 以下\n\n  操作\n    購入後の在庫数 = 在庫数 - 注文数\n\n  保証\n    購入後の在庫数 は 1以上\n    購入後の在庫数 + 注文数 = 在庫数\n",
  "examples/guide/stock-strong.j2l": "仕様「アイスの購入」\n\n  入力\n    在庫数 は 0以上の整数（個）\n    注文数 は 1以上の整数（個）\n\n  前提\n    注文数 は 在庫数 以下\n\n  操作\n    購入後の在庫数 = 在庫数 + 注文数\n\n  保証\n    購入後の在庫数 は 0以上\n    購入後の在庫数 + 注文数 = 在庫数\n",
  "examples/intro/雨と傘.j2l": "仕様「雨と傘」\n\n  入力\n    雨がふっている は 真偽値\n    傘をさしている は 真偽値\n\n  前提\n    雨がふっているならば、傘をさしている\n\n  保証\n    傘をさしているならば、雨がふっている\n",
  "examples/guide/race.j2l": "システム「最後のアイスを二人で注文する」\n  初期 在庫 = 1\n  初期 販売済 = 0\n  # AとBは二人の注文です。0が確認前、1が確認済み、2が確定済みです。\n  初期 A = 0\n  初期 B = 0\n  不変 在庫 + 販売済 = 1\n\n  操作「Aが確認」\n    前提 A = 0 かつ 在庫 = 1\n    更新 A = 1\n\n  操作「Bが確認」\n    前提 B = 0 かつ 在庫 = 1\n    更新 B = 1\n\n  操作「Aが確定」\n    前提 A = 1\n    更新 A = 2\n    更新 在庫 = 0\n    更新 販売済 = 販売済 + 1\n\n  操作「Bが確定」\n    前提 B = 1\n    更新 B = 2\n    更新 在庫 = 0\n    更新 販売済 = 販売済 + 1\n",
  "examples/guide/race-guarded.j2l": "システム「最後のアイスを二人で注文する」\n  初期 在庫 = 1\n  初期 販売済 = 0\n  # AとBは二人の注文です。0が確認前、1が確認済み、2が確定済みです。\n  初期 A = 0\n  初期 B = 0\n  不変 在庫 + 販売済 = 1\n\n  操作「Aが確認」\n    前提 A = 0 かつ 在庫 = 1\n    更新 A = 1\n\n  操作「Bが確認」\n    前提 B = 0 かつ 在庫 = 1\n    更新 B = 1\n\n  操作「Aが確定」\n    前提 A = 1 かつ 在庫 = 1\n    更新 A = 2\n    更新 在庫 = 0\n    更新 販売済 = 販売済 + 1\n\n  操作「Bが確定」\n    前提 B = 1 かつ 在庫 = 1\n    更新 B = 2\n    更新 在庫 = 0\n    更新 販売済 = 販売済 + 1\n",
  "examples/guide/impossible.j2l": "仕様「アイスの購入」\n\n  入力\n    在庫数 は 0以上の整数（個）\n    注文数 は 1以上の整数（個）\n\n  前提\n    注文数 は 0以下\n\n  操作\n    購入後の在庫数 = 在庫数 - 注文数\n\n  保証\n    購入後の在庫数 は 0以上\n    購入後の在庫数 + 注文数 = 在庫数\n",
  "examples/商品購入.j2l": "仕様「商品注文後の在庫数」\n\n  入力\n    在庫数 は 0以上の整数（個）\n    注文数 は 整数（個）\n    決済成功 は 真偽値\n\n  操作\n    注文後の在庫数 = もし 決済成功 かつ 注文数 は 1以上 かつ 注文数 は 在庫数 以下 なら 在庫数 - 注文数 それ以外 在庫数\n\n  保証\n    注文後の在庫数 は 0以上\n    決済成功 かつ 注文数 は 1以上 かつ 注文数 は 在庫数 以下ならば、注文後の在庫数 + 注文数 = 在庫数\n    否定 決済成功ならば、注文後の在庫数 = 在庫数\n    注文数 は 0以下ならば、注文後の在庫数 = 在庫数\n    注文数 は 在庫数 より大きいならば、注文後の在庫数 = 在庫数\n",
  "examples/guide/Delivery.lean": "structure Order where\n  wantsDrop : Bool\n  frozen : Bool\n\ndef leaveAtDoor (order : Order) : Bool :=\n  order.wantsDrop && !order.frozen\n\ndef KeepsCold (order : Order) : Prop :=\n  order.frozen = true → leaveAtDoor order = false\n\n#eval leaveAtDoor ⟨true, true⟩\n#eval leaveAtDoor ⟨true, false⟩\n\ntheorem safe (order : Order) : KeepsCold order := by\n  intro frozen\n  simp [leaveAtDoor, frozen]\n\n#print axioms safe\n",
  "examples/guide/Receipts.lean": "import Japanese2Lean.Story\nopen J2l.Story\n\ndef before : Evidence := ⟨[\"A\"], none⟩\n\n#eval checkRun before ⟨[\"A\"], some \"A\"⟩\n#eval checkRun before ⟨[\"B\"], some \"B\"⟩\n#eval checkRun before ⟨[\"A\", \"B\"], some \"B\"⟩\n#eval checkRun before ⟨[\"A\"], none⟩\n#check checkRun_iff\n#print axioms checkRun_iff\n",
  "examples/guide/Meaning.lean": "import Japanese2Lean.Semantics\n\n#check J2l.Node.eval_iff\n#print axioms J2l.Node.eval_iff\n",
  "examples/purchase-story/PurchaseStory.lean": "import Japanese2Lean.Story\nopen J2l.Story\n\n/-\nチケットを一度だけ購入し、中断後にも結果を確認できるか\n\n共通の保証 Holds を、注文IDを使う方式で検証する。\n\n対象は利用者が始めた1回の購入で、希望枚数は1枚とする。ほかの購入は含まない。\n在庫に余裕があり、決済拒否、取り消し、同時処理は起きない。\n任意の有限回の中断後、本人が「この購入を続ける」を選び、最後の通信は成功する。\n実装やDBの動作、利用者の操作、画面の記録がこの前提に従うかは別に検証する。\n-/\nnamespace PurchaseStory\n\n/- 1. 利用者の目的を定義する。注文の保存方式や通信の識別子は指定しない。 -/\n\ninductive Interruption where\n  | lostBefore  -- 確定する前に要求が失われた\n  | lostAfter   -- 確定したが応答が届かなかった\n  | reopen      -- 画面を開き直した\n  deriving Repr\n\nabbrev History := List Interruption\n\n/- 2. 一つの実現方式を定義する。要求IDを注文番号として使う。\n   再開時に必ず送信する方式を対象とする。注文を照会してから再開する方式は対象外。 -/\n\nstructure State where\n  key : String\n  rows : List String\n  deriving Repr\n\n/-- 同じIDの注文がすでにあれば、追加しない。 -/\ndef commit (s : State) : List String :=\n  if s.key ∈ s.rows then s.rows else s.key :: s.rows\n\n/-- 再読込時にIDをどう復元するかを restore として外から渡す。 -/\ndef step (restore : String → String) (s : State) : Interruption → State\n  | .lostBefore => s\n  | .lostAfter => { s with rows := commit s }\n  | .reopen => { s with key := restore s.key }\n\ndef run (restore : String → String) (k : String) (h : History) : State :=\n  h.foldl (step restore) ⟨k, []⟩\n\ndef pending (s : State) : Evidence := ⟨s.rows, none⟩\nabbrev Display := State → Option String\n\ndef resume (display : Display) (s : State) : Evidence :=\n  ⟨commit s, display { s with rows := commit s }⟩\n\ndef correctDisplay : Display := fun s => some s.key\n\ndef journey (restore : String → String) (display : Display) (k : String) : Journey History where\n  interrupted h := pending (run restore k h)\n  resumed h := resume display (run restore k h)\n\n/- 3. 下位の保証をつなぐ。DBの重複防止だけで十分かも調べる。 -/\n\n/-- DBではそれぞれのIDに対して注文が高々1件だけ確定する。 -/\ndef OncePerKey (s : State) : Prop := s.rows.Nodup\n\n/-- この購入で確定済みの注文があれば、再開時にもそのIDが使われる。 -/\ndef SamePurchase (s : State) : Prop := ∀ i ∈ s.rows, i = s.key\n\n/-- 確定後に表示される注文番号が、再開した購入の番号と一致する。 -/\ndef ShowsReceipt (display : Display) (s : State) : Prop :=\n  display { s with rows := commit s } = some s.key\n\ntheorem commit_unique (s : State) (u : OncePerKey s) : (commit s).Nodup := by\n  unfold commit\n  split\n  · exact u\n  · exact List.nodup_cons.mpr ⟨by assumption, u⟩\n\nprivate theorem invariant (restore : String → String) (P : State → Prop)\n    (preserved : ∀ s e, P s → P (step restore s e)) (h : History) (s : State)\n    (start : P s) : P (h.foldl (step restore) s) := by\n  induction h generalizing s with\n  | nil => exact start\n  | cons a t ih => exact ih _ (preserved _ a start)\n\n/-- 画面がIDを失う方式でも、IDごとの重複防止は成り立つ。 -/\ntheorem always_unique (restore : String → String) (k : String) (h : History) :\n    OncePerKey (run restore k h) ∧ (commit (run restore k h)).Nodup := by\n  suffices u : OncePerKey (run restore k h) from ⟨u, commit_unique _ u⟩\n  apply invariant restore OncePerKey _ h\n  · simp [OncePerKey]\n  · intro s e u\n    cases e with\n    | lostBefore => exact u\n    | lostAfter => exact commit_unique _ u\n    | reopen => exact u\n\ntheorem local_iff (display : Display) (s : State) :\n    (Safe (pending s) ∧ Completed (pending s) (resume display s)) ↔\n    (OncePerKey s ∧ SamePurchase s ∧ ShowsReceipt display s) := by\n  rcases s with ⟨k, rows⟩\n  match rows with\n  | [] => simp [Safe, pending, Completed, resume, commit, OncePerKey, ShowsReceipt, SamePurchase]\n  | [x] =>\n    by_cases hx : x = k\n    · subst x\n      simp [Safe, pending, Completed, resume, commit, OncePerKey, ShowsReceipt, SamePurchase]\n    · simp [Safe, pending, Completed, resume, commit, OncePerKey, ShowsReceipt, SamePurchase, hx, Ne.symm hx]\n  | x :: y :: rest =>\n    simp only [Safe, pending, List.length_cons, OncePerKey, ShowsReceipt, SamePurchase]\n    constructor\n    · intro bad\n      have := bad.1.1\n      omega\n    · rintro ⟨nd, same, _⟩\n      have ex := same x (by simp)\n      have ey := same y (by simp)\n      exact False.elim ((List.nodup_cons.mp nd).1 (by simp [ex, ey]))\n\n/-- この方式では、三つの保証がそろうことがストーリー成立の必要十分条件。 -/\ntheorem decomposition (restore : String → String) (display : Display) (k : String) :\n    Holds (journey restore display k) ↔\n      ∀ h, OncePerKey (run restore k h) ∧ SamePurchase (run restore k h) ∧\n        ShowsReceipt display (run restore k h) :=\n  forall_congr' fun _ => local_iff display _\n\n/-- 画面が要求IDを示す場合に、再読込時のIDの復元について必要十分条件を特定する。 -/\ntheorem story_iff_restore (restore : String → String) (k : String) :\n    Holds (journey restore correctDisplay k) ↔ restore k = k := by\n  rw [decomposition]\n  constructor\n  · intro ok\n    have same := (ok [.lostAfter, .reopen]).2.1\n    exact (same k (by simp [run, step, commit])).symm\n  · intro keep h\n    refine ⟨(always_unique restore k h).1, ?_, rfl⟩\n    suffices stable : (run restore k h).key = k ∧ SamePurchase (run restore k h)\n        from stable.2\n    apply invariant restore (fun s => s.key = k ∧ SamePurchase s) _ h\n    · simp [SamePurchase]\n    · rintro s e ⟨key, same⟩\n      cases e with\n      | lostBefore => exact ⟨key, same⟩\n      | lostAfter =>\n        refine ⟨key, ?_⟩\n        simp only [SamePurchase, step, commit]\n        split\n        · exact same\n        · intro i hi\n          rcases List.mem_cons.mp hi with eq | old\n          · exact eq\n          · exact same i old\n      | reopen =>\n        simp [SamePurchase, step, key, keep] at same ⊢\n        exact same\n\ntheorem stable_works (k : String) : Holds (journey id correctDisplay k) :=\n  (story_iff_restore id k).mpr rfl\n\n/-- 毎回新しいIDを使うと、各IDの一意性が保たれていても目的を達成できない。 -/\ntheorem fresh_fails (k : String) (fresh : String → String) (changed : fresh k ≠ k) :\n    ¬ Holds (journey fresh correctDisplay k) := by\n  rw [story_iff_restore]\n  exact changed\n\ndef examplePath : History := [.lostAfter, .reopen]\n\n#guard ((journey id correctDisplay \"7\").resumed examplePath).committed == [\"7\"]\n#guard ((journey (fun _ => \"8\") correctDisplay \"7\").resumed examplePath).committed == [\"8\", \"7\"]\n\n/-- IDを維持しても、確定した注文を示さない画面では目的を達成できない。 -/\ntheorem no_display_fails (k : String) : ¬ Holds (journey id (fun _ => none) k) := by\n  intro ok\n  have wrong := ((decomposition _ _ _).mp ok []).2.2\n  simp [ShowsReceipt] at wrong\n\n/- 4. 利用者に見える情報だけで判断できるか。\n   ここでは「確定済みか未確定かを本人は区別できない」二つの状況を想定する。\n   同じ購入を安全に再送する機能も、追加照会もなく、新規購入か中止の二択とする。\n   一度だけ確定するという件数の条件だけでも、両方に通用する選択は存在しない。 -/\nnamespace Decision\n\ninductive Action where\n  | stop\n  | buyNew\n\ndef count (already : Bool) (a : Action) : Nat :=\n  (if already then 1 else 0) + (match a with | .stop => 0 | .buyNew => 1)\n\ntheorem each_state_has_an_answer : ∀ already, ∃ a, count already a = 1 := by\n  intro already\n  cases already\n  · exact ⟨.buyNew, rfl⟩\n  · exact ⟨.stop, rfl⟩\n\n/-- どちらの状況でも同じ画面しか見えない場合の、選択方法の限界。 -/\ntheorem no_blind_choice : ¬ ∃ a, ∀ already, count already a = 1 := by\n  rintro ⟨a, works⟩\n  cases a with\n  | stop => have := works false; contradiction\n  | buyNew => have := works true; contradiction\n\nend Decision\n\nend PurchaseStory\n",
  "examples/guide/path.lean.txt": "open PurchaseStory\n#eval ((journey id correctDisplay \"A\").resumed examplePath).committed\n#eval ((journey (fun _ => \"B\") correctDisplay \"A\").resumed examplePath).committed\n#eval ((journey id (fun _ => none) \"A\").resumed examplePath).shown\n#check stable_works\n#check fresh_fails\n#check no_display_fails\n#check Decision.no_blind_choice\n#print axioms decomposition\n",
  "examples/guide/compare.mjs": "import { execFileSync } from \"node:child_process\";\n\n// 店の案内から決めた期待値。希望あり、冷凍品なしなら置き配する。\nconst want = 1;\n// 誤ってすべて手渡しにした実装。\nfunction delivery(wantsDrop, frozen) {\n  return 0;\n}\n\nconst { cases } = JSON.parse(execFileSync(\"bin/j2l\", [\n  \"cases\", \"examples/guide/deny.j2l\", \"置き配にする\", \"2\"\n], { encoding: \"utf8\" }));\nconst sample = cases.find(row => row.args.join(\",\") === \"1,0\");\nconst model = Number(sample.expected);\nconst actual = delivery(true, false);\nconsole.log(\"仕様\", model, \"実装\", actual, \"店の約束\", want);\nconsole.log(\"仕様と実装の一致\", model === actual);\nconsole.log(\"店の約束との一致\", actual === want);\nif (model !== want || actual !== want) process.exitCode = 1;\n",
  "examples/guide/goal.txt": "アイスを一つ注文したい。送信直後に通信が切れても、二重注文にならず、確定した注文番号を本人が確認できるようにしたい。\n",
  "examples/guide/orders.j2l": "ユーザーストーリー「通信が切れてもアイスを一つだけ注文できる」\n  保証 一度だけ確定し、再開後にその結果を確認できる\n  経路「通常購入」\n  経路「確定前の中断後に画面を開き直す」\n  経路「確定後の応答喪失から同じ画面で再送する」\n  経路「確定後の応答喪失から画面を開き直す」\n",
  "examples/guide/runs.json": "[\n  {\"path\":\"通常購入\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定前の中断後に画面を開き直す\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から画面を開き直す\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}}\n]\n",
  "examples/guide/swap.json": "[\n  {\"path\":\"通常購入\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定前の中断後に画面を開き直す\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から画面を開き直す\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"B\"],\"shown\":\"B\"}}\n]\n",
  "examples/guide/duplicate.json": "[\n  {\"path\":\"通常購入\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定前の中断後に画面を開き直す\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から画面を開き直す\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"A\",\"B\"],\"shown\":\"B\"}}\n]\n",
  "examples/guide/missing.json": "[\n  {\"path\":\"通常購入\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定前の中断後に画面を開き直す\",\"before\":{\"committed\":[],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}},\n  {\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"before\":{\"committed\":[\"A\"],\"shown\":null},\"after\":{\"committed\":[\"A\"],\"shown\":\"A\"}}\n]\n",
  "examples/guide/safe.json": "[{\"operation\":\"配達状況の共有\",\"allowed\":true,\"present\":true,\"allowedFields\":[\"status\"],\"fields\":[\"status\"]}]\n",
  "examples/guide/leak.json": "[{\"operation\":\"配達状況の共有\",\"allowed\":true,\"present\":true,\"allowedFields\":[\"status\"],\"fields\":[\"status\",\"address\"]}]\n",
  "examples/guide/lacking.json": "[{\"operation\":\"配達状況の共有\",\"allowed\":true,\"present\":true,\"allowedFields\":[\"status\"]}]\n",
  "examples/guide/private.json": "[{\"operation\":\"配達状況の共有\",\"before\":\"配達中A町\",\"after\":\"配達中B町\"}]\n",
  "examples/guide/cancel.json": "[{\"operation\":\"キャンセル\",\"success\":false,\"before\":{\"注文\":1,\"在庫\":0},\"after\":{\"注文\":0,\"在庫\":0},\"expected\":{\"注文\":0,\"在庫\":1}}]\n",
  "examples/guide/refund.json": "[{\"operation\":\"キャンセル\",\"received\":1000,\"refunded\":400,\"refund\":1000}]\n",
  "examples/guide/duty.j2l": "システム「当番の交代」\n  初期 担当者 = 0\n  初期 交代回数 = 0\n  不変 担当者 は 0以上 かつ 担当者 は 1以下\n  不変 交代回数 は 0以上\n\n  操作「交代する」\n    更新 担当者 = 1 - 担当者\n    更新 交代回数 = 交代回数 + 1\n",
  "examples/guide/duty.json": "{\n  \"initial\": \"a\",\n  \"states\": {\"a\": {\"担当者\": 0}, \"b\": {\"担当者\": 1}},\n  \"counters\": [\"交代回数\"],\n  \"transitions\": [\n    {\"from\": \"a\", \"operation\": \"交代する\", \"to\": \"b\", \"delta\": {\"交代回数\": 1}},\n    {\"from\": \"b\", \"operation\": \"交代する\", \"to\": \"a\", \"delta\": {\"交代回数\": 1}}\n  ]\n}\n",
  "examples/guide/duty-wrong.json": "{\n  \"initial\": \"a\",\n  \"states\": {\"a\": {\"担当者\": 0}, \"b\": {\"担当者\": 1}},\n  \"counters\": [\"交代回数\"],\n  \"transitions\": [\n    {\"from\": \"a\", \"operation\": \"交代する\", \"to\": \"b\", \"delta\": {\"交代回数\": 1}},\n    {\"from\": \"b\", \"operation\": \"交代する\", \"to\": \"a\", \"delta\": {\"交代回数\": 2}}\n  ]\n}\n",
  "examples/guide/partial.json": "{\n  \"model\": \"../商品購入.j2l\",\n  \"sources\": [\n    \"checkout.go\"\n  ],\n  \"items\": [\n    {\n      \"id\": \"paid\",\n      \"requirement\": \"決済済みで購入可能なら注文数だけ在庫が減る\",\n      \"operation\": \"checkout.go#checkout\",\n      \"status\": \"COVERED\",\n      \"modelLine\": 9,\n      \"guaranteeLine\": 13\n    }\n  ]\n}\n",
  "examples/guide/checkout.go": "package shop\n\nfunc checkout(quantity, stock int64, paid bool) int64 {\n\tif !paid || quantity <= 0 || quantity > stock {\n\t\treturn stock\n\t}\n\treturn stock - quantity\n}\n",
  "examples/guide/links.json": "{\n  \"model\":\"../商品購入.j2l\",\n  \"sources\":[\"checkout.go\"],\n  \"items\":[\n    {\"id\":\"paid\",\"requirement\":\"決済済みで購入可能なら注文数だけ在庫が減る\",\"operation\":\"checkout.go#checkout\",\"status\":\"COVERED\",\"modelLine\":9,\"guaranteeLine\":13},\n    {\"id\":\"retry\",\"requirement\":\"同じ注文の再送で在庫を二度減らさない\",\"operation\":\"checkout.go#checkout\",\"status\":\"MISSING\"}\n  ]\n}\n"
};
export const runs = {
  "umbrella": {
    "files": [
      "examples/guide/umbrella.j2l"
    ],
    "command": "bin/j2l check examples/guide/umbrella.j2l",
    "status": 0,
    "output": "雨の日の登校　証明済み\n  11行目　証明済み　雨が降っているならば、傘を持って出る = 1"
  },
  "alarm": {
    "files": [
      "examples/guide/alarm.j2l"
    ],
    "command": "bin/j2l check examples/guide/alarm.j2l",
    "status": 0,
    "output": "朝の目覚まし　証明済み\n  11行目　証明済み　祝日ならば、音を鳴らす = 0\n  12行目　証明済み　月曜から金曜 かつ 否定 祝日ならば、音を鳴らす = 1"
  },
  "cold": {
    "files": [
      "examples/guide/cold.j2l"
    ],
    "command": "bin/j2l check examples/guide/cold.j2l",
    "status": 0,
    "output": "冷凍品の置き配　証明済み\n  11行目　証明済み　冷凍品があるならば、置き配にする = 0"
  },
  "deny": {
    "files": [
      "examples/guide/deny.j2l"
    ],
    "command": "bin/j2l check examples/guide/deny.j2l",
    "status": 0,
    "output": "冷凍品の置き配　証明済み\n  11行目　証明済み　冷凍品があるならば、置き配にする = 0"
  },
  "delivery": {
    "files": [
      "examples/guide/delivery.j2l"
    ],
    "command": "bin/j2l check examples/guide/delivery.j2l",
    "status": 0,
    "output": "冷凍品の置き配　証明済み\n  11行目　証明済み　冷凍品があるならば、置き配にする = 0\n  12行目　証明済み　置き配を希望している かつ 否定 冷凍品があるならば、置き配にする = 1\n  13行目　証明済み　否定 置き配を希望しているならば、置き配にする = 0"
  },
  "washer": {
    "files": [
      "examples/guide/washer.j2l"
    ],
    "command": "bin/j2l check examples/guide/washer.j2l",
    "status": 0,
    "output": "洗濯機のふた　不変条件・事後条件を証明済み　3状態 4遷移"
  },
  "elevator": {
    "files": [
      "examples/guide/elevator.j2l"
    ],
    "command": "bin/j2l check examples/guide/elevator.j2l",
    "status": 0,
    "output": "エレベーターを呼ぶ　不変条件・事後条件を証明済み　4状態 5遷移\n全到達状態で確認　常にいずれ 到着待ち = 0"
  },
  "market": {
    "files": [
      "examples/guide/market.j2l"
    ],
    "command": "bin/j2l check examples/guide/market.j2l",
    "status": 0,
    "output": "ネットスーパーの注文　不変条件・事後条件を証明済み　5状態 4遷移"
  },
  "stock": {
    "files": [
      "examples/guide/stock.j2l"
    ],
    "command": "bin/j2l check examples/guide/stock.j2l",
    "status": 0,
    "output": "アイスの購入　証明済み\n  14行目　証明済み　購入後の在庫数 は 0以上\n  15行目　証明済み　購入後の在庫数 + 注文数 = 在庫数"
  },
  "stock-bad": {
    "files": [
      "examples/guide/stock-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/stock-bad.j2l",
    "status": 0,
    "output": "アイスの購入　証明済み\n  14行目　証明済み　購入後の在庫数 は 0以上"
  },
  "alarm-bad": {
    "files": [
      "examples/guide/alarm-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/alarm-bad.j2l",
    "status": 1,
    "output": "朝の目覚まし　反例あり\n  11行目　反例あり　祝日ならば、音を鳴らす = 0\n    月曜から金曜 = 真、祝日 = 真、音を鳴らす = 1\n  12行目　証明済み　月曜から金曜 かつ 否定 祝日ならば、音を鳴らす = 1"
  },
  "bath": {
    "files": [
      "examples/guide/bath.j2l"
    ],
    "command": "bin/j2l check examples/guide/bath.j2l",
    "status": 1,
    "output": "浴室の照明　反例あり\n  11行目　反例あり　入浴中ならば、照明をつける = 1\n    入浴中 = 真、動きを検知した = 偽、照明をつける = 0"
  },
  "delivery-bad": {
    "files": [
      "examples/guide/delivery-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/delivery-bad.j2l",
    "status": 1,
    "output": "冷凍品の置き配　反例あり\n  11行目　反例あり　冷凍品があるならば、置き配にする = 0\n    置き配を希望している = 真、冷凍品がある = 真、置き配にする = 1"
  },
  "deny-bad": {
    "files": [
      "examples/guide/deny-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/deny-bad.j2l",
    "status": 1,
    "output": "冷凍品の置き配　反例あり\n  11行目　証明済み　冷凍品があるならば、置き配にする = 0\n  12行目　反例あり　置き配を希望している かつ 否定 冷凍品があるならば、置き配にする = 1\n    置き配を希望している = 真、冷凍品がある = 偽、置き配にする = 0\n  13行目　証明済み　否定 置き配を希望しているならば、置き配にする = 0"
  },
  "washer-bad": {
    "files": [
      "examples/guide/washer-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/washer-bad.j2l",
    "status": 1,
    "output": "反例あり　4行目 回転中 = 1 ならば ふたが開いている = 0\n初期 → 回す → ふたを開ける　状態 [1, 1]"
  },
  "elevator-bad": {
    "files": [
      "examples/guide/elevator-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/elevator-bad.j2l",
    "status": 1,
    "output": "反例あり　5行目 常にいずれ 到着待ち = 0\n初期 → 呼ぶ → 繰り返し[他の階に寄る]"
  },
  "market-bad": {
    "files": [
      "examples/guide/market-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/market-bad.j2l",
    "status": 1,
    "output": "反例あり　8行目 請求回数 は 1以下\n初期 → 注文を確定する → カードに請求する → カードに請求する　状態 [1, 2, 0, 0, 0]"
  },
  "market-refund-bad": {
    "files": [
      "examples/guide/market-refund-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/market-refund-bad.j2l",
    "status": 1,
    "output": "反例あり　25行目 返金回数 = 1\n初期 → 注文を確定する → カードに請求する → キャンセルする　状態 [1, 1, 1, 0, 0]"
  },
  "market-ship-bad": {
    "files": [
      "examples/guide/market-ship-bad.j2l"
    ],
    "command": "bin/j2l check examples/guide/market-ship-bad.j2l",
    "status": 1,
    "output": "反例あり　10行目 キャンセル済 = 1 ならば 発送済 = 0\n初期 → 注文を確定する → カードに請求する → キャンセルする → 発送する　状態 [1, 1, 1, 1, 1]"
  },
  "stock-last": {
    "files": [
      "examples/guide/stock-last.j2l"
    ],
    "command": "bin/j2l check examples/guide/stock-last.j2l",
    "status": 1,
    "output": "アイスの購入　反例あり\n  14行目　反例あり　購入後の在庫数 は 1以上\n    在庫数 = 1個、注文数 = 1個、購入後の在庫数 = 0個\n  15行目　証明済み　購入後の在庫数 + 注文数 = 在庫数"
  },
  "stock-strong": {
    "files": [
      "examples/guide/stock-strong.j2l"
    ],
    "command": "bin/j2l check examples/guide/stock-strong.j2l",
    "status": 1,
    "output": "アイスの購入　反例あり\n  14行目　証明済み　購入後の在庫数 は 0以上\n  15行目　反例あり　購入後の在庫数 + 注文数 = 在庫数\n    在庫数 = 1個、注文数 = 1個、購入後の在庫数 = 2個"
  },
  "inverse": {
    "files": [
      "examples/intro/雨と傘.j2l"
    ],
    "command": "bin/j2l check examples/intro/雨と傘.j2l",
    "status": 1,
    "output": "雨と傘　反例あり\n  11行目　反例あり　傘をさしているならば、雨がふっている\n    雨がふっている = 偽、傘をさしている = 真"
  },
  "race": {
    "files": [
      "examples/guide/race.j2l"
    ],
    "command": "bin/j2l check examples/guide/race.j2l",
    "status": 1,
    "output": "反例あり　7行目 在庫 + 販売済 = 1\n初期 → Aが確認 → Bが確認 → Aが確定 → Bが確定　状態 [0, 2, 2, 2]"
  },
  "race-guarded": {
    "files": [
      "examples/guide/race-guarded.j2l"
    ],
    "command": "bin/j2l check examples/guide/race-guarded.j2l",
    "status": 0,
    "output": "最後のアイスを二人で注文する　不変条件・事後条件を証明済み　8状態 8遷移"
  },
  "impossible": {
    "files": [
      "examples/guide/impossible.j2l"
    ],
    "command": "bin/j2l check examples/guide/impossible.j2l",
    "status": 1,
    "output": "アイスの購入　前提矛盾\n  14行目　未証明　購入後の在庫数 は 0以上\n  15行目　未証明　購入後の在庫数 + 注文数 = 在庫数"
  },
  "paid": {
    "files": [
      "examples/商品購入.j2l"
    ],
    "command": "bin/j2l check examples/商品購入.j2l",
    "status": 0,
    "output": "商品注文後の在庫数　証明済み\n  12行目　証明済み　注文後の在庫数 は 0以上\n  13行目　証明済み　決済成功 かつ 注文数 は 1以上 かつ 注文数 は 在庫数 以下ならば、注文後の在庫数 + 注文数 = 在庫数\n  14行目　証明済み　否定 決済成功ならば、注文後の在庫数 = 在庫数\n  15行目　証明済み　注文数 は 0以下ならば、注文後の在庫数 = 在庫数\n  16行目　証明済み　注文数 は 在庫数 より大きいならば、注文後の在庫数 = 在庫数"
  },
  "generated": {
    "files": [
      "examples/guide/cold.j2l"
    ],
    "command": "bin/j2l html examples/guide/cold.j2l > bin/cold.html",
    "status": 0,
    "output": "example\n    (x0 : Int) (_f0 : x0 = 0 ∨ x0 = 1)\n    (x1 : Int) (_f1 : x1 = 0 ∨ x1 = 1) :\n    ((x1 = 1) → ((if ((x0 = 1) ∧ (¬ (x1 = 1))) then (1 : Int) else (0 : Int)) = (0 : Int))) := by\n  omega",
    "label": "HTMLレポート内のLean検証式"
  },
  "hand": {
    "files": [
      "examples/guide/Delivery.lean"
    ],
    "command": "lake env lean examples/guide/Delivery.lean",
    "status": 0,
    "output": "false\ntrue\n'safe' depends on axioms: [propext]"
  },
  "receipts": {
    "files": [
      "examples/guide/Receipts.lean"
    ],
    "command": "lake env lean examples/guide/Receipts.lean",
    "status": 0,
    "output": "true\nfalse\nfalse\nfalse\nJ2l.Story.checkRun_iff (b a : Evidence) : checkRun b a = true ↔ Safe b ∧ Completed b a\n'J2l.Story.checkRun_iff' depends on axioms: [propext, Classical.choice, Quot.sound]"
  },
  "meaning": {
    "files": [
      "examples/guide/Meaning.lean"
    ],
    "command": "lake env lean examples/guide/Meaning.lean",
    "status": 0,
    "output": "J2l.Node.eval_iff (xs : J2l.Env) (p : J2l.Node J2l.Kind.boolean) : J2l.Node.eval xs p = true ↔ J2l.Node.holds xs p\n'J2l.Node.eval_iff' depends on axioms: [propext, Classical.choice, Quot.sound]"
  },
  "path": {
    "files": [
      "examples/purchase-story/PurchaseStory.lean",
      "examples/guide/path.lean.txt"
    ],
    "command": "cat examples/purchase-story/PurchaseStory.lean examples/guide/path.lean.txt | lake env lean --stdin",
    "status": 0,
    "output": "[\"A\"]\n[\"B\", \"A\"]\nnone\nPurchaseStory.stable_works (k : String) : Holds (journey id correctDisplay k)\nPurchaseStory.fresh_fails (k : String) (fresh : String → String) (changed : fresh k ≠ k) :\n  ¬Holds (journey fresh correctDisplay k)\nPurchaseStory.no_display_fails (k : String) : ¬Holds (journey id (fun x => none) k)\nPurchaseStory.Decision.no_blind_choice : ¬∃ a, ∀ (already : Bool), Decision.count already a = 1\n'PurchaseStory.decomposition' depends on axioms: [propext, Classical.choice, Quot.sound]"
  },
  "moves": {
    "files": [
      "examples/guide/washer.j2l"
    ],
    "command": "bin/j2l explore examples/guide/washer.j2l",
    "status": 0,
    "output": "[{\"state\":[\"0\",\"1\"],\"steps\":[\"回す\"]},{\"state\":[\"1\",\"0\"],\"steps\":[\"ふたを開ける\"]},{\"state\":[\"0\",\"0\"],\"steps\":[\"回す\",\"止める\"]},{\"state\":[\"0\",\"0\"],\"steps\":[\"ふたを開ける\",\"ふたを閉める\"]}]"
  },
  "forever": {
    "files": [
      "examples/guide/washer.j2l"
    ],
    "command": "bin/j2l induct examples/guide/washer.j2l",
    "status": 0,
    "output": "洗濯機のふた　不変条件・事後条件を証明済み\n初期状態から各操作の前提に従って進む、すべての有限な操作列が対象です。\n各操作を実行できる状態に到達するかは確認していません。"
  },
  "quint": {
    "files": [
      "examples/guide/elevator.j2l"
    ],
    "command": "bin/j2l quint examples/guide/elevator.j2l",
    "status": 0,
    "output": "module j2l {\n  var v0: int\n  var v1: int\n  var postOk: bool\n  var tick: bool\n  action init = all {\n    v0' = 0,\n    v1' = 0,\n    postOk' = true,\n    tick' = false\n  }\n  action move0 = all {\n    ((v0 == (0))),\n    v0' = (1),\n    v1' = (0),\n    postOk' = true,\n    tick' = not(tick)\n  }\n  action move1 = all {\n    (((v0 == (1)) and (v1 == (0)))),\n    v0' = v0,\n    v1' = (1),\n    postOk' = true,\n    tick' = not(tick)\n  }\n  action move2 = all {\n    ((v0 == (1))),\n    v0' = (0),\n    v1' = v1,\n    postOk' = (((0) == (0))),\n    tick' = not(tick)\n  }\n  action stopped = all {\n    not(((v0 == (0))) or (((v0 == (1)) and (v1 == (0)))) or ((v0 == (1)))),\n    v0' = v0,\n    v1' = v1,\n    postOk' = postOk,\n    tick' = not(tick)\n  }\n  action step = any { move0, move1, move2, stopped }\n  val safe = (postOk and ((v0 == (0)) or (v0 == (1))))\n  temporal progress = weakFair(step, tick) implies (always(eventually((v0 == (0)))))\n}"
  },
  "mutate": {
    "files": [
      "examples/guide/stock.j2l"
    ],
    "command": "bin/j2l mutate examples/guide/stock.j2l",
    "status": 0,
    "output": "仕様「アイスの購入」　元の保証 証明済み\n操作　購入後の在庫数 = 在庫数 - 注文数\n  検出　購入後の在庫数 = (0 : Int)　保証 15行目　在庫数=2個、注文数=1個　元 1 → 変異 0\n  検出　購入後の在庫数 = (在庫数 + 注文数)　保証 15行目　在庫数=1個、注文数=1個　元 0 → 変異 2\n  検出　購入後の在庫数 = 在庫数　保証 15行目　在庫数=1個、注文数=1個　元 0 → 変異 1\n  検出　購入後の在庫数 = 注文数　保証 15行目　在庫数=1個、注文数=1個　元 0 → 変異 1\n  検出　購入後の在庫数 = ((0 : Int) - 注文数)　保証 14行目　在庫数=1個、注文数=1個　元 0 → 変異 -1\n  検出　購入後の在庫数 = (注文数 - 注文数)　保証 15行目　在庫数=2個、注文数=1個　元 1 → 変異 0\n  検出　購入後の在庫数 = (在庫数 - (0 : Int))　保証 15行目　在庫数=1個、注文数=1個　元 0 → 変異 1\n  検出　購入後の在庫数 = (在庫数 - 在庫数)　保証 15行目　在庫数=2個、注文数=1個　元 1 → 変異 0\n変異 8件　検出 8　未検出 0　同値 0　未判定 0\nミューテーションスコア 100.0%（8/8）"
  },
  "delivery-cases": {
    "files": [
      "examples/guide/delivery.j2l"
    ],
    "command": "bin/j2l cases examples/guide/delivery.j2l 置き配にする 2",
    "status": 0,
    "output": "{\"action\":\"置き配にする\",\"cases\":[{\"args\":[\"0\",\"0\"],\"expected\":\"0\"},{\"args\":[\"0\",\"1\"],\"expected\":\"0\"},{\"args\":[\"1\",\"0\"],\"expected\":\"1\"},{\"args\":[\"1\",\"1\"],\"expected\":\"0\"}],\"inputs\":[{\"kind\":\"bool\",\"name\":\"置き配を希望している\",\"unit\":\"\"},{\"kind\":\"bool\",\"name\":\"冷凍品がある\",\"unit\":\"\"}],\"spec\":\"冷凍品の置き配\",\"version\":1}"
  },
  "deny-cases": {
    "files": [
      "examples/guide/deny.j2l"
    ],
    "command": "bin/j2l cases examples/guide/deny.j2l 置き配にする 2",
    "status": 0,
    "output": "{\"action\":\"置き配にする\",\"cases\":[{\"args\":[\"0\",\"0\"],\"expected\":\"0\"},{\"args\":[\"0\",\"1\"],\"expected\":\"0\"},{\"args\":[\"1\",\"0\"],\"expected\":\"0\"},{\"args\":[\"1\",\"1\"],\"expected\":\"0\"}],\"inputs\":[{\"kind\":\"bool\",\"name\":\"置き配を希望している\",\"unit\":\"\"},{\"kind\":\"bool\",\"name\":\"冷凍品がある\",\"unit\":\"\"}],\"spec\":\"冷凍品の置き配\",\"version\":1}"
  },
  "compare": {
    "files": [
      "examples/guide/compare.mjs",
      "examples/guide/deny.j2l"
    ],
    "command": "node examples/guide/compare.mjs",
    "status": 1,
    "output": "仕様 0 実装 0 店の約束 1\n仕様と実装の一致 true\n店の約束との一致 false"
  },
  "goal": {
    "files": [
      "examples/guide/goal.txt"
    ],
    "command": "cat examples/guide/goal.txt | bash scripts/independent.sh story",
    "status": 0,
    "output": "Issueから利用者の目的、開始条件、本人が確認できる完了条件を抽出してください。要件の原文と仮定は区別し、実装方法によって上位の目的を弱めないでください。\n目的を下位の保証に分け、各保証がすべて成立しても目的を達成できない履歴を探してください。正常時、確定前と確定後の中断、再開、再試行を検討し、子の保証から親の保証を証明するために必要な仮定を列挙してください。\n各経路で利用者が選べる操作、画面で分かる結果、保存先から独立に集める事実、記録がなければ未確認とする項目を示してください。テストだけが読める情報を利用者の操作に使わないでください。\n「一度だけ確定し、再開後にその結果を確認できる」に該当する場合は「ユーザーストーリー「題名」」「保証 一度だけ確定し、再開後にその結果を確認できる」「経路「名前」」の各行で検査案を書いてください。この保証で表せない要求と未検証の条件も残してください。\n\n他の担当者の出力や既存ファイルを参照せず、以下の業務要件だけを使ってください。曖昧な条件は推測せず質問してください。\n\nアイスを一つ注文したい。送信直後に通信が切れても、二重注文にならず、確定した注文番号を本人が確認できるようにしたい。"
  },
  "runs": {
    "files": [
      "examples/guide/orders.j2l",
      "examples/guide/runs.json"
    ],
    "command": "bin/j2l story examples/guide/orders.j2l examples/guide/runs.json",
    "status": 0,
    "output": "{\"missing\":[],\"observed\":4,\"required\":4,\"results\":[{\"completed\":true,\"path\":\"通常購入\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定前の中断後に画面を開き直す\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定後の応答喪失から画面を開き直す\",\"safe\":true,\"status\":\"実行確認\"}],\"status\":\"実行確認\",\"story\":\"通信が切れてもアイスを一つだけ注文できる\"}"
  },
  "swap": {
    "files": [
      "examples/guide/orders.j2l",
      "examples/guide/swap.json"
    ],
    "command": "bin/j2l story examples/guide/orders.j2l examples/guide/swap.json",
    "status": 1,
    "output": "{\"missing\":[],\"observed\":4,\"required\":4,\"results\":[{\"completed\":true,\"path\":\"通常購入\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定前の中断後に画面を開き直す\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":false,\"path\":\"確定後の応答喪失から画面を開き直す\",\"safe\":true,\"status\":\"違反\"}],\"status\":\"違反\",\"story\":\"通信が切れてもアイスを一つだけ注文できる\"}"
  },
  "duplicate": {
    "files": [
      "examples/guide/orders.j2l",
      "examples/guide/duplicate.json"
    ],
    "command": "bin/j2l story examples/guide/orders.j2l examples/guide/duplicate.json",
    "status": 1,
    "output": "{\"missing\":[],\"observed\":4,\"required\":4,\"results\":[{\"completed\":true,\"path\":\"通常購入\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定前の中断後に画面を開き直す\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":false,\"path\":\"確定後の応答喪失から画面を開き直す\",\"safe\":true,\"status\":\"違反\"}],\"status\":\"違反\",\"story\":\"通信が切れてもアイスを一つだけ注文できる\"}"
  },
  "missing": {
    "files": [
      "examples/guide/orders.j2l",
      "examples/guide/missing.json"
    ],
    "command": "bin/j2l story examples/guide/orders.j2l examples/guide/missing.json",
    "status": 2,
    "output": "{\"missing\":[\"確定後の応答喪失から画面を開き直す\"],\"observed\":3,\"required\":4,\"results\":[{\"completed\":true,\"path\":\"通常購入\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定前の中断後に画面を開き直す\",\"safe\":true,\"status\":\"実行確認\"},{\"completed\":true,\"path\":\"確定後の応答喪失から同じ画面で再送する\",\"safe\":true,\"status\":\"実行確認\"}],\"status\":\"未確認\",\"story\":\"通信が切れてもアイスを一つだけ注文できる\"}"
  },
  "safe": {
    "files": [
      "examples/guide/safe.json"
    ],
    "command": "bin/j2l audit std:response --events examples/guide/safe.json",
    "status": 0,
    "output": "実行確認　配達状況の共有　出力.閲覧範囲（1件目）\n対象 1　対応付け 1　全条件を確認 1　違反 0　未確認 0"
  },
  "leak": {
    "files": [
      "examples/guide/leak.json"
    ],
    "command": "bin/j2l audit std:response --events examples/guide/leak.json",
    "status": 1,
    "output": "違反　配達状況の共有　出力.閲覧範囲（1件目）\n  保証 すべて(返却項目, 項目, 含む(許可項目, 項目)) (std:security/output:7)\n対象 1　対応付け 1　全条件を確認 0　違反 1　未確認 0"
  },
  "lacking": {
    "files": [
      "examples/guide/lacking.json"
    ],
    "command": "bin/j2l audit std:response --events examples/guide/lacking.json",
    "status": 1,
    "output": "未確認　配達状況の共有　出力.閲覧範囲（1件目）　未確定・欠落・型不一致 返却項目(集合[文字列])\n対象 1　対応付け 1　全条件を確認 0　違反 0　未確認 1"
  },
  "private": {
    "files": [
      "examples/guide/private.json"
    ],
    "command": "bin/j2l audit std:privacy --events examples/guide/private.json",
    "status": 1,
    "output": "違反　配達状況の共有　Web.機密情報（1件目）\n  保証 変更前 == 変更後 (std:stdlib/base:26)\n対象 1　対応付け 1　全条件を確認 0　違反 1　未確認 0"
  },
  "cancel": {
    "files": [
      "examples/guide/cancel.json"
    ],
    "command": "bin/j2l audit std:atomicity --events examples/guide/cancel.json",
    "status": 1,
    "output": "違反　キャンセル　DB.一括更新（1件目）\n  保証 変更後 == 選択(成功, 期待値, 変更前) (std:database/transaction:9)\n対象 1　対応付け 1　全条件を確認 0　違反 1　未確認 0"
  },
  "refund": {
    "files": [
      "examples/guide/refund.json"
    ],
    "command": "bin/j2l audit std:refund --events examples/guide/refund.json",
    "status": 1,
    "output": "違反　キャンセル　取引.返金上限（1件目）\n  保証 今回の返金額 <= 入金額 - 返金済み (std:commerce/settlement:15)\n対象 1　対応付け 1　全条件を確認 0　違反 1　未確認 0"
  },
  "duty": {
    "files": [
      "examples/guide/duty.j2l",
      "examples/guide/duty.json"
    ],
    "command": "bin/j2l refine examples/guide/duty.j2l examples/guide/duty.json",
    "status": 0,
    "output": "{\"counters\":1,\"initialStates\":[\"a\"],\"states\":2,\"status\":\"条件付きで証明済み\",\"transitions\":2}"
  },
  "duty-wrong": {
    "files": [
      "examples/guide/duty.j2l",
      "examples/guide/duty-wrong.json"
    ],
    "command": "bin/j2l refine examples/guide/duty.j2l examples/guide/duty-wrong.json",
    "status": 1,
    "output": "{\"actual\":3,\"expected\":2,\"field\":\"交代回数\",\"from\":\"b\",\"operation\":\"交代する\",\"status\":\"不一致\",\"steps\":[\"交代する\",\"交代する\"]}"
  },
  "partial": {
    "files": [
      "examples/guide/partial.json",
      "examples/guide/checkout.go",
      "examples/商品購入.j2l"
    ],
    "command": "bin/j2l coverage examples/guide/partial.json",
    "status": 0,
    "output": "paid　COVERED　決済済みで購入可能なら注文数だけ在庫が減る　\nモデル対応率 100.0%（1/1）　保証対応率 100.0%（1/1）"
  },
  "links": {
    "files": [
      "examples/guide/links.json",
      "examples/guide/checkout.go",
      "examples/商品購入.j2l"
    ],
    "command": "bin/j2l coverage examples/guide/links.json",
    "status": 1,
    "output": "paid　COVERED　決済済みで購入可能なら注文数だけ在庫が減る　\nretry　MISSING　同じ注文の再送で在庫を二度減らさない　\nモデル対応率 50.0%（1/2）　保証対応率 50.0%（1/2）"
  }
};
