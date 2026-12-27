// サイト内検索（/search/）。Hugo 内蔵検索のクライアントを使う（ADR-0028）。
// https://gohugo.io/methods/site/searchclient/ の例をもとに、PaperMod の検索ページの見た目と操作に合わせている。
const LIMIT = 20;

const input = document.querySelector('[data-search-client]');
const summary = document.getElementById('searchSummary');
const output = document.getElementById('searchResults');

// 内蔵検索は日本語を2文字ずつに切って探すので、「ウォーズ」で「ウォーク」と「シリーズ」のある記事も当たる。
// 語ごとに引用符で囲み、その並びのまま出てくる記事だけに絞る。自分で囲まれた "..." はそのまま使う。
const quoteWords = (query) =>
  (query.match(/"[^"]+"|[^"\s]+/g) ?? [])
    .map((word) => (word.startsWith('"') ? word : `"${word}"`))
    .join(' ');

if (input && output && summary) {
  const { createSearch } = await import(input.dataset.searchClient);
  const client = createSearch();

  let timer;
  let seq = 0;

  const render = (query, total, results) => {
    output.replaceChildren();
    summary.textContent = '';
    if (!query) return;

    if (!total) {
      summary.textContent = `「${query}」に一致する記事はありません`;
    } else if (total > results.length) {
      summary.textContent = `「${query}」の検索結果: ${total}件中${results.length}件を表示`;
    } else {
      summary.textContent = `「${query}」の検索結果: ${total}件`;
    }

    for (const r of results) {
      const li = document.createElement('li');
      const title = document.createElement('div');
      title.textContent = r.title;
      li.append(title);
      if (r.snippet) {
        const snippet = document.createElement('div');
        snippet.className = 'result-snippet';
        snippet.textContent = r.snippet;
        li.append(snippet);
      }
      const a = document.createElement('a');
      a.className = 'entry-link';
      a.href = r.url;
      a.setAttribute('aria-label', r.title);
      li.append(a);
      output.append(li);
    }
  };

  const run = async () => {
    const query = input.value.trim();
    const current = ++seq;
    if (!query) {
      render('', 0, []);
      return;
    }
    try {
      const { total, results } = await client.search(quoteWords(query), { limit: LIMIT });
      if (current === seq) render(query, total, results);
    } catch (err) {
      console.error(err);
      if (current === seq) {
        output.replaceChildren();
        summary.textContent = '検索に失敗しました。ページを読み込み直してください';
      }
    }
  };

  input.addEventListener('input', () => {
    clearTimeout(timer);
    timer = setTimeout(run, 150);
  });

  // キー操作はテーマの検索と同じ: 上下で結果を移動、右で開く、Esc で消す
  document.addEventListener('keydown', (event) => {
    if (event.isComposing) return; // 日本語の変換中
    const active = document.activeElement;
    if (event.key === 'Escape') {
      clearTimeout(timer);
      input.value = '';
      run();
      input.focus();
      return;
    }
    const links = [...output.querySelectorAll('.entry-link')];
    const index = links.indexOf(active);
    if (!links.length || (index < 0 && active !== input)) return;
    if (event.key === 'ArrowDown') {
      event.preventDefault();
      links[Math.min(index + 1, links.length - 1)].focus();
    } else if (event.key === 'ArrowUp') {
      event.preventDefault();
      (links[index - 1] ?? input).focus();
    } else if (event.key === 'ArrowRight' && index >= 0) {
      active.click();
    }
  });

  // ?q=キーワード で開いたら検索済みの状態にする。読み込み中に入力された分も拾う
  const q = new URLSearchParams(location.search).get('q');
  if (q && !input.value) input.value = q;
  if (input.value.trim()) run();
  input.focus();
}
