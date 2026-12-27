// サイト内検索（/search/、Hugo内蔵検索）が合格基準を満たしているかの判定（ADR-0028）。
//
//   hugo --gc --minify --config hugo.yaml,tests/search/hugo.yaml -d /tmp/search-site
//   npm ci --prefix tests/search
//   SITE_DIR=/tmp/search-site npm run check --prefix tests/search
//
// 環境変数:
//   SITE_DIR     上のコマンドでビルドしたサイトの場所（必須）
//   CHROME_PATH  Chrome の実行ファイル（既定: インストール済みの Google Chrome）
//   REPORT       結果のMarkdownの書き出し先（既定: 画面に出すだけ）
//
// 基準を満たさない項目があっても終了コードは0。検索が使えなくなっていたら1。
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { gzipSync } from 'node:zlib';
import { chromium } from 'playwright-core';

// ---- 合格の線引き ----------------------------------------------------------

// 該当記事が10件以下の語。漏れは0件、関係ない記事の混入は入れ替え前の検索より少ないこと。
const RARE_WORDS = [
  '猫', '犬', 'アイブ', 'コンサート', 'ジブリ', 'ウォーズ', 'ペンギン', '君の名は',
  'シン・ゴジラ', '宇多田ヒカル', '東京国際フォーラム', 'Perfume', 'Lightroom',
];
// 該当記事が多い語。上位10件がすべて該当記事であること。
const COMMON_WORDS = ['渋谷', '映画館', '福岡', '櫻坂46', 'Mr.Children', 'iPhone'];
// 2語。上位10件がすべて、両方の語を含む記事であること。
const TWO_WORDS = ['渋谷 映画', '京都 ライブ'];
// どこにもない語。1件も出ないこと。
const NO_MATCH = ['zzqqxxvv', 'これはどこにもない文章です'];
// 記事のタイトル。その記事が先頭に出ること（最新の記事も加える）。
const TITLES = ['グーグーだって猫である', 'ジョニーアイブの本を読んだ'];

// 入れ替え前の検索（Fuse.js）で混ざっていた、関係ない記事（2026-12-28に測定、上位10件）
const OLD_NOISE = { words: 9, total: 51 };

const TOP = 10;
const MAX_OPEN_KB = 100;
const MAX_SEARCH_KB = 500;
// Core Web Vitals の INP で「良好」とされる上限
const MAX_BLOCK_MS = 200;
// スマホを想定して、CPUを4分の1の速さにして測る
const CPU_SLOWDOWN = 4;
// 上限を少し超えただけ（2倍以内）なら、たまたまの遅れかもしれないので測り直して短い方を採る
const RETRY_BLOCK_MS = MAX_BLOCK_MS * 2;

// ---- 測定 ------------------------------------------------------------------

const ORIGIN = 'https://blog.qli.jp';
const TIMEOUT = 15_000;
const SEARCH_PATH = '/search/';
const CONTENT_TYPES = {
  '.css': 'text/css',
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.wasm': 'application/wasm',
};

if (!process.env.SITE_DIR) throw new Error('SITE_DIR を指定する');
const SITE_DIR = path.resolve(process.env.SITE_DIR);

// 正解は、検索を通さずに全記事のタイトルと本文から数える。
// 「櫻坂 46」のような表記もあるので、空白と大文字小文字の違いは無視する。
const normalize = (text) => text.replace(/\s+/g, '').toLowerCase();
const posts = JSON.parse(await readFile(path.join(SITE_DIR, 'index.json'), 'utf8'))
  .filter((p) => /^\/\d{6}/.test(new URL(p.permalink).pathname))
  .map((p) => ({ title: p.title, url: p.permalink, text: normalize(p.title + '\n' + p.content) }));
const titleOf = new Map(posts.map((p) => [p.url, p.title]));
const answersFor = (query) => {
  const words = query.split(' ').map(normalize);
  return new Set(posts.filter((p) => words.every((w) => p.text.includes(w))).map((p) => p.url));
};
const newestTitle = posts[0].title;

const browser = await chromium.launch(
  process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : { channel: 'chrome' },
);

