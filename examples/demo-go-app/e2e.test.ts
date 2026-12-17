import { DatabaseSync } from "node:sqlite";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { after, before, test } from "node:test";
import { chromium, type Browser, type Page } from "playwright-core";
import { loadCases } from "../../adapters/typescript/cases.ts";

type State = { stock: number; orders: number[] };
const dir = await mkdtemp(join(tmpdir(), "j2l-tickets-"));
let browser: Browser;
const model = new Map<string, { stock: number; success: boolean }>();

before(async () => {
  const cases = (name: string) =>
    loadCases("../../bin/j2l", "purchase.j2l", name, ["int", "int"], ["4"]);
  const stock = await cases("残数");
  const success = await cases("購入成功");
  for (const row of stock) {
    const flag = success.find(x => String(x.args) === String(row.args))?.expected;
    assert.ok(flag === 0 || flag === 1);
    model.set(String(row.args), { stock: row.expected, success: flag === 1 });
  }
  assert.equal(model.size, 16);
  browser = await chromium.launch({ channel: "chrome" });
});

after(async () => {
  await browser?.close();
  await rm(dir, { recursive: true, force: true });
});

async function serve(file: string, run: (url: string) => Promise<void>, exe = "./dist/tickets") {
  const rails = { cwd: "../demo-rails-app", env: { ...process.env, RAILS_ENV: "test", TICKET_DB: file } };
  if (exe === "rails") execFileSync("bundle", ["exec", "bin/rails", "db:migrate"], rails);
  const proc = exe === "rails"
    ? spawn("bundle", ["exec", "ruby", "server.rb"], { ...rails, stdio: ["ignore", "pipe", "inherit"] })
    : spawn(exe, ["-state", file], { stdio: ["ignore", "pipe", "inherit"] });
  const lines = createInterface({ input: proc.stdout });
  try {
    const { value: url } = await lines[Symbol.asyncIterator]().next();
    assert.ok(url, "サーバーの起動に失敗しました");
    assert.match(url, /^http:\/\/127\.0\.0\.1:\d+$/);
    await run(url);
  } finally {
    lines.close();
    if (proc.exitCode === null && proc.signalCode === null && proc.pid) {
      const stopped = once(proc, "exit");
      proc.kill();
      await stopped;
    }
  }
}

async function inspect(page: Page, expected: State, unit = "枚") {
  await page.locator("button:enabled").waitFor({ timeout: 5000 });
  assert.equal(await page.locator("#stock").innerText(), "残り " + expected.stock + unit);
  assert.deepEqual(await page.locator("li").allTextContents(), expected.orders.map(q => q + unit));
}

async function buy(page: Page, qty: number) {
  await page.selectOption("select", String(qty));
  const response = page.waitForResponse(r => r.request().method() === "POST" &&
    r.url().endsWith("/api/orders?qty=" + qty), { timeout: 5000 });
  await page.getByRole("button", { name: "購入する" }).click();
  const result = await response;
  await page.locator("button:enabled").waitFor({ timeout: 5000 });
  return { status: result.status(), body: await result.json() };
}

async function step(page: Page, before: State, qty: number): Promise<State> {
  const expected = model.get([before.stock, qty].join(","));
  assert.ok(expected, "仕様に入力がありません");
  const next = {
    stock: expected.stock,
    orders: expected.success ? [...before.orders, qty] : before.orders,
  };
  const actual = await buy(page, qty);
  assert.equal(actual.status, expected.success ? 201 : 409);
  assert.deepEqual(actual.body, next);
  assert.equal(await page.getByRole("status").innerText(),
    expected.success ? "購入しました" : "在庫が足りません");
  await inspect(page, next);
  return next;
}

const initial: State = { stock: 3, orders: [] };

// Histories are ordered. A rejected purchase is a self-loop, so only
// successful edges add a new history to the queue.
function histories() {
  const queue = [initial];
  for (const state of queue) {
    for (let qty = 1; qty <= 4; qty++) {
      const next = model.get([state.stock, qty].join(","));
      assert.ok(next);
      if (next.success) {
        assert.ok(next.stock < state.stock);
        queue.push({ stock: next.stock, orders: [...state.orders, qty] });
      }
    }
  }
  assert.equal(queue.length, 8);
  return queue;
}

