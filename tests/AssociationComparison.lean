import Japanese2Lean.AssociationTable
import Lean.Elab.Command
import Lean.Util.CollectAxioms

open Jpl.Association

run_cmd do
  for thm in [``pred_correct, ``step_correct, ``step_frame, ``action_correct, ``table_correct] do
    for ax in ← Lean.collectAxioms thm do
      unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
        throwError "unexpected axiom in {thm}: {ax}"

-- An independent miniature example: inspect a destroyed target, then
-- inspect the same relationship again after clearing the association cache.
private def probe : Cmd :=
  .branch (.present "entry") (.emit "present") (.emit "absent")

private def removeAndInspect : Cmd :=
  .seq (.destroy "entry") (.seq probe (.seq .reload probe))

private def program : Program where
  fields := [.present "entry"]
  counters := [some "present", some "absent", none]
  actions := [⟨"remove", removeAndInspect, false⟩,
              ⟨"cancel", removeAndInspect, true⟩,
              ⟨"restore", .create "entry", false⟩]

private def full : Control := ⟨"full", ["entry"], [true]⟩
private def emptyState : Control := ⟨"empty", [], [false]⟩

private def sample : Table where
  states := [full, emptyState]
  rows := [⟨"full", "remove", "empty", [1, 1, 2]⟩,
           ⟨"empty", "remove", "empty", [0, 2, 2]⟩,
           ⟨"full", "cancel", "full", [0, 0, 0]⟩,
           ⟨"empty", "cancel", "empty", [0, 0, 0]⟩,
           ⟨"full", "restore", "full", [0, 0, 0]⟩,
           ⟨"empty", "restore", "full", [0, 0, 0]⟩]

example : (request removeAndInspect full.db false ["old"]).2 = ["old", "present", "absent"] := by decide
example : (request removeAndInspect full.db true ["old"]).2 = ["old"] := by decide
example : (request removeAndInspect full.db true []).1 "entry" = true := by decide
example : (request (.seq (.create "entry") probe) emptyState.db false []).2 = ["present"] := by decide

private theorem accepted : checkTable program sample = true := by decide

example (past : List String) (ops : List Action) (h : ∀ a ∈ ops, a ∈ program.actions) :
    play sample full (counts program past) (ops.map (·.label)) =
      some (execute program full.db past ops) :=
  table_correct accepted (by simp [sample]) past ops h

private def replaceFirst (row : Row) : Table := {sample with rows := row :: sample.rows.tail}

-- Mistaking destroy for reload changes an event even though the DB agrees.
example : checkTable program (replaceFirst ⟨"full", "remove", "empty", [0, 2, 2]⟩) = false := by decide
example : checkTable program (replaceFirst ⟨"full", "remove", "full", [1, 1, 2]⟩) = false := by decide
example : checkTable program {sample with rows := sample.rows.tail} = false := by decide
example : checkTable program {sample with rows := sample.rows ++ sample.rows} = false := by decide
example : checkTable program (replaceFirst ⟨"full", "remove", "missing", [1, 1, 2]⟩) = false := by decide
example : checkTable program (replaceFirst ⟨"full", "remove", "empty", [1, 1]⟩) = false := by decide
