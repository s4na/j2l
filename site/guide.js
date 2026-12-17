import { runs, sources } from "./runs.js";
import { chapters, topics } from "./lessons.js";

const lessons = chapters.flatMap(chapter => chapter.lessons);
const main = document.querySelector("#main");
const menu = document.querySelector("#menu");
const contents = document.querySelector("#contents");
const search = document.querySelector("#search");
const progress = document.querySelector("#progress");
const storageKey = ({ id, quizVersion = 1 }) => `j2l.guide.completed.v${quizVersion}.${id}`;
const num = n => String(n).padStart(2, "0");
const icon = name => `<svg class="icon" aria-hidden="true"><use href="#${name}"/></svg>`;
const link = lesson => `#/${lesson.id}`;
const scopeLink = `<a class="scope-link" href="#/scope">j2lでできることと限界${icon("arrow")}</a>`;

const completed = new Set();
function readProgress() {
  try {
    for (const lesson of lessons) {
      if (localStorage.getItem(storageKey(lesson)) === "1") completed.add(lesson.id);
    }
  } catch {
    // Private or restricted browsers can still keep progress for this page.
  }
}

function updateProgress() {
  progress.innerHTML = `<span>確認問題の正解数</span><progress aria-label="確認問題の正解数"
    max="${lessons.length}" value="${completed.size}"></progress>
    <b>${completed.size}</b> / ${lessons.length}`;
}

function lessonList(items) {
  return `<ul class="links">${items.map(lesson => {
    const done = completed.has(lesson.id);
    return `<li><a href="${link(lesson)}" ${location.hash === link(lesson) ? 'aria-current="page"' : ""}>
      <span class="number ${done ? "done" : ""}">${done ? icon("tick") + '<span class="sr">正解済み</span>' : num(lessons.indexOf(lesson) + 1)}</span>
      ${lesson.title}${icon("chevron")}</a></li>`;
  }).join("")}</ul>`;
}

function filterContents() {
  const term = search.value.trim().toLowerCase();
  const results = chapters.map((chapter, i) => {
    const matches = chapter.lessons.filter(lesson =>
      [chapter.title, lesson.title, lesson.question, lesson.lead, lesson.explain,
        lesson.example, ...lesson.rows.flat(), lesson.point, ...lesson.steps.flat(),
        ...lesson.steps.map(([id]) => runs[id].command)].join(" ").toLowerCase().includes(term));
    if (!matches.length) return "";
    return `<section class="chapter-${i}">
      <h3><img src="./art/${chapter.art}.svg" alt="">第${i + 1}章　${chapter.title}</h3>
      ${lessonList(matches)}</section>`;
  }).join("");
  contents.innerHTML = term ? results || '<p role="status">該当する記事がありません。</p>'
    : `<a href="#/" class="home-link">トップページ</a>${scopeLink}${results}`;
  contents.scrollTop = 0;
}

search.addEventListener("input", filterContents);
function showMenu() {
  search.value = "";
  filterContents();
  menu.showModal();
  contents.querySelector('[aria-current]')?.scrollIntoView({ block: "nearest" });
}

document.querySelector("#open").addEventListener("click", showMenu);
menu.addEventListener("click", event => {
  const target = event.target;
  if (target.closest("a,button") || (target === menu && event.clientX >= menu.getBoundingClientRect().right)) {
    menu.close();
  }
});

