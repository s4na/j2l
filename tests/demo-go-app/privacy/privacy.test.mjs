import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import { isDeepStrictEqual } from "node:util";
import { chromium } from "playwright-core";

const tmp = mkdtempSync(join(tmpdir(), "jpl-privacy-"));
after(() => rmSync(tmp, { recursive: true, force: true }));
const read = path => readFileSync(path, "utf8");
const rails = "../demo-rails-app";
const env = { ...process.env, RAILS_ENV: "test", TICKET_DB: join(tmp, "test.sqlite") };
const runRails = (...args) => execFileSync("bundle", ["exec", ...args], { cwd: rails, env, input });

// explore returns a shortest prefix plus one edge. Extend through the graph
// to keep different histories that reach the same state (e.g. trash after publish).
const edges = JSON.parse(execFileSync("../../bin/jpl", ["explore", "../../systems/投稿の公開範囲.jpl"]));
const initial = { steps: [], state: ["0", "1", "0", "0"] };
const paths = [initial];
const next = new Map();
for (const edge of edges) {
  const prefix = edge.steps.slice(0, -1);
  const from = [initial, ...edges].find(p => isDeepStrictEqual(prefix, p.steps));
  const key = String(from.state);
  if (!next.has(key)) next.set(key, new Map());
  next.get(key).set(edge.steps.at(-1), edge.state);
}
assert.equal(next.size, 8);
assert.equal(edges.length, 28);
const visited = new Set();
for (const {steps, state} of paths) {
  if (steps.length === 3) continue;
  for (const [action, target] of next.get(String(state))) {
    visited.add([state, action].join("/"));
    paths.push({ steps: [...steps, action], state: target });
  }
}
assert.equal(visited.size, edges.length);
assert.equal(paths.length, 67);
const input = JSON.stringify(paths.map(p => p.steps));
const readers = ["owner", "peer", "other", "guest"];
function expected(state, reader) {
  const visible = reader === "owner" || state[reader === "peer" ? 2 : 3] === "1";
  const item = { body: "星の写真" };
  if (reader === "owner") item.memo = "撮影地点のメモ";
  return { list: visible ? [item] : [], detail: visible ? item : null };
}

function execute(lang, source) {
  const file = join(tmp, lang === "Go" ? "main.go" : "privacy.rb");
  writeFileSync(file, source);
  const data = lang === "Go" ? execFileSync("go", ["run", file], {input}) : runRails("ruby", file);
  const results = JSON.parse(data);
  assert.equal(results.length, paths.length);
  return results;
}

function differences(results) {
  const issues = [];
  paths.forEach(({ steps, state }, i) => {
    for (const reader of readers) {
      const want = expected(state, reader);
      for (const field of ["list", "detail"]) {
        const got = results[i][reader][field];
        if (!isDeepStrictEqual(got, want[field])) {
          issues.push({ steps, reader, field, want: want[field], got });
        }
      }
    }
  });
  return issues;
}

function change(source, from, to) {
  assert.equal(source.split(from).length, 2, "mutation target must be unique: " + from);
  return source.replace(from, to);
}

const go = read("privacy/main.go");
const ruby = read(rails + "/privacy.rb");
runRails("bin/rails", "db:migrate");
const baseline = { Go: execute("Go", go), Rails: execute("Rails", ruby) };
for (const [lang, data] of Object.entries(baseline)) {
  test(lang + " 公開範囲と応答が一致する " + paths.length + "履歴 × 4人 × 一覧と詳細", () => {
    assert.deepEqual(differences(data).slice(0, 1), []);
  });
}

