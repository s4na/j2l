import Japanese2Lean.Story
open J2l.Story

/-
チケットを一度だけ購入し、中断後にも結果を確認できるか

共通の保証 Holds を、注文IDを使う方式で検証する。

対象は利用者が始めた1回の購入で、希望枚数は1枚とする。ほかの購入は含まない。
在庫に余裕があり、決済拒否、取り消し、同時処理は起きない。
任意の有限回の中断後、本人が「この購入を続ける」を選び、最後の通信は成功する。
実装やDBの動作、利用者の操作、画面の記録がこの前提に従うかは別に検証する。
-/
namespace PurchaseStory

/- 1. 利用者の目的を定義する。注文の保存方式や通信の識別子は指定しない。 -/

inductive Interruption where
  | lostBefore  -- 確定する前に要求が失われた
  | lostAfter   -- 確定したが応答が届かなかった
  | reopen      -- 画面を開き直した
  deriving Repr

abbrev History := List Interruption

/- 2. 一つの実現方式を定義する。要求IDを注文番号として使う。
   再開時に必ず送信する方式を対象とする。注文を照会してから再開する方式は対象外。 -/

structure State where
  key : String
  rows : List String
  deriving Repr

/-- 同じIDの注文がすでにあれば、追加しない。 -/
def commit (s : State) : List String :=
  if s.key ∈ s.rows then s.rows else s.key :: s.rows

/-- 再読込時にIDをどう復元するかを restore として外から渡す。 -/
def step (restore : String → String) (s : State) : Interruption → State
  | .lostBefore => s
  | .lostAfter => { s with rows := commit s }
  | .reopen => { s with key := restore s.key }

def run (restore : String → String) (k : String) (h : History) : State :=
  h.foldl (step restore) ⟨k, []⟩

def pending (s : State) : Evidence := ⟨s.rows, none⟩
abbrev Display := State → Option String

def resume (display : Display) (s : State) : Evidence :=
  ⟨commit s, display { s with rows := commit s }⟩

def correctDisplay : Display := fun s => some s.key

def journey (restore : String → String) (display : Display) (k : String) : Journey History where
  interrupted h := pending (run restore k h)
  resumed h := resume display (run restore k h)

/- 3. 下位の保証をつなぐ。DBの重複防止だけで十分かも調べる。 -/

/-- DBではそれぞれのIDに対して注文が高々1件だけ確定する。 -/
def OncePerKey (s : State) : Prop := s.rows.Nodup

/-- この購入で確定済みの注文があれば、再開時にもそのIDが使われる。 -/
def SamePurchase (s : State) : Prop := ∀ i ∈ s.rows, i = s.key

/-- 確定後に表示される注文番号が、再開した購入の番号と一致する。 -/
def ShowsReceipt (display : Display) (s : State) : Prop :=
  display { s with rows := commit s } = some s.key

theorem commit_unique (s : State) (u : OncePerKey s) : (commit s).Nodup := by
  unfold commit
  split
  · exact u
  · exact List.nodup_cons.mpr ⟨by assumption, u⟩

private theorem invariant (restore : String → String) (P : State → Prop)
    (preserved : ∀ s e, P s → P (step restore s e)) (h : History) (s : State)
    (start : P s) : P (h.foldl (step restore) s) := by
  induction h generalizing s with
  | nil => exact start
  | cons a t ih => exact ih _ (preserved _ a start)

/-- 画面がIDを失う方式でも、IDごとの重複防止は成り立つ。 -/
theorem always_unique (restore : String → String) (k : String) (h : History) :
    OncePerKey (run restore k h) ∧ (commit (run restore k h)).Nodup := by
  suffices u : OncePerKey (run restore k h) from ⟨u, commit_unique _ u⟩
  apply invariant restore OncePerKey _ h
  · simp [OncePerKey]
  · intro s e u
    cases e with
    | lostBefore => exact u
    | lostAfter => exact commit_unique _ u
    | reopen => exact u

