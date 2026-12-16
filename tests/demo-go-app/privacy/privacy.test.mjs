import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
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
const runRails = (input, ...args) => execFileSync("bundle", ["exec", ...args], { cwd: rails, env, input });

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
const body = { body: "星の写真" };
const full = { ...body, memo: "撮影地点のメモ" };
function verifyContract(plan, rows) {
  const report = JSON.parse(execFileSync("../../bin/jpl",
    ["audit", "../../examples/framework/" + plan + ".json", "--events", "-", "--json"],
    {input: JSON.stringify(rows)}));
  assert.equal(report.checked, report.operations);
  assert.equal(report.counts["実行確認"], rows.length);
}

// Match the model's permissions against the fields serialized by each app.
// Record names only, so private values never enter this report.
function responseRows(data) {
  return paths.flatMap(({state}, i) => readers.flatMap(reader => {
    const policy = expected(state, reader, full);
    return ["list", "detail"].map(field => {
      const result = data[i][reader][field];
      const items = field === "list" ? result : result === null ? [] : [result];
      return {
        operation: field, allowed: policy.detail !== null, present: items.length > 0,
        allowedFields: Object.keys(policy.detail ?? {}),
        fields: [...new Set(items.flatMap(item => Object.keys(item)))],
      };
    });
  }));
}

function checkProfile(name, rows, violation = false) {
  const result = spawnSync("../../bin/jpl", ["audit", "std:" + name, "--events", "-", "--json"],
    {input: JSON.stringify(rows), encoding: "utf8"});
  assert.equal(result.status, violation ? 1 : 0, result.stderr);
  const report = JSON.parse(result.stdout);
  assert.equal(report.counts["未確認"] ?? 0, 0);
  assert.equal((report.counts["違反"] ?? 0) > 0, violation);
  assert.equal(report.results.length, rows.length);
  return report;
}

const readers = ["owner", "peer", "other", "guest"];
function expected(state, reader, post) {
  const visible = reader === "owner" || state[reader === "peer" ? 2 : 3] === "1";
  const item = reader === "owner" ? post : { body: post.body };
  return { list: visible ? [item] : [], detail: visible ? item : null };
}

function execute(lang, source, post = full) {
  const input = JSON.stringify({paths: paths.map(p => p.steps), post});
  const file = join(tmp, lang === "Go" ? "main.go" : "privacy.rb");
  writeFileSync(file, source);
  const data = lang === "Go" ? execFileSync("go", ["run", file], {input}) : runRails(input, "ruby", file);
  const results = JSON.parse(data);
  assert.equal(results.length, paths.length);
  return results;
}

