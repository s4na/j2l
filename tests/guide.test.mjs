import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { chapters, topics } from "../site/lessons.js";
import { runs, sources } from "../site/runs.js";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const nonempty = value => assert.ok(typeof value === "string" && value.trim(), "空の項目があります");

test("各記事に一意のURL、例、確認問題と根拠があり、抜粋が参照先と一致する", () => {
  const ids = new Set(["scope"]);
  assert.ok(chapters.length);
  for (const chapter of chapters) {
    nonempty(chapter.title);
    nonempty(read("site/art/" + chapter.art + ".svg"));
    assert.ok(chapter.lessons.length);
    for (const lesson of chapter.lessons) {
      assert.match(lesson.id, /^[a-z][a-z0-9-]*$/);
      assert.ok(!ids.has(lesson.id), "IDの重複 " + lesson.id);
      ids.add(lesson.id);
      if (lesson.quizVersion !== undefined) {
        assert.ok(Number.isInteger(lesson.quizVersion) && lesson.quizVersion > 0);
      }
      assert.ok(Number.isInteger(lesson.minutes) && lesson.minutes > 0);
      for (const key of ["title", "question", "lead", "explain", "example", "point", "quiz", "why"]) {
        nonempty(lesson[key]);
      }
      assert.ok(lesson.rows.length >= 2);
      if (lesson.compare !== undefined) {
        nonempty(lesson.compare);
        assert.equal(new Set(lesson.rows.map(row => row[0])).size, lesson.rows.length);
      }
      for (const row of lesson.rows) {
        assert.equal(row.length, 2);
        row.forEach(nonempty);
      }
      const { options, correct, source, snippet } = lesson;
      assert.ok(options.length === 2 || options.length === 3);
      options.forEach(nonempty);
      assert.equal(new Set(options).size, options.length);
      assert.ok(Number.isInteger(correct) && correct >= 0 && correct < options.length);
      assert.ok(lesson.steps.length > 0);
      for (const step of lesson.steps) {
        assert.equal(step.length, 4);
        step.forEach(nonempty);
        assert.ok(Object.hasOwn(runs, step[0]), "実行例がありません " + step[0]);
      }
      assert.ok([undefined, "browser", "tlc"].includes(lesson.extra));
      const [path, section] = (source ?? runs[lesson.steps[0][0]].files[0]).split("#");
      const original = read(path);
      if (section) assert.ok(original.includes("## " + section), source);
      if (snippet !== undefined) {
        nonempty(snippet);
        assert.ok(original.includes(snippet), lesson.id + " の抜粋を " + path + " と照合してください");
      }
    }
  }
});

test("早見表には検査方法、結果、限界と、根拠を説明する記事がある", () => {
  const ids = new Set(chapters.flatMap(chapter => chapter.lessons.map(lesson => lesson.id)));
  assert.ok(topics.length);
  assert.equal(new Set(topics.map(topic => topic.task)).size, topics.length);
  for (const topic of topics) {
    assert.ok(ids.has(topic.id), "早見表のリンク先がありません " + topic.id);
    for (const key of ["task", "method", "result", "limit"]) nonempty(topic[key]);
  }
});

test("どの実行例も記事から読め、掲載した入力が実ファイルと一致する", () => {
  const lessons = chapters.flatMap(chapter => chapter.lessons);
  const ids = lessons.flatMap(lesson => lesson.steps.map(([id]) => id));
  assert.deepEqual(new Set(ids), new Set(Object.keys(runs)));
  for (const { command, status, output, files } of Object.values(runs)) {
    nonempty(command);
    nonempty(output);
    assert.ok([0, 1, 2].includes(status));
    assert.ok(files.length > 0);
    for (const path of files) assert.equal(sources[path], read(path), path);
    if (output.startsWith("{")) assert.doesNotThrow(() => JSON.parse(output));
  }
});
