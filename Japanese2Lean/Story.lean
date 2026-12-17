namespace J2l.Story

/-- 利用者が始めた一つの手続きで確定した結果のIDと、画面で確認できるID。 -/
structure Evidence where
  committed : List String
  shown : Option String
  deriving Repr

structure Journey (History : Type) where
  interrupted : History → Evidence
  resumed : History → Evidence

def Safe (e : Evidence) : Prop :=
  e.committed.length ≤ 1 ∧ ∀ i, e.shown = some i → e.committed = [i]

def Completed (before after : Evidence) : Prop :=
  ∃ i, after.shown = some i ∧ after.committed = [i] ∧
    (before.committed = [] ∨ before.committed = [i])

/-- すべての途中経過で重複せず、再開後に確定した同じ結果を本人が確認できる。 -/
def Holds {History : Type} (j : Journey History) : Prop :=
  ∀ h, Safe (j.interrupted h) ∧ Completed (j.interrupted h) (j.resumed h)

def checkPending (b : Evidence) : Bool :=
  decide (b.committed.length ≤ 1) &&
    match b.shown with
    | none => true
    | some n => b.committed == [n]

def checkCompletion (b a : Evidence) : Bool :=
  match a.shown with
  | none => false
  | some n => a.committed == [n] && (b.committed == [] || b.committed == [n])

def checkRun (b a : Evidence) : Bool := checkPending b && checkCompletion b a

theorem checkRun_iff (b a : Evidence) :
    checkRun b a = true ↔ Safe b ∧ Completed b a := by
  have safe : checkPending b = true ↔ Safe b := by
    cases hx : b.shown <;> simp [checkPending, Safe, hx]
  have done : checkCompletion b a = true ↔ Completed b a := by
    cases hx : a.shown <;> simp [checkCompletion, Completed, hx]
  simp only [checkRun, Bool.and_eq_true, safe, done]

/-- 量化の範囲が違う。一つの記録で合格しても、すべての履歴での合格にはならない。 -/
theorem all_histories_iff {History : Type} (j : Journey History) :
    (∀ h, checkRun (j.interrupted h) (j.resumed h) = true) ↔ Holds j :=
  forall_congr' fun _ => checkRun_iff _ _

end J2l.Story
