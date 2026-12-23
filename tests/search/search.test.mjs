// サイト内検索の受け入れテスト（ADR-0027）。
//
// ビルド済みの public/ をブラウザで開き、実際に検索ワードを入力して結果を確かめる。
// 検索エンジンの内部には触れないので、検索の実装を入れ替えても同じテストを使える。
//
//   hugo --gc --minify
//   npm ci --prefix tests/search
//   npm test --prefix tests/search
//
// 環境変数:
//   SITE_DIR     ビルド済みサイトの場所（既定: リポジトリの public/）
//   SEARCH_PATH  検索ページのパス（既定: /search/）
//   CHROME_PATH  Chrome の実行ファイル（既定: インストール済みの Google Chrome）
import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright-core';

const ORIGIN = 'https://blog.qli.jp';
const SITE_DIR = path.resolve(
  process.env.SITE_DIR || fileURLToPath(new URL('../../public', import.meta.url)),
);
const SEARCH_PATH = process.env.SEARCH_PATH || '/search/';
const TIMEOUT = 15_000;

// 検索ワードと、結果に必ず出てほしい記事のタイトル。
// 該当記事が少ない語だけを使う。多い語は並び順しだいで表示件数の外に出るため。
// 無関係な記事が一緒に出るのは今の検索の既知の弱点なので、ここでは失敗にしない。
const MUST_FIND = [
  { word: '君の名は', kind: '本文だけにある語', titles: ['End of the year, 2016'] },
  { word: 'シン・ゴジラ', kind: '記号入りのカタカナ', titles: ['End of the year, 2016'] },
  { word: '東京国際フォーラム', kind: '漢字とカタカナ', titles: ['Salyu Tour 2012 photogenic', '音楽の旅'] },
  { word: 'グーグーだって猫である', kind: '記事のタイトル', titles: ['グーグーだって猫である'] },
  { word: '猫', kind: '1文字', titles: ['グーグーだって猫である'] },
  { word: 'Perfume', kind: '英字', titles: ['映画 モテキ'] },
  { word: 'perfume', kind: '小文字の英字', titles: ['映画 モテキ'] },
];

// 該当記事が多い語。上位3件の記事に、その語が実際に書かれていること。
const TOP_RESULTS = 3;
const MUST_BE_RELEVANT = ['渋谷', '映画館', 'アビスパ福岡', 'Mr.Children', 'iPhone', 'Apple Watch'];

const CONTENT_TYPES = {
  '.css': 'text/css',
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.wasm': 'application/wasm',
};

let browser;
let page;
const problems = [];

// 本番と同じURLへのアクセスに public/ の中身を返す。外部（アクセス解析など）には繋がない。
async function serveSite(route) {
  const url = new URL(route.request().url());
  if (url.origin !== ORIGIN) return route.abort();

  let file = path.join(SITE_DIR, decodeURIComponent(url.pathname));
  if (url.pathname.endsWith('/')) file = path.join(file, 'index.html');
  try {
    const body = await readFile(file);
    const contentType = CONTENT_TYPES[path.extname(file)] ?? 'application/octet-stream';
    return await route.fulfill({ body, contentType });
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    problems.push(`ファイルがない: ${url.pathname}`);
    return route.fulfill({ status: 404, body: '' });
  }
}

const results = () =>
  page.locator('#searchResults a.entry-link').evaluateAll((links) =>
    links.map((a) => ({ title: a.getAttribute('aria-label'), url: a.href })),
  );

const waitForResults = (present) =>
  page.waitForFunction(
    (want) => (document.querySelectorAll('#searchResults a.entry-link').length > 0) === want,
    present,
    { timeout: TIMEOUT },
  );

async function clearSearch() {
  await page.fill('#searchInput', '');
  await waitForResults(false);
}

async function search(word) {
  await clearSearch();
  await page.fill('#searchInput', word);
  await waitForResults(true).catch(() => {
    assert.fail(`「${word}」の検索結果が1件も出ない`);
  });
  return results();
}

