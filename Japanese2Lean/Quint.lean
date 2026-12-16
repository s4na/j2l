import Japanese2Lean.Machine

namespace Jpl.Machine

-- Keep user text out of the generated program. Indices follow declaration order.
private def opSymbol : Op → String
  | .ge => ">="
  | .le => "<="
  | .gt => ">"
  | .lt => "<"
  | .eq => "=="
  | .ne => "!="

private def render {k : Kind} (env : Nat → String) : Node k → String
  | .lit n => s!"({n})"
  | .input i => env i
  | .flag i => s!"({env i} == 1)"
  | .add a b => s!"({render env a} + {render env b})"
  | .sub a b => s!"({render env a} - {render env b})"
  | .cmp op a b => s!"({render env a} {opSymbol op} {render env b})"
  | .both a b => s!"({render env a} and {render env b})"
  | .either a b => s!"({render env a} or {render env b})"
  | .implies a b => s!"({render env a} implies {render env b})"
  | .neg a => s!"not({render env a})"
  | .choose p a b => s!"(if ({render env p}) {render env a} else {render env b})"

private def conjunction (xs : List String) :=
  if xs.isEmpty then "true" else "(" ++ String.intercalate " and " xs ++ ")"

private def block (xs : List String) :=
  "all {\n    " ++ String.intercalate ",\n    " xs ++ "\n  }\n"

def quintSource (m : Model) : String := Id.run do
  let names := fun (i : Nat) => s!"v{i}"
  let n := m.fields.length
  let vars := (List.range n).map names
  let live := !m.recurring.isEmpty
  let mut q := "module jpl {\n" ++ String.join (vars.map fun v => s!"  var {v}: int\n")
  q := q ++ "  var postOk: bool\n"
  if live then q := q ++ "  var tick: bool\n"
  let init := m.initial.zipIdx.map fun (x,i) => s!"v{i}' = {x}"
  q := q ++ "  action init = " ++ block (init ++ ["postOk' = true"] ++ if live then ["tick' = false"] else [])
  let mut steps := []
  let mut enabled := []
  for (e,k) in (edges m).zipIdx do
    let guard := conjunction (e.guards.map fun c => render names c.tree)
    let rhs := e.next.map (render names)
    -- A postcondition sees the old state followed by the simultaneous updates.
    let postEnv := fun i => if i < n then names i else rhs[i-n]!
    let post := conjunction (e.post.map fun c => render postEnv c.tree)
    let writes := rhs.zipIdx.map fun (x,i) => s!"v{i}' = {x}"
    let more := if live then ["tick' = not(tick)"] else []
    q := q ++ s!"  action move{k} = " ++ block ([guard] ++ writes ++ [s!"postOk' = {post}"] ++ more)
    steps := steps ++ [s!"move{k}"]
    enabled := enabled ++ [guard]
  -- JPL treats a terminal node as an infinite self-loop.
  let idle := ["not(" ++ String.intercalate " or " enabled ++ ")"] ++
    (vars.map fun v => s!"{v}' = {v}") ++ ["postOk' = postOk"] ++ if live then ["tick' = not(tick)"] else []
  q := q ++ "  action stopped = " ++ block idle
  q := q ++ "  action step = any { " ++ String.intercalate ", " (steps ++ ["stopped"]) ++ " }\n"
  q := q ++ "  val safe = " ++ conjunction ("postOk" :: m.invariants.map fun c => render names c.tree) ++ "\n"
  if live then
    -- Exclude infinite implicit TLA stuttering only. A real self-loop toggles tick.
    let goals := m.recurring.map fun c => s!"always(eventually({render names c.tree}))"
    q := q ++ "  temporal progress = weakFair(step, tick) implies " ++ conjunction goals ++ "\n"
  return q ++ "}\n"

end Jpl.Machine