// Require the exact forbidden projection. Crashes and unrelated mismatches do not count.
const body = { body: "星の写真" };
const full = { ...body, memo: "撮影地点のメモ" };
const defects = [
  ["Go", "初期値が公開", '"private", true', '"public", true', [], "guest", "list", [body]],
  ["Go", "公開時にメモも返す", 'item.Memo = ""', 'item.Memo = "撮影地点のメモ"', ["一般公開"], "guest", "detail", full],
  ["Go", "公開を取り消しても公開のまま", 'case "本人だけに戻す", "復元":', 'case "本人だけに戻す":\n continue\n case "復元":', ["一般公開","本人だけに戻す"], "guest", "detail", body],
  ["Rails", "詳細だけ閲覧条件を通さない", "scope.find_by", "Post.find_by", [], "other", "detail", body],
  ["Rails", "チームを抜けても読める", 'reader == "peer" && member', 'reader == "peer"', ["チームに共有","共有相手がチームを抜ける"], "peer", "list", [body]],
  ["Rails", "復元時に以前の公開設定を引き継ぐ", 'trashed: false, visibility: "private"', 'trashed: false', ["一般公開","ごみ箱に移す","復元"], "guest", "detail", body],
];
for (const [lang, label, from, to, steps, reader, field, got] of defects) {
  test(lang + " " + label + " / " + ["初期", ...steps, reader, field].join(" → "), () => {
    const results = execute(lang, change(lang === "Go" ? go : ruby, from, to));
    const issues = differences(results);
    assert.ok(issues.some(x => x.reader === reader && x.field === field &&
      isDeepStrictEqual(x.steps, steps) && isDeepStrictEqual(x.got, got)), "expected leak was not detected");
  });
}

// Render the actual response, then change viewers while the previous load is pending.
// Deliberately resolve the old promise last so this test does not depend on timing.
async function render(browser, source, transitions) {
  const page = await browser.newPage();
  try {
    const solid = read("node_modules/solid-js/dist/solid.js");
    await page.route("**/*", route => {
      const path = new URL(route.request().url()).pathname;
      if (path === "/") return route.fulfill({ contentType: "text/html", body:
        '<meta charset="utf-8"><article></article><script type="importmap">{"imports":{"solid-js":"/solid.js"}}</script>' });
      if (path === "/solid.js" || path === "/view.js") return route.fulfill({
        contentType: "text/javascript", body: path === "/solid.js" ? solid : source
      });
      return route.abort();
    });
    await page.goto("http://privacy.test/");
    return await page.evaluate(async pairs => {
      const { postView } = await import("/view.js");
      const element = document.querySelector("article");
      const refresh = postView(element);
      const outputs = [];
      for (const [before, after] of pairs) {
        await refresh(() => before);
        const original = element.textContent;
        let finish;
        const stale = refresh(() => new Promise(resolve => { finish = resolve; }));
        const switching = refresh(() => after);
        const pending = element.textContent;
        await switching;
        const current = element.textContent;
        finish(before);
        await stale;
        outputs.push([original, pending, current, element.textContent]);
      }
      return outputs;
    }, transitions);
  } finally {
    await page.close();
  }
}

test("Solid 閲覧者の切り替えと公開取り消し後の表示", async t => {
  const browser = await chromium.launch({ channel: "chrome" });
  t.after(() => browser.close());
  const source = read("privacy/post-view.js");
  const rows = [];
  for (const data of Object.values(baseline)) {
    for (const [i, {steps}] of paths.entries()) {
      // Switch from the author to a guest, including when only the memo must disappear.
      rows.push([data[i].owner.detail, data[i].guest.detail]);
      if (!steps.length) continue;
      const previous = paths.findIndex(p => isDeepStrictEqual(p.steps, steps.slice(0,-1)));
      for (const reader of ["peer", "guest"]) {
        if (data[previous][reader].detail && !data[i][reader].detail)
          rows.push([data[previous][reader].detail, null]);
      }
    }
  }
  const text = item => item ? [item.body, item.memo].filter(Boolean).join(" / ") : "";
  const expected = rows.map(([before, after]) => [text(before), "", text(after), text(after)]);
  assert.deepEqual(await render(browser, source, rows), expected);
  const [initial] = rows;
  assert.deepEqual(initial, [full, null]);
  await t.test("古い応答を採用すると非公開の本文とメモが再表示される", async () => {
    const broken = change(source, "if (request === generation) setPost(next);", "setPost(next);");
    assert.deepEqual(await render(browser, broken, [initial]), [[text(full), "", "", text(full)]]);
  });
  await t.test("読み込み中に前の閲覧者の表示が残る", async () => {
    const broken = change(source, "setPost(null);", "");
    assert.deepEqual(await render(browser, broken, [initial]), [[text(full), text(full), "", ""]]);
  });
});
