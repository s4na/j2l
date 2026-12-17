import { execFileSync } from "node:child_process";

// 店の案内から決めた期待値。希望あり、冷凍品なしなら置き配する。
const want = 1;
// 誤ってすべて手渡しにした実装。
function delivery(wantsDrop, frozen) {
  return 0;
}

const { cases } = JSON.parse(execFileSync("bin/j2l", [
  "cases", "examples/guide/deny.j2l", "置き配にする", "2"
], { encoding: "utf8" }));
const sample = cases.find(row => row.args.join(",") === "1,0");
const model = Number(sample.expected);
const actual = delivery(true, false);
console.log("仕様", model, "実装", actual, "店の約束", want);
console.log("仕様と実装の一致", model === actual);
console.log("店の約束との一致", actual === want);
if (model !== want || actual !== want) process.exitCode = 1;
