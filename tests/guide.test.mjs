import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { chapters } from "../site/lessons.js";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const nonempty = value => assert.ok(typeof value === "string" && value.trim(), "空の項目があります");

test("各記事に一意のURL、例、確認問題と根拠があり、抜粋が参照先と一致する", () => {
  const ids = new Set();
  assert.ok(chapters.length);
  for (const chapter of chapters) {
    nonempty(chapter.title);
    nonempty(read("site/art/" + chapter.art + ".svg"));
    assert.ok(chapter.lessons.length);
    for (const lesson of chapter.lessons) {
      assert.match(lesson.id, /^[a-z][a-z0-9-]*$/);
      assert.ok(!ids.has(lesson.id), "IDの重複 " + lesson.id);
      ids.add(lesson.id);
      assert.ok(Number.isInteger(lesson.minutes) && lesson.minutes > 0);
      for (const key of ["title", "question", "lead", "explain", "example", "point", "quiz", "why", "source"]) {
        nonempty(lesson[key]);
      }
      assert.ok(lesson.rows.length >= 2);
      for (const row of lesson.rows) {
        assert.equal(row.length, 2);
        row.forEach(nonempty);
      }
      const { options, correct, source, snippet } = lesson;
      assert.ok(options.length === 2 || options.length === 3);
      options.forEach(nonempty);
      assert.equal(new Set(options).size, options.length);
      assert.ok(Number.isInteger(correct) && correct >= 0 && correct < options.length);
      const [path, section] = source.split("#");
      const original = read(path);
      if (section) assert.ok(original.includes("## " + section), source);
      if (snippet !== undefined) {
        nonempty(snippet);
        assert.ok(original.includes(snippet), lesson.id + " の抜粋を " + path + " と照合してください");
      }
    }
  }
});