function home() {
  const next = lessons.find(l => !completed.has(l.id));
  const label = !completed.size ? "最初の記事を読む" : next ? "続きから読む" : "最初から復習する";
  const minutes = lessons.reduce((sum, lesson) => sum + lesson.minutes, 0);
  main.innerHTML = `
    <section class="hero">
      <div class="intro">
        <p class="eyebrow">JAPANESE TO LEAN</p>
        <h1>はじめての <span>j2l</span></h1>
        <p class="lead">雨なら傘を持って出る。逆も言える？<br>暮らしの疑問からネットスーパーの注文まで、<br class="wide">日本語の仕様と実行結果を一緒に読みます。</p>
        <div class="start">
          <a class="primary" href="${link(next ?? lessons[0])}">${label}${icon("arrow")}</a>
          <span class="time">${icon("clock")}全${lessons.length}記事・約${minutes}分</span>
        </div>
        ${scopeLink}
      </div>
      <img class="hero-art" width="540" height="390" src="./art/book.svg" alt="">
    </section>
    <section class="course">
      <div class="course-head"><h2>学習ステップ</h2>
        <button type="button" aria-haspopup="dialog" aria-controls="menu">${icon("list")}記事一覧</button>
      </div>
      <div class="grid">
        ${chapters.map((chapter, i) => `<section class="chapter chapter-${i}">
          <a class="chapter-title" href="${link(chapter.lessons[0])}">
            <div><span>CHAPTER ${num(i + 1)}</span><h3>${chapter.title}</h3></div>
            <img src="./art/${chapter.art}.svg" width="76" height="70" alt="">
          </a>
          ${lessonList(chapter.lessons)}</section>`).join("")}
      </div>
    </section>`;
  main.querySelector(".course-head button").addEventListener("click", showMenu);
}

function scope() {
  main.innerHTML = `
    <section class="scope">
      <nav class="crumb" aria-label="現在地"><a href="#/">トップ</a>${icon("chevron")}早見表</nav>
      <h1>j2lでできることと限界</h1>
      <p>日本語で書いたルールを調べるときと、アプリを動かして結果を調べるときでは、分かることが違います。知りたいことから記事を選んでください。</p>
      <div class="topics">${topics.map(topic => {
        const lesson = lessons.find(item => item.id === topic.id);
        return `<section>
          <h2>${topic.task}</h2>
          <p class="method">${topic.method}</p>
          <p>${topic.result}</p>
          <p class="limit"><b>限界と前提</b>${topic.limit}</p>
          <a href="${link(lesson)}">${lesson.title}${icon("arrow")}</a>
        </section>`;
      }).join("")}</div>
      <a class="back" href="#/">${icon("arrow")}学習ステップに戻る</a>
    </section>`;
}

function comparison(lesson) {
  if (!lesson.compare) {
    return `<dl>${lesson.rows.map(([term, description]) => `<div><dt>${term}</dt><dd>${description}</dd></div>`).join("")}</dl>`;
  }
  return `<fieldset class="compare">
    <legend>${lesson.compare}</legend>
    <div>${lesson.rows.map(([term], i) => `<label>
      <input type="radio" name="scenario" value="${i}" ${i === 0 ? "checked" : ""}>${term}</label>`).join("")}
    </div>
    <output aria-live="polite">${lesson.rows[0][1]}</output>
    <p>教材の例を切り替えて表示します。ここではj2lを実行していません。</p>
  </fieldset>`;
}

const repo = "https://github.com/s4na/j2l";
const escapeCode = text => text.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
const fileTypes = {
  j2l: "日本語の仕様", lean: "手書きのLean", ts: "TypeScript", mjs: "JavaScript",
  go: "Go", json: "入力データ", txt: "入力する文章"
};

function fileType(path) {
  if (path.endsWith(".lean.txt")) return "Leanの実行用コード";
  return fileTypes[path.split(".").at(-1)];
}

function codeFile(path, repeated) {
  const code = sources[path].trimEnd();
  const show = !repeated && code.split("\n").length <= 24;
  return `<details class="code-file" ${show ? "open" : ""}>
    <summary>${fileType(path)}<span>${path.split("/").at(-1)}</span></summary>
    <pre><code>${escapeCode(code)}</code></pre>
    <a href="${repo}/blob/main/${path}">ファイルを開く ↗</a>
  </details>`;
}

