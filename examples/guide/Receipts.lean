import Japanese2Lean.Story
open J2l.Story

def before : Evidence := ⟨["A"], none⟩

#eval checkRun before ⟨["A"], some "A"⟩
#eval checkRun before ⟨["B"], some "B"⟩
#eval checkRun before ⟨["A", "B"], some "B"⟩
#eval checkRun before ⟨["A"], none⟩
#check checkRun_iff
#print axioms checkRun_iff
