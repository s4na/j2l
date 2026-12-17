structure Order where
  wantsDrop : Bool
  frozen : Bool

def leaveAtDoor (order : Order) : Bool :=
  order.wantsDrop && !order.frozen

def KeepsCold (order : Order) : Prop :=
  order.frozen = true → leaveAtDoor order = false

#eval leaveAtDoor ⟨true, true⟩
#eval leaveAtDoor ⟨true, false⟩

theorem safe (order : Order) : KeepsCold order := by
  intro frozen
  simp [leaveAtDoor, frozen]

#print axioms safe