function terminal({ command, output, status, label }) {
  const code = status === undefined ? "" : `<span class="exit-${status}">終了コード ${status}</span>`;
  const text = output.startsWith("{") ? JSON.stringify(JSON.parse(output), null, 2) : output;
  return `<figure class="command">
    <figcaption>実行コマンド<button type="button" aria-live="polite">コピー</button></figcaption>
    <pre><code>${escapeCode(command)}</code></pre>
  </figure>
  <figure class="result">
    <figcaption>${label ?? "実行結果"}${code}</figcaption>
    <pre tabindex="0"><code>${escapeCode(text)}</code></pre>
  </figure>`;
}

function additionalCheck(extra) {
  if (!extra) return "";
  const browser = extra === "browser";
  const check = browser ? {
    command: "cd examples/demo-go-app\nnode --test --test-name-pattern=アイス購入の再開 e2e.test.ts\nJ2L_STORY_API=rails node --test --test-name-pattern=アイス購入の再開 e2e.test.ts",
    output: "バニラアイス Go 実行確認 4 経路\nバニラアイス Rails 実行確認 4 経路"
  } : {
    command: "bin/j2l verify examples/guide/elevator.j2l tlc",
    output: "Quint / tlc　不変条件・事後条件・常にいずれ\n[ok] No violation found"
  };
  return `<section class="run">
    <h2>${browser ? "実際の注文画面とDBで確かめる" : "TLCで調べる"}</h2>
    <p>${browser ? "テスト用の注文画面からGoとRailsの各アプリに注文を送り、画面とDBを調べます。経路ごとに注文番号を照合してから、番号をAに置き換えて上の記録と比較します。" : "エレベーターの仕様をQuintの形式に変換し、すべての呼び出しにいずれ応えるかをTLCで調べます。"}</p>
    ${terminal({ ...check, label: "テスト成功時の出力から抜粋" })}
    <a class="source" href="${repo}/actions/workflows/verify.yml">GitHub Actionsのテスト結果を見る ↗</a>
  </section>`;
}

function walkthrough(lesson) {
  const seen = new Set();
  const sections = lesson.steps.map(([id, heading, before, after]) => {
    const run = runs[id];
    const files = run.files.map(path => codeFile(path, seen.has(path))).join("");
    run.files.forEach(path => seen.add(path));
    return `<section class="run">
      <h2>${heading}</h2>
      <p>${before}</p>
      ${files}
      ${terminal(run)}
      <p>${after}</p>
    </section>`;
  });
  return `<div class="instructions">
    <p>ここでは実行済みの結果を読みます。自分で試すときは、環境を準備してリポジトリの直下から実行してください。</p>
    <a href="${repo}/tree/main/examples/guide">準備と結果の読み方 ↗</a>
    <a href="${repo}/actions/workflows/pages.yml">実行例の検査履歴 ↗</a>
  </div>${sections.join("")}${additionalCheck(lesson.extra)}`;
}

async function copyCommand(event) {
  const button = event.currentTarget;
  const command = button.closest("figure").querySelector("code");
  try {
    await navigator.clipboard.writeText(command.textContent);
    button.textContent = "コピーしました";
  } catch {
    window.getSelection().selectAllChildren(command);
    button.textContent = "選択しました";
  }
  setTimeout(() => { button.textContent = "コピー"; }, 2400);
}