function differences(results, post = full) {
  const issues = [];
  paths.forEach(({ steps, state }, i) => {
    for (const reader of readers) {
      const want = expected(state, reader, post);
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
runRails(undefined, "bin/rails", "db:migrate");
const baseline = { Go: execute("Go", go), Rails: execute("Rails", ruby) };
for (const [lang, data] of Object.entries(baseline)) {
  test(lang + " 公開範囲と応答が一致する " + paths.length + "履歴 × 4人 × 一覧と詳細", () => {
    checkProfile("response", responseRows(data));
    assert.deepEqual(differences(data).slice(0, 1), []);
  });
}

// Require the exact forbidden projection. Crashes and unrelated mismatches do not count.
const defects = [
  ["Go", "初期値が公開", '"private", true', '"public", true', [], "guest", "list", [body]],
  ["Go", "公開時にメモも返す", 'item.Memo = ""', '', ["一般公開"], "guest", "detail", full],
  ["Go", "公開を取り消しても公開のまま", 'case "本人だけに戻す", "復元":', 'case "本人だけに戻す":\n continue\n case "復元":', ["一般公開","本人だけに戻す"], "guest", "detail", body],
  ["Rails", "詳細だけ閲覧条件を通さない", "scope.find_by", "Post.find_by", [], "other", "detail", body],
  ["Rails", "チームを抜けても読める", 'reader == "peer" && member', 'reader == "peer"', ["チームに共有","共有相手がチームを抜ける"], "peer", "list", [body]],
  ["Rails", "復元時に以前の公開設定を引き継ぐ", 'trashed: false, visibility: "private"', 'trashed: false', ["一般公開","ごみ箱に移す","復元"], "guest", "detail", body],
];
for (const [lang, label, from, to, steps, reader, field, got] of defects) {
  test(lang + " " + label + " / " + ["初期", ...steps, reader, field].join(" → "), () => {
    const results = execute(lang, change(lang === "Go" ? go : ruby, from, to));
    const report = checkProfile("response", responseRows(results), true);
    const i = paths.findIndex(p => isDeepStrictEqual(p.steps, steps));
    const row = 1 + (i * readers.length + readers.indexOf(reader)) * 2 + Number(field === "detail");
    assert.ok(report.results.some(r => r.row === row && r.operation === field && r.status === "違反"));
    const issues = differences(results);
    assert.ok(issues.some(x => x.reader === reader && x.field === field &&
      isDeepStrictEqual(x.steps, steps) && isDeepStrictEqual(x.got, got)), "expected leak was not detected");
  });
}

// Render the actual response, then change viewers while the previous load is pending.
// Deliberately resolve the old promise last so this test does not depend on timing.
async function render(browser, source, transitions, expected, violation = false) {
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
    const measured = await page.evaluate(async pairs => {
      const { postView } = await import("/view.js");
      const element = document.querySelector("article");
      const refresh = postView(element);
      const readText = () => ({displayed: element.textContent, children: element.childElementCount});
      const outputs = [];
      for (const [before, after] of pairs) {
        await refresh(() => before);
        const original = readText();
        let finish;
        const stale = refresh(() => new Promise(resolve => { finish = resolve; }));
        const switching = refresh(() => after);
        const pending = readText();
        await switching;
        const current = readText();
        finish(before);
        await stale;
        outputs.push([original, pending, current, readText()]);
      }
      return outputs;
    }, transitions);
    const phases = ["切替前", "読み込み中", "切替後", "古い応答の到着後"];
    const observations = measured.flatMap((row, i) => row.map((values, j) => ({
      operation: phases[j], expected: expected[i][j], ...values,
    })));
    checkProfile("text", observations, violation);
    return measured.map(row => row.map(item => item.displayed));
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
  const actual = await render(browser, source, rows, expected);
  verifyContract("solid", actual.map((row, i) => ({
    operation: "../../tests/demo-go-app/privacy/post-view.js#postView",
    expected: expected[i][3], displayed: row[3],
  })));
  assert.deepEqual(actual, expected);
  const [initial] = rows;
  assert.deepEqual(initial, [full, null]);
  await t.test("古い応答を採用すると非公開の本文とメモが再表示される", async () => {
    const broken = change(source, "if (request === generation) setPost(next);", "setPost(next);");
    assert.deepEqual(await render(browser, broken, [initial], [expected[0]], true), [[text(full), "", "", text(full)]]);
  });
  await t.test("表示文字列が同じでも子要素が増えたら検出する", async () => {
    const nested = change(source, "element.textContent = item ?", "const span = document.createElement('span'); element.replaceChildren(span); span.textContent = item ?");
    assert.deepEqual(await render(browser, nested, [initial], [expected[0]], true), [expected[0]]);
  });
  await t.test("読み込み中に前の閲覧者の表示が残る", async () => {
    const broken = change(source, "setPost(null);", "");
    assert.deepEqual(await render(browser, broken, [initial], [expected[0]], true), [[text(full), text(full), "", ""]]);
  });
});

const literal = {
  body: "O'Brien の <b>星</b> と 50%_off &amp; \"月\"",
  memo: "本人用 <i>メモ</i> & '記録'",
};

test("Go と Rails の応答を Solid で文字列のまま表示する", async t => {
  const browser = await chromium.launch({ channel: "chrome" });
  t.after(() => browser.close());
  for (const [lang, source] of [["Go", go], ["Rails", ruby]]) {
    const data = execute(lang, source, literal);
    assert.deepEqual(differences(data, literal).slice(0, 1), [], lang);
    const rows = data.map(({owner, guest}) => [owner.detail, guest.detail]);
    const want = paths.map(({state}) => {
      const visible = state[3] === "1" ? literal.body : "";
      return [literal.body + " / " + literal.memo, "", visible, visible];
    });
    assert.deepEqual(await render(browser, read("privacy/post-view.js"), rows, want), want, lang);
  }
});

test("投稿者のメモだけを変えても、ほかの人の一覧と詳細は変わらない", () => {
  const observations = [];
  for (const [lang, source] of [["Go", go], ["Rails", ruby]]) {
    const changed = execute(lang, source, { ...full, memo: literal.memo });
    for (const [i, row] of changed.entries()) {
      assert.equal(row.owner.detail.memo, literal.memo);
      for (const reader of ["peer", "other", "guest"]) {
        observations.push({
          operation: lang + "の投稿",
          before: JSON.stringify(baseline[lang][i][reader]),
          after: JSON.stringify(row[reader]),
        });
        assert.deepEqual(row[reader], baseline[lang][i][reader],
          [lang, ...paths[i].steps, reader].join(" → "));
      }
    }
  }
  verifyContract("privacy", observations);
  checkProfile("privacy", observations);
});

test("jpl html は仕様名と元の仕様を文字列として表示する", async t => {
  const file = join(tmp, "report.jpl");
  const spec = read("../../examples/年齢制限.jpl").replace("年齢制限", literal.body);
  writeFileSync(file, spec);
  const html = execFileSync("../../bin/jpl", ["html", file], {encoding: "utf8"});
  const browser = await chromium.launch({ channel: "chrome" });
  t.after(() => browser.close());
  const page = await browser.newPage({ javaScriptEnabled: false });
  await page.route("**/*", route => route.abort());
  await page.setContent(html);
  const policy = await page.locator('head meta[http-equiv="Content-Security-Policy"]').getAttribute("content");
  assert.equal(policy, "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'");
  assert.equal(await page.locator("h1").textContent(), literal.body);
  assert.equal(await page.locator("pre").last().textContent(), spec);
  assert.equal(await page.locator("h1 *, pre *, script").count(), 0);
});
