import { createEffect, createSignal } from "solid-js";

type State = { stock: number; orders: number[] };
const [snapshot, setSnapshot] = createSignal<State>();
const [busy, setBusy] = createSignal(false);
const [message, setMessage] = createSignal("");
const form = document.querySelector("form")!;
const quantity = document.querySelector("select")!;
const unit = quantity.dataset.unit ?? "枚";
const submit = document.querySelector("button")!;
const receipt = document.querySelector<HTMLElement>("#receipt")!;
const storageKey = "tickets.pending";
type Pending = { qty: string; id: string };
let pending: Pending | undefined;

createEffect(() => {
  submit.disabled = !snapshot() || busy();
  quantity.disabled = submit.disabled || !!pending;
  submit.textContent = pending ? "再送する" : "購入する";
  document.querySelector("[role=status]")!.textContent = message();
});
createEffect(() => {
  const data = snapshot();
  if (!data) return;
  document.querySelector("#stock")!.textContent = "残り " + data.stock + unit;
  document.querySelector("ol")!.replaceChildren(...data.orders.map(n => {
    const item = document.createElement("li");
    item.textContent = n + unit;
    return item;
  }));
});

function restore(): Pending | undefined {
  const raw = sessionStorage.getItem(storageKey);
  if (raw === null) return;
  const order = JSON.parse(raw);
  if (typeof order?.qty !== "string" || !/^[1-4]$/.test(order.qty) ||
      typeof order.id !== "string" || !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(order.id)) {
    throw Error("注文の保存形式が不正です");
  }
  return order;
}

async function update(qty?: string) {
  if (busy()) return;
  setBusy(true);
  setMessage("");
  receipt.textContent = "";
  try {
    if (!qty) {
      pending = restore();
      if (pending) quantity.value = pending.qty;
    } else if (!pending) {
      // Persist before sending. A lost response must not turn a retry into a new purchase.
      const order = { qty, id: crypto.randomUUID() };
      sessionStorage.setItem(storageKey, JSON.stringify(order));
      pending = order;
    }
    const order = qty ? pending : undefined;
    const response = order
      ? await fetch("/api/orders?qty=" + order.qty, {
          method: "POST", headers: { "Content-Type": "application/json", "Idempotency-Key": order.id },
        })
      : await fetch("/api/orders");
    if (!response.ok && !(order && response.status === 409)) throw Error();
    setSnapshot(await response.json());
    if (order) {
      sessionStorage.removeItem(storageKey);
      pending = undefined;
      if (response.ok) receipt.textContent = order.id;
      setMessage(response.ok ? "購入しました" : "在庫が足りません");
    } else if (pending) {
      setMessage("結果を確認できていない注文があります。同じ注文を再送してください。");
    }
  } catch {
    if (qty && !pending) setMessage("注文を保存できないため送信しませんでした。");
    else if (qty) setMessage("結果を確認できません。同じ注文を再送してください。");
    else setMessage("注文を読み込めません。再読み込みしてください。");
  } finally {
    setBusy(false);
  }
}

form.addEventListener("submit", event => {
  event.preventDefault();
  void update(quantity.value);
});
void update();