// 記事のタイトルと本文
async function articleText(url) {
  const html = await readFile(
    path.join(SITE_DIR, decodeURIComponent(new URL(url).pathname), 'index.html'),
    'utf8',
  );
  return page.evaluate((source) => {
    const doc = new DOMParser().parseFromString(source, 'text/html');
    return ['.post-title', '.post-content']
      .map((selector) => doc.querySelector(selector)?.textContent ?? '')
      .join('\n');
  }, html);
}

before(async () => {
  browser = await chromium.launch(
    process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : { channel: 'chrome' },
  );
  page = await browser.newPage();
  page.on('pageerror', (error) => problems.push(`JavaScriptのエラー: ${error.message}`));
  await page.route('**/*', serveSite);
  await page.goto(ORIGIN + SEARCH_PATH);

  // 索引の読み込みが終わる前の入力は無視されるので、最初の結果が出るまで入力し直す
  const deadline = Date.now() + TIMEOUT;
  while ((await results()).length === 0) {
    assert.ok(
      Date.now() < deadline,
      ['検索ページが動いていない（結果が1件も出ない）', ...problems].join('\n'),
    );
    await page.fill('#searchInput', '', { timeout: TIMEOUT });
    await page.fill('#searchInput', 'iPhone');
    await page.waitForTimeout(1000);
  }
});

after(() => browser?.close());

for (const { word, kind, titles } of MUST_FIND) {
  test(`「${word}」（${kind}）で目当ての記事が見つかる`, async () => {
    const found = (await search(word)).map((r) => r.title);
    for (const title of titles) {
      assert.ok(found.includes(title), `「${title}」が出ない。出た結果: ${found.join(' / ')}`);
    }
  });
}

for (const word of MUST_BE_RELEVANT) {
  test(`「${word}」の上位${TOP_RESULTS}件に、その語が書かれている`, async () => {
    const top = (await search(word)).slice(0, TOP_RESULTS);
    assert.equal(top.length, TOP_RESULTS, `結果が${top.length}件しかない`);
    for (const { title, url } of top) {
      const text = await articleText(url);
      assert.ok(
        text.toLowerCase().includes(word.toLowerCase()),
        `「${title}」に「${word}」が書かれていない`,
      );
    }
  });
}

test('いちばん新しい記事がタイトルで見つかる', async () => {
  const html = await readFile(path.join(SITE_DIR, 'posts/index.html'), 'utf8');
  const newest = await page.evaluate((source) => {
    const doc = new DOMParser().parseFromString(source, 'text/html');
    const entry = doc.querySelector('.post-entry');
    return {
      title: entry.querySelector('.entry-header').textContent.trim(),
      path: new URL(entry.querySelector('a.entry-link').getAttribute('href'), location.href).pathname,
    };
  }, html);
  // 検索欄は64文字まで
  const found = await search(newest.title.slice(0, 64));
  assert.ok(
    found.some((r) => new URL(r.url).pathname === newest.path),
    `「${newest.title}」が出ない。出た結果: ${found.map((r) => r.title).join(' / ')}`,
  );
});

test('どこにもない語では結果が出ず、入力を消すと結果も消える', async () => {
  await search('iPhone');
  await page.fill('#searchInput', 'zzqqxxvv');
  await waitForResults(false).catch(async () => {
    const found = (await results()).map((r) => r.title);
    assert.fail(`どこにもない語なのに結果が出る: ${found.join(' / ')}`);
  });
  await search('iPhone');
  await clearSearch();
});

test('結果をクリックすると、その記事が開く', async () => {
  const [first] = await search('グーグーだって猫である');
  await page.locator('#searchResults a.entry-link').first().click();
  await page.waitForURL(first.url, { timeout: TIMEOUT });
  assert.equal((await page.locator('.post-title').innerText()).trim(), first.title);
  await page.goBack();
});

test('検索ページでエラーが起きていない', () => {
  assert.deepEqual(problems, []);
});
