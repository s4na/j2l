import Japanese2Lean.Machine

namespace Jpl.Machine

-- The generated Reach relation quantifies over finite derivations. Its
-- induction rule needs neither an enumerated graph nor a bound on counters.
def induct (m : Model) : IO UInt32 := do
  unless m.recurring.isEmpty do
    throw (IO.userError "induct では「常にいずれ」を証明できません。有限の状態をすべて探索できる場合は check を使ってください")
  let hasPost := m.actions.any fun a => !a.post.isEmpty || !a.rollback.isEmpty
  let scope := if hasPost then "不変条件・事後条件" else "不変条件"
  unless ← prove (inductionCode m) do
    IO.eprintln s!"{m.title}　未証明　{scope}を帰納法で証明できませんでした"
    return 1
  IO.println s!"{m.title}　{scope}を証明済み"
  IO.println "初期状態から各操作の前提に従って進む、すべての有限な操作列が対象です。"
  IO.println "各操作を実行できる状態に到達するかは確認していません。"
  return 0

end Jpl.Machine