async function openSearch() {
  const context = await browser.newContext();
  const page = await context.newPage();
  const state = { page, bytes: 0, problems: [] };
  page.on('pageerror', (e) => state.problems.push(`JavaScriptのエラー: ${e.message}`));

  // 本番と同じURLにビルド結果を返す。外部（アクセス解析など）には繋がない。
  await page.route('**/*', async (route) => {
    const url = new URL(route.request().url());
    if (url.origin !== ORIGIN) return route.abort();
    let file = path.join(SITE_DIR, decodeURIComponent(url.pathname));
    if (url.pathname.endsWith('/')) file = path.join(file, 'index.html');
    let body;
    try {
      body = await readFile(file);
    } catch {
      state.problems.push(`ファイルがない: ${url.pathname}`);
      return route.fulfill({ status: 404, body: '' });
    }
    state.bytes += gzipSync(body).length;
    const contentType = CONTENT_TYPES[path.extname(file)] ?? 'application/octet-stream';
    return route.fulfill({ body, contentType });
  });

  await page.addInitScript(() => {
    window.longTasks = [];
    new PerformanceObserver((list) => {
      for (const entry of list.getEntries()) window.longTasks.push(entry.duration);
    }).observe({ type: 'longtask', buffered: true });
  });
  const cdp = await context.newCDPSession(page);
  await cdp.send('Emulation.setCPUThrottlingRate', { rate: CPU_SLOWDOWN });

  await page.goto(ORIGIN + SEARCH_PATH);
  await page.waitForLoadState('networkidle');
  await page.waitForTimeout(1500);
  state.openBytes = state.bytes;
  return state;
}

const shownUrls = (page) =>
  page.locator('#searchResults a.entry-link').evaluateAll((links) => links.map((a) => a.href));

const waitForResults = (page, present, timeout = TIMEOUT) =>
  page
    .waitForFunction(
      (want) => (document.querySelector('#searchResults a.entry-link') !== null) === want,
      present,
      { timeout },
    )
    .then(() => true, () => false);

async function search(state, query, expectResults = true) {
  const { page } = state;
  await page.fill('#searchInput', '', { timeout: TIMEOUT });
  if (!(await waitForResults(page, false))) state.problems.push('入力を消しても結果が消えない');
  await page.evaluate(() => { window.longTasks.length = 0; });
  state.bytes = 0;
  await page.fill('#searchInput', query);
  await waitForResults(page, true, expectResults ? 5000 : 3000);
  await page.waitForTimeout(300);
  return {
    urls: await shownUrls(page),
    bytes: state.bytes,
    block: await page.evaluate(() => Math.max(0, ...window.longTasks)),
  };
}

async function measure() {
  const queries = [...RARE_WORDS, ...COMMON_WORDS, ...TWO_WORDS, ...NO_MATCH, ...TITLES, newestTitle.slice(0, 64)];
  const results = new Map();
  const problems = [];
  let openBytes = Infinity;
  for (let round = 0; round < 2; round++) {
    const state = await openSearch();
    openBytes = Math.min(openBytes, state.openBytes);
    for (const query of queries) {
      const r = await search(state, query, answersFor(query).size > 0);
      const prev = results.get(query);
      results.set(query, prev ? { ...prev, block: Math.min(prev.block, r.block) } : r);
    }
    if (round === 0) {
      const { urls } = await search(state, TITLES[0]);
      if (urls.length === 0) {
        state.problems.push('検索しても結果が出ない');
      } else {
        await state.page.locator('#searchResults a.entry-link').first().click();
        const opened = await state.page.waitForURL(urls[0], { timeout: TIMEOUT }).then(() => true, () => false);
        if (!opened || (await state.page.locator('.post-title').count()) === 0) {
          state.problems.push('結果をクリックしても記事が開かない');
        }
      }
    }
    problems.push(...state.problems);
    await state.page.context().close();
    const slowest = Math.max(...[...results.values()].map((r) => r.block));
    if (slowest <= MAX_BLOCK_MS || slowest > RETRY_BLOCK_MS) break;
  }
  return { results, openBytes, problems: [...new Set(problems)] };
}

// ---- 判定 ------------------------------------------------------------------

const kb = (bytes) => Math.round(bytes / 1024);
const list = (items) => items.join('、');

// 混入する語の数と合計件数の両方が、入れ替え前の検索より少なければ合格。上位10件で比べる
function judgeNoise({ results }) {
  const noisy = RARE_WORDS.flatMap((w) => {
    const answers = answersFor(w);
    const count = results.get(w).urls.slice(0, TOP).filter((u) => !answers.has(u)).length;
    return count > 0 ? [{ w, count }] : [];
  });
  const total = noisy.reduce((sum, { count }) => sum + count, 0);
  return {
    ok: noisy.length < OLD_NOISE.words && total < OLD_NOISE.total,
    detail: total ? `${noisy.length}語で計${total}件（${list(noisy.map(({ w, count }) => `${w} ${count}件`))}）` : '混入なし',
  };
}

