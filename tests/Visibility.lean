import Lean.Data.Json
import Lean.Elab.Command
import Lean.Util.CollectAxioms

/- 架空のカード API。利用者の所属と役割は認証後に確定していると仮定する。 -/
namespace CardExample
open Lean (Json toJson)

structure Viewer where
  id : Nat
  team : Nat
  active : Bool
  admin : Bool

structure Card where
  id : Nat
  team : Nat
  author : Nat
  sharedWith : List Nat
  title : String
  internalNote : String

structure Reply where
  status : Nat
  body : Json

-- 仕様。カードを読める人のうち、メモを読めるのは管理者だけ。
def MaySeeNote (v : Viewer) (c : Card) : Prop :=
  v.active = true ∧ v.team = c.team ∧ v.admin = true

-- 認可と JSON の組み立てを別々に実装する。
def canRead (v : Viewer) (c : Card) : Bool :=
  v.active && v.team == c.team &&
    (v.admin || v.id == c.author || c.sharedWith.contains v.id)

def render (v : Viewer) (c : Card) : Json :=
  let fields := [("id", toJson c.id), ("title", toJson c.title)]
  if v.admin then
    Json.mkObj (("internal_note", toJson c.internalNote) :: fields)
  else
    Json.mkObj fields

def showCard (v : Viewer) (c : Card) : Reply :=
  if canRead v c then ⟨200, render v c⟩ else ⟨403, Json.mkObj []⟩

def note (reply : Reply) : Option Json :=
  (reply.body.getObjVal? "internal_note").toOption

-- ① 許可された人には実際のメモを返す。全員に何も返さない実装は通らない。
theorem admin_gets_note (v : Viewer) (c : Card) (h : MaySeeNote v c) :
    (showCard v c).status = 200 ∧
    note (showCard v c) = some (.str c.internalNote) := by
  obtain ⟨active, team, admin⟩ := h
  simp [showCard, canRead, render, active, team, admin]
  rfl

-- ② それ以外の人には、キー自体を返さない。
theorem note_absent (v : Viewer) (c : Card) (h : ¬ MaySeeNote v c) :
    note (showCard v c) = none := by
  unfold showCard
  split
  · next allowed =>
      have member : v.admin = false := by
        simp only [canRead, Bool.and_eq_true, beq_iff_eq] at allowed
        exact Bool.eq_false_iff.mpr fun admin => h ⟨allowed.1.1, allowed.1.2, admin⟩
      simp only [render, member, Bool.false_eq_true, ↓reduceIte]
      rfl
  · rfl

-- ③ メモだけを任意の別の文に変えても、権限のない人には同じ応答が返る。
--    タイトルにメモを転記する変更は②を満たすが、この性質を破る。
theorem note_noninterference (v : Viewer) (c : Card) (other : String)
    (h : ¬ MaySeeNote v c) :
    showCard v { c with internalNote := other } = showCard v c := by
  by_cases admin : v.admin = true
  · have denied : canRead v c = false := by
      apply Bool.eq_false_iff.mpr
      intro allowed
      simp only [canRead, Bool.and_eq_true, beq_iff_eq] at allowed
      exact h ⟨allowed.1.1, allowed.1.2, admin⟩
    have same : canRead v { c with internalNote := other } = canRead v c := rfl
    simp [showCard, same, denied]
  · simp [showCard, canRead, render, admin]

-- 共有相手への応答が常に 403 になっても②③は通るため、閲覧の成功も確かめる。
theorem reads_card (v : Viewer) (c : Card) :
    (showCard v c).status = 200 ↔
    v.active = true ∧ v.team = c.team ∧
      (v.admin = true ∨ v.id = c.author ∨ v.id ∈ c.sharedWith) := by
  simp [showCard, canRead, and_assoc, or_assoc]
  split <;> simp_all

def card : Card := ⟨7, 1, 12, [11], "会議の準備", "確認中"⟩
def admin : Viewer := ⟨10, 1, true, true⟩
def member : Viewer := ⟨11, 1, true, false⟩

-- 間違った実装の例。許可された項目の値に、管理用メモまで入れてしまう。
def wrongTitle (v : Viewer) (c : Card) : Reply :=
  showCard v { c with title := c.title ++ c.internalNote }

theorem title_counterexample :
    ¬ MaySeeNote member card ∧ note (wrongTitle member card) = none ∧
    wrongTitle member { card with internalNote := "完了" } ≠ wrongTitle member card := by
  refine ⟨by simp [MaySeeNote, member], rfl, ?_⟩
  intro same
  have eq := congrArg (fun r => (r.body.getObjVal? "title").toOption) same
  change some (Json.str "会議の準備完了") = some (Json.str "会議の準備確認中") at eq
  exact (by decide : "会議の準備完了" ≠ "会議の準備確認中") (Json.str.inj (Option.some.inj eq))

run_cmd do
  for thm in [``admin_gets_note, ``note_absent, ``note_noninterference, ``reads_card, ``title_counterexample] do
    for ax in ← Lean.collectAxioms thm do
      unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
        throwError "unexpected axiom in {thm}: {ax}"

end CardExample

open Lean (Json toJson)
open CardExample

-- HTTP の例にある2件のステータスと本文を、上で証明した関数の結果と照合する。
-- wrongTitle でも同じ契約を試せるよう、指定された場合だけ別の記録を出力する。
def main (args : List String) : IO Unit := do
  let (path, change) ← match args with
    | [path] => pure (path, false)
    | [path, "--wrong-title"] => pure (path, true)
    | _ => throw (IO.userError "trace.json [--wrong-title]")
  let trace ← IO.ofExcept (Json.parse (← IO.FS.readFile path))
  let rows ← IO.ofExcept ((trace.getObjVal? "exchanges").bind Json.getArr?)
  unless rows.size == 2 do throw (IO.userError "管理者と一般利用者の2件が必要です")
  let mut result := #[]
  for row in rows do
    let request ← IO.ofExcept (row.getObjVal? "request")
    let actor ← IO.ofExcept ((request.getObjVal? "actor").bind Json.getNat?)
    let viewer ← if actor == admin.id then pure admin else if actor == member.id then pure member
      else throw (IO.userError "例にない利用者です")
    let response ← IO.ofExcept (row.getObjVal? "response")
    let expected := showCard viewer card
    let status ← IO.ofExcept (response.getObjVal? "status")
    let body ← IO.ofExcept (response.getObjVal? "body")
    unless status == toJson expected.status && body == Json.mkObj [("json", expected.body)] do
      throw (IO.userError "記録が showCard の返り値と一致しません")
    if change then
      let wrong := wrongTitle viewer card
      let changed := response.setObjVal! "status" (toJson wrong.status)
      let changed := changed.setObjVal! "body" (Json.mkObj [("json", wrong.body)])
      result := result.push (row.setObjVal! "response" changed)
    else
      IO.println s!"利用者 {actor}  {status.compress}  {expected.body.compress}"
  if change then
    IO.println (trace.setObjVal! "exchanges" (.arr result)).compress