function article(lesson) {
  const i = lessons.indexOf(lesson);
  const prev = lessons[i - 1];
  const next = lessons[i + 1];
  const chapter = chapters.find(c => c.lessons.includes(lesson));
  const index = chapters.indexOf(chapter);
  const [path, section] = (lesson.source ?? runs[lesson.steps[0][0]].files[0]).split("#");
  const anchor = section ? "#" + section.toLowerCase().replaceAll(" ", "-") : "";
  main.innerHTML = `
    <div class="reader chapter-${index}">
      <article>
        <nav class="crumb" aria-label="現在地">
          <a href="#/">トップ</a>${icon("chevron")}第${index + 1}章　${chapter.title}
        </nav>
        <div class="article-meta"><span>${num(i + 1)}　${lesson.title}</span>
          <span class="time">${icon("clock")}約${lesson.minutes}分</span></div>
        <h1>${lesson.question}</h1>
        <p>${lesson.lead}</p>
        <p>${lesson.explain}</p>
        <h2>場面を整理する</h2>
        <p>${lesson.example}</p>
        ${lesson.snippet ? `<figure class="excerpt"><figcaption>${fileType(path)}から抜粋</figcaption><pre><code></code></pre></figure>` : ""}
        ${comparison(lesson)}
        ${walkthrough(lesson)}
        <section class="point"><h2>ここまでで分かることと限界</h2><p>${lesson.point}</p></section>
        <section class="quiz" aria-labelledby="quiz-title">
          <h2 id="quiz-title">確認問題</h2>
          <p>${lesson.quiz}</p>
          <div class="options">${lesson.options.map((option, n) => `
            <button type="button"><span>${"ABC"[n]}</span>${option}</button>`).join("")}</div>
          <div role="status" id="answer"></div>
        </section>
        <div class="references"><a class="source" href="https://github.com/s4na/j2l/blob/main/${path}${anchor}">参考資料をGitHubで読む ↗</a>${scopeLink}</div>
        ${next ? `<a class="next-question" href="${link(next)}"><b>次の問い</b>${next.question}</a>` : ""}
        <nav class="page-links" aria-label="記事の移動">
          <a class="back" href="${prev ? link(prev) : "#/"}">${icon("arrow")}${prev ? "前の記事" : "トップ"}</a>
          <a class="primary" href="${next ? link(next) : "#/"}">${next ? "次の記事へ" : "学習ステップに戻る"}${icon("arrow")}</a>
        </nav>
        <p class="storage">確認問題に正解すると、このブラウザに進み具合が保存されます。</p>
      </article>
      <aside>
        <img class="chapter-art" src="./art/${chapter.art}.svg" width="76" height="70" alt="">
        <h2>第${index + 1}章　${chapter.title}</h2>
        <nav aria-label="この章の記事">${lessonList(chapter.lessons)}</nav>
        <button type="button" aria-haspopup="dialog" aria-controls="menu">${icon("list")}すべての記事を見る</button>
      </aside>
    </div>`;
  main.querySelectorAll(".command button").forEach(button => button.addEventListener("click", copyCommand));
  if (lesson.snippet) main.querySelector(".excerpt code").textContent = lesson.snippet;
  main.querySelector(".compare")?.addEventListener("change", event => {
    main.querySelector("output").textContent = lesson.rows[event.target.value][1];
  });
  main.querySelector("aside button").addEventListener("click", showMenu);
  const buttons = main.querySelectorAll(".options button");
  const answer = main.querySelector("#answer");
  buttons.forEach((button, n) => button.addEventListener("click", () => {
    buttons.forEach(b => b.classList.remove("right", "wrong"));
    const correct = n === lesson.correct;
    button.classList.add(correct ? "right" : "wrong");
    answer.innerHTML = `<strong>${correct ? "正解です" : "もう一度考えてみましょう"}</strong>${lesson.why}`;
    if (!correct) return;
    completed.add(lesson.id);
    try {
      // Keep a separate key so another tab cannot overwrite this answer.
      localStorage.setItem(storageKey(lesson), "1");
      readProgress();
    } catch {
      main.querySelector(".storage").textContent = "このブラウザでは保存できないため、ページを再読み込みすると今回の進み具合は失われます。";
    }
    updateProgress();
    main.querySelector("aside nav").innerHTML = lessonList(chapter.lessons);
  }));
}

function render() {
  menu.close();
  readProgress();
  updateProgress();
  const lesson = lessons.find(l => link(l) === location.hash);
  const overview = location.hash === "#/scope";
  if (overview) scope();
  else if (lesson) article(lesson);
  else home();
  document.title = (lesson?.title ?? main.querySelector("h1").textContent) + "｜j2l 学習ガイド";
  main.focus({ preventScroll: true });
  window.scrollTo(0, 0);
}

window.addEventListener("hashchange", render);
render();