function judge(measured) {
  const { results, openBytes, problems } = measured;
  const urls = (query) => results.get(query).urls;

  const missing = RARE_WORDS.flatMap((w) => {
    const answers = answersFor(w);
    const want = Math.min(TOP, answers.size);
    const got = urls(w).filter((u) => answers.has(u)).length;
    return got < want ? [`${w} ${want}件中${got}件`] : [];
  });
  const offTarget = (words) => words.flatMap((w) => {
    const answers = answersFor(w);
    const want = Math.min(TOP, answers.size);
    const got = urls(w).slice(0, TOP).filter((u) => answers.has(u)).length;
    return got < want ? [`${w} 上位${want}件中${got}件`] : [];
  });
  const shouldBeEmpty = NO_MATCH.filter((w) => urls(w).length > 0);
  const notFirst = [...TITLES, newestTitle].filter(
    (t) => titleOf.get(urls(t.slice(0, 64))[0]) !== t,
  );
  const all = [...results.entries()];
  const [heavyWord, heavy] = all.reduce((a, b) => (b[1].bytes > a[1].bytes ? b : a));
  const [slowWord, slow] = all.reduce((a, b) => (b[1].block > a[1].block ? b : a));

  const zero = (bad, good) => ({ ok: bad.length === 0, detail: bad.length ? list(bad) : good });
  return [
    zero(missing, '漏れなし'),
    judgeNoise(measured),
    zero(offTarget(COMMON_WORDS), 'すべて該当'),
    zero(offTarget(TWO_WORDS), 'すべて該当'),
    zero(shouldBeEmpty, '0件'),
    zero(notFirst, 'すべて先頭'),
    { ok: openBytes <= MAX_OPEN_KB * 1024, detail: `${kb(openBytes)}KB` },
    { ok: heavy.bytes <= MAX_SEARCH_KB * 1024, detail: `最大${kb(heavy.bytes)}KB（${heavyWord}）` },
    { ok: slow.block <= MAX_BLOCK_MS, detail: `最大${Math.round(slow.block)}ミリ秒（${slowWord}）` },
    zero(problems, '問題なし'),
  ];
}

const CRITERIA = [
  `該当記事が少ない語（${RARE_WORDS.length}語）で、記事が漏れない`,
  `同じ語で、関係ない記事の混入が入れ替え前の検索（${OLD_NOISE.words}語で計${OLD_NOISE.total}件）より少ない（上位${TOP}件）`,
  `よくある語（${COMMON_WORDS.length}語）で、上位${TOP}件がすべて該当記事`,
  `2語で検索すると、上位${TOP}件がすべて両方の語を含む`,
  'どこにもない語では0件',
  '記事のタイトルで検索すると、その記事が先頭（最新の記事も含む）',
  `検索ページを開くときの通信が${MAX_OPEN_KB}KB以下`,
  `検索1回の通信が${MAX_SEARCH_KB}KB以下`,
  `検索中に画面が固まる時間が${MAX_BLOCK_MS}ミリ秒以下（スマホ想定）`,
  '結果から記事が開き、エラーが出ない',
];

const results = judge(await measure());
await browser.close();

const passed = results.filter((r) => r.ok).length;
const generator = (await readFile(path.join(SITE_DIR, 'index.html'), 'utf8')).match(/Hugo [\d.]+/)?.[0] ?? 'Hugo';
const cell = ({ ok, detail }) => `${ok ? '合格' : '不合格'}: ${detail}`.replaceAll('|', '\\|');
const report = [
  `## サイト内検索の合格判定（${generator}）`,
  '',
  passed === CRITERIA.length
    ? `合格。${CRITERIA.length}項目すべてを満たした。`
    : `不合格。${CRITERIA.length}項目中${passed}項目を満たした。`,
  '',
  '| 基準 | 結果 |',
  '|---|---|',
  ...CRITERIA.map((c, i) => `| ${i + 1}. ${c} | ${cell(results[i])} |`),
  '',
].join('\n');

console.log(report);
if (process.env.REPORT) await writeFile(process.env.REPORT, report);

if (!results.at(-1).ok) {
  console.error('サイト内検索が正しく動いていない');
  process.exitCode = 1;
}