test("全8履歴 × 4枚数で応答・画面・保存内容・再読み込みを照合する", async () => {
  const page = await browser.newPage();
  try {
    for (const history of histories()) {
      for (let qty = 1; qty <= 4; qty++) {
        const file = join(dir, history.orders.join("-") + "_" + qty);
        await serve(file, async url => {
          await page.goto(url);
          await inspect(page, initial);
          let state = initial;
          for (const n of history.orders) state = await step(page, state, n);
          assert.deepEqual(state, history);
          const next = await step(page, state, qty);
          const db = new DatabaseSync(file, { readOnly: true });
          try {
            assert.equal(db.prepare("SELECT stock FROM inventory").get()?.stock, next.stock);
            const rows = db.prepare("SELECT qty FROM orders WHERE cancelled=0 ORDER BY rowid").all();
            assert.deepEqual(rows.map(row => row.qty), next.orders);
          } finally {
            db.close();
          }
          await page.reload();
          await inspect(page, next);
          assert.deepEqual(await (await page.request.get(url + "/api/orders")).json(), next);
        });
      }
    }
  } finally {
    await page.close();
  }
});

test("残り1枚を2人が同時に購入しても注文は1件だけ増える", async () => {
  await serve(join(dir, "race"), async url => {
    const a = await browser.newPage();
    const b = await browser.newPage();
    try {
      await a.goto(url);
      await step(a, initial, 2);
      await b.goto(url);
      await inspect(b, { stock: 1, orders: [2] });
      const results = await Promise.all([buy(a, 1), buy(b, 1)]);
      assert.deepEqual(results.map(r => r.status).sort(), [201, 409]);
      for (const page of [a, b]) await inspect(page, { stock: 0, orders: [2, 1] });
    } finally {
      await Promise.all([a.close(), b.close()]);
    }
  });
});

async function restart(file: string, exe?: string) {
  const page = await browser.newPage();
  try {
    let expected = initial;
    await serve(file, async url => {
      await page.goto(url);
      expected = await step(page, initial, 1);
      expected = await step(page, expected, 4);
      expected = await step(page, expected, 2);
    }, exe);
    await serve(file, async url => {
      await page.goto(url);
      const state = await (await page.request.get(url + "/api/orders")).json();
      assert.deepEqual(state, expected, "再起動後の注文が一致しません");
      await inspect(page, expected);
    }, exe);
  } finally {
    await page.close();
  }
}

test("成功・在庫不足・再購入の後もサーバー再起動で注文が残る", async () => {
  await restart(join(dir, "restart"));
});

test("応答だけ正しく保存が一手遅れる実装を再起動で検出する", async () => {
  const source = await readFile("main.go", "utf8");
  const mutant = source.replace("return next, status, tx.Commit()",
    "if next.Stock == 0 { return next, status, tx.Rollback() }; return next, status, tx.Commit()");
  assert.notEqual(source, mutant);
  const modified = join(dir, "mutant.go");
  const overlay = join(dir, "overlay.json");
  const exe = join(dir, "tickets-bug");
  await writeFile(modified, mutant);
  await writeFile(overlay, JSON.stringify({ replace: { [resolve("main.go")]: modified } }));
  execFileSync("go", ["build", "-buildvcs=false", "-overlay", overlay, "-o", exe, "."]);
  await assert.rejects(restart(join(dir, "broken"), exe), /再起動後の注文が一致しません/);
});

// Each isolated DB represents one purchase intent, independently of the keys the UI sends.
async function observe(page: Page, file: string) {
  const db = new DatabaseSync(file, { readOnly: true });
  try {
    const committed = db.prepare("SELECT id, qty, cancelled FROM orders").all().map(row => {
      assert.equal(row.qty, 1);
      assert.equal(row.cancelled, 0);
      return row.id;
    });
    const receipt = page.locator("#receipt");
    const shown = await receipt.isVisible() ? await receipt.innerText() : null;
    return { committed, shown: shown || null };
  } finally {
    db.close();
  }
}

test("購入の再開をユーザーストーリーと照合する", () => resumePurchase(false));
test("ネットスーパーでアイス購入の再開を照合する", () => resumePurchase(true));

