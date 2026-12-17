import { chapters } from "./lessons.js";

const lessons = chapters.flatMap(chapter => chapter.lessons);
const main = document.querySelector("#main");
const menu = document.querySelector("#menu");
const contents = document.querySelector("#contents");
const progress = document.querySelector("#progress");
const storagePrefix = "j2l.guide.completed.v1.";
const num = n => String(n).padStart(2, "0");
const icon = name => `<svg class="icon" aria-hidden="true"><use href="#${name}"/></svg>`;
const link = lesson => `#/${lesson.id}`;

const completed = new Set();
function readProgress() {
  try {
    for (const { id } of lessons) {
      if (localStorage.getItem(storagePrefix + id) === "1") completed.add(id);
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

function lessonList(chapter) {
  return `<ul class="links">${chapter.lessons.map(lesson => {
    const done = completed.has(lesson.id);
    return `<li><a href="${link(lesson)}" ${location.hash === link(lesson) ? 'aria-current="page"' : ""}>
      <span class="number ${done ? "done" : ""}">${done ? icon("tick") + '<span class="sr">正解済み</span>' : num(lessons.indexOf(lesson) + 1)}</span>
      ${lesson.title}${icon("chevron")}</a></li>`;
  }).join("")}</ul>`;
}

function showMenu() {
  contents.innerHTML = `<a href="#/" class="home-link">トップページ</a>` +
    chapters.map((chapter, i) => `<section class="chapter-${i}">
      <h3><img src="./art/${chapter.art}.svg" alt="">第${i + 1}章　${chapter.title}</h3>
      ${lessonList(chapter)}</section>`).join("");
  menu.showModal();
  contents.scrollTop = 0;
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
        <p class="lead">日本語で書いた仕様は、どこまで確かめられる？<br>チケット購入を例に、Leanでの証明とテストの違いを<br class="wide">基礎から一つずつ学びます。</p>
        <div class="start">
          <a class="primary" href="${link(next ?? lessons[0])}">${label}${icon("arrow")}</a>
          <span class="time">${icon("clock")}全${lessons.length}記事・約${minutes}分</span>
        </div>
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
          ${lessonList(chapter)}</section>`).join("")}
      </div>
    </section>`;
  main.querySelector(".course-head button").addEventListener("click", showMenu);
}

function article(lesson) {
  const i = lessons.indexOf(lesson);
  const prev = lessons[i - 1];
  const next = lessons[i + 1];
  const chapter = chapters.find(c => c.lessons.includes(lesson));
  const index = chapters.indexOf(chapter);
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
        <h2>チケット購入の例</h2>
        <p>${lesson.example}</p>
        ${lesson.snippet ? '<figure><figcaption>日本語の仕様から抜粋</figcaption><pre><code></code></pre></figure>' : ""}
        <dl>${lesson.rows.map(([term, description]) => `<div><dt>${term}</dt><dd>${description}</dd></div>`).join("")}</dl>
        <section class="point"><h2>ここがポイント</h2><p>${lesson.point}</p></section>
        <section class="quiz" aria-labelledby="quiz-title">
          <h2 id="quiz-title">確認問題</h2>
          <p>${lesson.quiz}</p>
          <div class="options">${lesson.options.map((option, n) => `
            <button type="button"><span>${"ABC"[n]}</span>${option}</button>`).join("")}</div>
          <div role="status" id="answer"></div>
        </section>
        <a class="source" href="https://github.com/s4na/j2l/blob/main/${lesson.source}">参考資料をGitHubで読む ↗</a>
        <nav class="page-links" aria-label="記事の移動">
          <a class="back" href="${prev ? link(prev) : "#/"}">${icon("arrow")}${prev ? "前の記事" : "トップ"}</a>
          <a class="primary" href="${next ? link(next) : "#/"}">${next ? "次の記事へ" : "学習ステップに戻る"}${icon("arrow")}</a>
        </nav>
        <p class="storage">確認問題に正解すると、このブラウザに進み具合が保存されます。</p>
      </article>
      <aside>
        <img class="chapter-art" src="./art/${chapter.art}.svg" width="76" height="70" alt="">
        <h2>第${index + 1}章　${chapter.title}</h2>
        <nav aria-label="この章の記事">${lessonList(chapter)}</nav>
        <button type="button" aria-haspopup="dialog" aria-controls="menu">${icon("list")}すべての記事を見る</button>
      </aside>
    </div>`;
  if (lesson.snippet) main.querySelector("pre code").textContent = lesson.snippet;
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
      localStorage.setItem(storagePrefix + lesson.id, "1");
      readProgress();
    } catch {
      main.querySelector(".storage").textContent = "このブラウザでは保存できないため、ページを再読み込みすると今回の進み具合は失われます。";
    }
    updateProgress();
    main.querySelector("aside nav").innerHTML = lessonList(chapter);
  }));
}

function render() {
  menu.close();
  readProgress();
  updateProgress();
  const lesson = lessons.find(l => link(l) === location.hash);
  if (lesson) article(lesson);
  else home();
  document.title = (lesson ? lesson.title : "はじめての j2l") + "｜j2l 学習ガイド";
  main.focus({ preventScroll: true });
  window.scrollTo(0, 0);
}

window.addEventListener("hashchange", render);
render();
