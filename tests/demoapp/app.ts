import { createEffect, createSignal } from "solid-js";

type State = { stock: number; orders: number[] };
const [snapshot, setSnapshot] = createSignal<State>();
const [busy, setBusy] = createSignal(false);
const [message, setMessage] = createSignal("");
const form = document.querySelector("form")!;
const quantity = document.querySelector("select")!;
const submit = document.querySelector("button")!;

createEffect(() => {
  submit.disabled = !snapshot() || busy();
  quantity.disabled = submit.disabled;
  document.querySelector("[role=status]")!.textContent = message();
});
createEffect(() => {
  const data = snapshot();
  if (!data) return;
  document.querySelector("#stock")!.textContent = "残り " + data.stock + "枚";
  document.querySelector("ol")!.replaceChildren(...data.orders.map(n => {
    const item = document.createElement("li");
    item.textContent = n + "枚";
    return item;
  }));
});

// Preserve the ID across an ambiguous network failure in this page.
let pending: { qty: string; id: string } | undefined;
async function update(qty?: string) {
  if (busy()) return;
  setBusy(true);
  setMessage("");
  try {
    if (qty && !pending) pending = { qty, id: crypto.randomUUID() };
    const response = qty
      ? await fetch("/api/orders?qty=" + qty, { method: "POST", headers: { "Content-Type": "application/json", "Idempotency-Key": pending!.id } })
      : await fetch("/api/orders");
    if (!response.ok && response.status !== 409) throw Error();
    setSnapshot(await response.json());
    pending = undefined;
    if (qty) setMessage(response.status === 409 ? "在庫が足りません" : "購入しました");
  } catch {
    setMessage(qty ? "結果を確認できません。同じ注文を再送してください。" : "再読み込みしてください。");
  } finally {
    setBusy(false);
    quantity.disabled = !!pending || !snapshot();
    submit.textContent = pending ? "再送する" : "購入する";
  }
}

form.addEventListener("submit", event => {
  event.preventDefault();
  void update(quantity.value);
});
void update();