async function resumePurchase(shop: boolean) {
  const rails = process.env.J2L_STORY_API === "rails";
  const unit = shop ? "個" : "枚";
  const paths = [
    { path: "通常購入", loss: "none", reopen: false },
    { path: "確定前の中断後に画面を開き直す", loss: "before", reopen: true },
    { path: "確定後の応答喪失から同じ画面で再送する", loss: "after", reopen: false },
    { path: "確定後の応答喪失から画面を開き直す", loss: "after", reopen: true },
  ];
  type Evidence = Awaited<ReturnType<typeof observe>>;
  const runs: { path: string; before: Evidence; after: Evidence }[] = [];
  for (const { path, loss, reopen } of paths) {
    const file = join(dir, (shop ? "shop-" : "story-") + runs.length + ".sqlite");
    await serve(file, async url => {
      const page = await browser.newPage();
      try {
        // Rails only serves the API. Use the same Solid app, without mocking the API.
        if (shop || rails) {
          await page.route(url + "/", route => route.fulfill({ path: shop ? "../guide/shop.html" : "index.html" }));
        }
        if (rails) {
          await page.route(url + "/app.js", route => route.fulfill({ path: "dist/app.js" }));
          await page.route(url + "/solid.js", route => route.fulfill({ path: "node_modules/solid-js/dist/solid.js" }));
        }
        await page.goto(url);
        if (shop) assert.equal(await page.locator("h1").innerText(), "バニラアイス");
        await inspect(page, initial, unit);
        const keys: string[] = [];
        page.on("request", request => {
          if (request.method() === "POST") keys.push(request.headers()["idempotency-key"]);
        });
        if (loss !== "none") {
          await page.route("**/api/orders?qty=1", async route => {
            if (loss === "after") {
              const response = await route.fetch();
              assert.equal(response.status(), 201);
            }
            await route.abort();
          }, { times: 1 });
          await page.getByRole("button", { name: "購入する" }).click();
          const retry = page.getByRole("button", { name: "再送する" });
          await retry.waitFor();
          if (reopen) {
            await page.reload();
            await retry.waitFor();
          }
          assert.equal(await page.locator("select").isDisabled(), true);
        }
        const before = await observe(page, file);
        assert.equal(before.committed.length, loss === "after" ? 1 : 0);
        const reply = page.waitForResponse(r => r.request().method() === "POST");
        await page.getByRole("button", { name: loss === "none" ? "購入する" : "再送する" }).click();
        assert.equal((await reply).status(), loss === "after" ? 200 : 201);
        await inspect(page, { stock: 2, orders: [1] }, unit);
        const after = await observe(page, file);
        runs.push({ path, before, after });
        assert.equal(keys.length, loss === "none" ? 1 : 2);
        assert.ok(keys[0] && keys.every(key => key === keys[0]));
        assert.equal(after.shown, keys[0]);
        await page.reload();
        await inspect(page, { stock: 2, orders: [1] }, unit);
        assert.equal(await page.locator("button").innerText(), "購入する");
      } finally {
        await page.close();
      }
    }, rails ? "rails" : undefined);
  }
  const story = shop ? "../guide/orders.j2l" : "../purchase-story/購入の再開.j2l";
  const report = JSON.parse(execFileSync("../../bin/j2l", ["story", story, "-"],
    { input: JSON.stringify(runs), encoding: "utf8" }));
  assert.equal(report.status, "実行確認");
  assert.equal(report.observed, paths.length);
  if (shop) {
    // Check real IDs first. Then compare the textbook records, naming the single ID in each fresh DB "A".
    const normalized = runs.map(({ path, before, after }) => {
      const name = (id: unknown) => id === after.shown ? "A" : id;
      const map = (row: Evidence) => ({ committed: row.committed.map(name), shown: name(row.shown) });
      return { path, before: map(before), after: map(after) };
    });
    assert.deepEqual(normalized, JSON.parse(await readFile("../guide/runs.json", "utf8")));
    console.log("バニラアイス", rails ? "Rails" : "Go", report.status, report.observed, "経路");
  }
  console.log(rails ? "Rails" : "Go", report);
}

test("注文IDを保存できないときは送信しない", async () => {
  await serve(join(dir, "no-storage"), async url => {
    const page = await browser.newPage();
    try {
      await page.goto(url);
      await inspect(page, initial);
      await page.evaluate(() => {
        Storage.prototype.setItem = () => { throw new Error("storage unavailable"); };
      });
      let requests = 0;
      page.on("request", request => { if (request.method() === "POST") requests++; });
      await page.getByRole("button", { name: "購入する" }).click();
      await page.getByText("注文を保存できないため送信しませんでした。").waitFor();
      assert.equal(requests, 0);
      assert.deepEqual((await observe(page, join(dir, "no-storage"))).committed, []);
    } finally {
      await page.close();
    }
  });
});