theorem local_iff (display : Display) (s : State) :
    (Safe (pending s) ∧ Completed (pending s) (resume display s)) ↔
    (OncePerKey s ∧ SamePurchase s ∧ ShowsReceipt display s) := by
  rcases s with ⟨k, rows⟩
  match rows with
  | [] => simp [Safe, pending, Completed, resume, commit, OncePerKey, ShowsReceipt, SamePurchase]
  | [x] =>
    by_cases hx : x = k
    · subst x
      simp [Safe, pending, Completed, resume, commit, OncePerKey, ShowsReceipt, SamePurchase]
    · simp [Safe, pending, Completed, resume, commit, OncePerKey, ShowsReceipt, SamePurchase, hx, Ne.symm hx]
  | x :: y :: rest =>
    simp only [Safe, pending, List.length_cons, OncePerKey, ShowsReceipt, SamePurchase]
    constructor
    · intro bad
      have := bad.1.1
      omega
    · rintro ⟨nd, same, _⟩
      have ex := same x (by simp)
      have ey := same y (by simp)
      exact False.elim ((List.nodup_cons.mp nd).1 (by simp [ex, ey]))

/-- この方式では、三つの保証がそろうことがストーリー成立の必要十分条件。 -/
theorem decomposition (restore : String → String) (display : Display) (k : String) :
    Holds (journey restore display k) ↔
      ∀ h, OncePerKey (run restore k h) ∧ SamePurchase (run restore k h) ∧
        ShowsReceipt display (run restore k h) :=
  forall_congr' fun _ => local_iff display _

/-- 画面が要求IDを示す場合に、再読込時のIDの復元について必要十分条件を特定する。 -/
theorem story_iff_restore (restore : String → String) (k : String) :
    Holds (journey restore correctDisplay k) ↔ restore k = k := by
  rw [decomposition]
  constructor
  · intro ok
    have same := (ok [.lostAfter, .reopen]).2.1
    exact (same k (by simp [run, step, commit])).symm
  · intro keep h
    refine ⟨(always_unique restore k h).1, ?_, rfl⟩
    suffices stable : (run restore k h).key = k ∧ SamePurchase (run restore k h)
        from stable.2
    apply invariant restore (fun s => s.key = k ∧ SamePurchase s) _ h
    · simp [SamePurchase]
    · rintro s e ⟨key, same⟩
      cases e with
      | lostBefore => exact ⟨key, same⟩
      | lostAfter =>
        refine ⟨key, ?_⟩
        simp only [SamePurchase, step, commit]
        split
        · exact same
        · intro i hi
          rcases List.mem_cons.mp hi with eq | old
          · exact eq
          · exact same i old
      | reopen =>
        simp [SamePurchase, step, key, keep] at same ⊢
        exact same

theorem stable_works (k : String) : Holds (journey id correctDisplay k) :=
  (story_iff_restore id k).mpr rfl

/-- 毎回新しいIDを使うと、各IDの一意性が保たれていても目的を達成できない。 -/
theorem fresh_fails (k : String) (fresh : String → String) (changed : fresh k ≠ k) :
    ¬ Holds (journey fresh correctDisplay k) := by
  rw [story_iff_restore]
  exact changed

def examplePath : History := [.lostAfter, .reopen]

#guard ((journey id correctDisplay "7").resumed examplePath).committed == ["7"]
#guard ((journey (fun _ => "8") correctDisplay "7").resumed examplePath).committed == ["8", "7"]

/-- IDを維持しても、確定した注文を示さない画面では目的を達成できない。 -/
theorem no_display_fails (k : String) : ¬ Holds (journey id (fun _ => none) k) := by
  intro ok
  have wrong := ((decomposition _ _ _).mp ok []).2.2
  simp [ShowsReceipt] at wrong

/- 4. 利用者に見える情報だけで判断できるか。
   ここでは「確定済みか未確定かを本人は区別できない」二つの状況を想定する。
   同じ購入を安全に再送する機能も、追加照会もなく、新規購入か中止の二択とする。
   一度だけ確定するという件数の条件だけでも、両方に通用する選択は存在しない。 -/
namespace Decision

inductive Action where
  | stop
  | buyNew

def count (already : Bool) (a : Action) : Nat :=
  (if already then 1 else 0) + (match a with | .stop => 0 | .buyNew => 1)

theorem each_state_has_an_answer : ∀ already, ∃ a, count already a = 1 := by
  intro already
  cases already
  · exact ⟨.buyNew, rfl⟩
  · exact ⟨.stop, rfl⟩

/-- どちらの状況でも同じ画面しか見えない場合の、選択方法の限界。 -/
theorem no_blind_choice : ¬ ∃ a, ∀ already, count already a = 1 := by
  rintro ⟨a, works⟩
  cases a with
  | stop => have := works false; contradiction
  | buyNew => have := works true; contradiction

end Decision

end PurchaseStory
