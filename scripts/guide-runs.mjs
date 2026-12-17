// 学習ガイドで表示する実行結果を再現する。リポジトリ直下で make build 後に実行。
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync, readdirSync, writeFileSync } from "node:fs";

const dir = "examples/guide/";
const read = path => readFileSync(path, "utf8");
const sources = {};
const runs = {};

function execute(args, status = 0, input) {
  const child = spawnSync(args[0], args.slice(1), { encoding: "utf8", input });
  if (child.error) throw child.error;
  const text = (child.stdout + child.stderr).trimEnd();
  assert.equal(child.status, status, args.join(" ") + "\n" + text);
  return text;
}

// コマンドと入力はこの記事用に固定する。記事に書かれた文字列は実行しない。
function record(id, files, args, status, expected, stdin = []) {
  for (const file of files) sources[file] = read(file);
  const input = stdin.length ? stdin.map(read).join("") : undefined;
  const output = execute(args, status, input);
  assert.ok(output.includes(expected), id + " の判定が違います\n" + output);
  const command = (input ? "cat " + stdin.join(" ") + " | " : "") + args.join(" ");
  runs[id] = { files, command, status, output };
}

const specs = readdirSync(dir).filter(file => file.endsWith(".j2l")).map(file => dir + file);
execute(["bin/j2l", "fmt", "-check", ...specs]);
execute(["bin/j2l", "lint", ...specs]);

function check(name, expected = "証明済み", path = dir + name + ".j2l") {
  record(name, [path], ["bin/j2l", "check", path], expected === "証明済み" ? 0 : 1, expected);
}
for (const id of ["umbrella", "alarm", "cold", "deny", "delivery", "washer", "elevator",
  "market", "stock", "stock-bad"]) check(id);
for (const id of ["alarm-bad", "bath", "delivery-bad", "deny-bad", "washer-bad", "elevator-bad",
  "market-bad", "market-refund-bad", "market-ship-bad", "stock-last", "stock-strong"]) check(id, "反例あり");
check("inverse", "反例あり", "examples/intro/雨と傘.j2l");
check("race", "反例あり");
check("race-guarded");
check("impossible", "前提矛盾");
check("paid", "証明済み", "examples/商品購入.j2l");

const cold = dir + "cold.j2l";
const html = execute(["bin/j2l", "html", cold]);
const lean = html.match(/<pre>(example[\s\S]*?)<\/pre>/)?.[1]
  .replaceAll("&lt;", "<").replaceAll("&gt;", ">").replaceAll("&amp;", "&");
assert.ok(lean?.includes("omega"));
execute(["lean", "--stdin"], 0, lean);
runs.generated = { files: [cold], command: "bin/j2l html " + cold + " > bin/cold.html",
  status: 0, output: lean.trimEnd(), label: "HTMLレポート内のLean検証式" };
for (const [id, name, expected] of [
  ["hand", "Delivery", "false\ntrue"], ["receipts", "Receipts", "true\nfalse\nfalse\nfalse"],
  ["meaning", "Meaning", "eval_iff"]
]) {
  const path = dir + name + ".lean";
  record(id, [path], ["lake", "env", "lean", path], 0, expected);
}
const pathFiles = ["examples/purchase-story/PurchaseStory.lean", dir + "path.lean.txt"];
record("path", pathFiles, ["lake", "env", "lean", "--stdin"], 0, '["A"]\n["B", "A"]\nnone', pathFiles);

for (const [id, action, file, expected] of [
  ["moves", "explore", "washer", "ふたを閉める"],
  ["forever", "induct", "washer", "証明済み"],
  ["quint", "quint", "elevator", "temporal progress"],
  ["mutate", "mutate", "stock", "検出"]
]) {
  const path = dir + file + ".j2l";
  record(id, [path], ["bin/j2l", action, path], 0, expected);
}
for (const id of ["delivery", "deny"]) {
  const file = dir + id + ".j2l";
  record(id + "-cases", [file], ["bin/j2l", "cases", file, "置き配にする", "2"], 0, '"cases"');
}
record("compare", [dir + "compare.mjs", dir + "deny.j2l"], ["node", dir + "compare.mjs"], 1,
  "仕様と実装の一致 true\n店の約束との一致 false");
record("goal", [dir + "goal.txt"], ["bash", "scripts/independent.sh", "story"], 0,
  "目的を下位の保証に分け", [dir + "goal.txt"]);
for (const [id, status, expected] of [
  ["runs", 0, "実行確認"], ["swap", 1, "違反"], ["duplicate", 1, "違反"], ["missing", 2, "未確認"]
]) {
  const files = [dir + "orders.j2l", dir + id + ".json"];
  record(id, files, ["bin/j2l", "story", ...files], status, '"status":"' + expected + '"');
}
for (const [id, profile, expected] of [
  ["safe", "response", "実行確認"], ["leak", "response", "違反"], ["lacking", "response", "未確認"],
  ["private", "privacy", "違反"], ["cancel", "atomicity", "違反"], ["refund", "refund", "違反"]
]) {
  const path = dir + id + ".json";
  record(id, [path], ["bin/j2l", "audit", "std:" + profile, "--events", path],
    expected === "実行確認" ? 0 : 1, expected);
}
for (const id of ["duty", "duty-wrong"]) {
  const files = [dir + "duty.j2l", dir + id + ".json"];
  record(id, files, ["bin/j2l", "refine", ...files], id === "duty" ? 0 : 1,
    id === "duty" ? "条件付きで証明済み" : "不一致");
}
for (const id of ["partial", "links"]) {
  const path = dir + id + ".json";
  record(id, [path, dir + "checkout.go", "examples/商品購入.j2l"], ["bin/j2l", "coverage", path],
    id === "links" ? 1 : 0, id === "links" ? "MISSING" : "100.0%");
}

const file = "site/runs.js";
const content = "// scripts/guide-runs.mjs --write で生成します。\n" +
  "export const sources = " + JSON.stringify(sources, null, 2) + ";\n" +
  "export const runs = " + JSON.stringify(runs, null, 2) + ";\n";
if (process.argv[2] === "--write") writeFileSync(file, content);
else if (read(file) !== content) {
  const saved = read(file).split("\n");
  const current = content.split("\n");
  const i = current.findIndex((line, index) => line !== saved[index]);
  if (i >= 0) console.error("掲載した行", saved[i], "\n実行した行", current[i]);
  throw new Error("掲載内容と実行結果が違います。node scripts/guide-runs.mjs --write で差分を確認してください。");
}
console.log("学習ガイドの実行例 " + Object.keys(runs).length + " 件を確認しました。");
