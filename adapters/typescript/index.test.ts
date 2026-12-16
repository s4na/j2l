import assert from "node:assert/strict";
import test from "node:test";
import { createMemo, createRoot, createSignal } from "solid-js";
import { readFileSync } from "node:fs";
import { parameterOrder } from "./mapping.ts";
import { check, checkMapped, type Mapping } from "./index.ts";

const compare = (fn: (member: boolean, amount: number) => number | Promise<number>) =>
  check("../../bin/jpl", "../../examples/会員割引.jpl", "支払金額", ["bool", "int"], fn);

test("Solid の値を更新後に読み取る", async () => {
  const seen = new Set<string>();
  const count = await compare(async (member, amount) => createRoot(dispose => {
    try {
      const [price, setPrice] = createSignal(0);
      const payment = createMemo(() => price() - (member && price() >= 10000 ? 1000 : 0));
      setPrice(amount);
      seen.add(JSON.stringify([member, amount]));
      return payment();
    } finally {
      dispose();
    }
  }));
  for (const member of [false, true]) {
    for (const amount of [9999, 10000, 10001]) {
      assert.ok(seen.has(JSON.stringify([member, amount])));
    }
  }
  assert.equal(count, seen.size);
  console.log("実行結果が一致したケース数", count);
});

test("境界の取り違えを検出する", async () => {
  await assert.rejects(compare((member, amount) =>
    member && amount > 10000 ? amount - 1000 : amount), /10000.*期待値 9000、実測値 10000/);
});

test("仕様にない実装の比較値も試す", async () => {
  await assert.rejects(compare((member, amount) => {
    if (amount === 7345) return 0;
    return member && amount >= 10000 ? amount - 1000 : amount;
  }), /7345.*期待値 7345、実測値 0/);
});

const names: Mapping = JSON.parse(readFileSync("../../examples/payment.names.json", "utf8"));

test("仕様と逆順の引数に名前で値を渡す", async () => {
  const payment = (amount: number, member: boolean) =>
    member && amount >= 10000 ? amount - 1000 : amount;
  const count = await checkMapped("../../bin/jpl", "../../examples/会員割引.jpl",
    names, ["int", "bool"], payment);
  assert.ok(count >= 6);
});

test("対応表の重複、欠落、未知の名前を拒否する", () => {
  const order = (inputs: Mapping["inputs"]) =>
    parameterOrder({ ...names, inputs }, ["amount", "member"], ["会員", "購入金額"]);
  const [member, amount] = names.inputs;
  assert.deepEqual(order(names.inputs), [1, 0]);
  assert.throws(() => order([member]));
  assert.throws(() => order([member, { ...amount, input: "会員" }]));
  assert.throws(() => order([member, { ...amount, parameter: "member" }]));
  assert.throws(() => order([member, { ...amount, parameter: "price" }]));
  assert.throws(() => order([member, { ...amount, input: "価格" }]));
});

test("対応表と異なる関数は実行しない", async () => {
  function other(): never { throw Error("呼び出し禁止"); }
  await assert.rejects(checkMapped("../../bin/jpl", "../../examples/会員割引.jpl",
    names, ["int", "bool"], other), /関数 other/);
});
