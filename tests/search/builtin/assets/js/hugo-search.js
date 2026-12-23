// Hugo 内蔵検索（v0.172.0+）のクライアント。
// https://gohugo.io/methods/site/searchclient/ の例をもとに、PaperMod の検索ページの見た目に合わせている。
const input = document.querySelector('[data-search-client]');
const summary = document.getElementById('searchSummary');
const output = document.getElementById('searchResults');

if (input && output && summary) {
  const { createSearch } = await import(input.dataset.searchClient);
  const client = createSearch();

  let timer;
  let seq = 0;

  const render = (query, total, results) => {
    output.replaceChildren();
    summary.textContent = '';
    if (!query) return;

    summary.textContent = total
      ? `「${query}」の検索結果: ${total}件`
      : `「${query}」に一致する記事はありません`;

    for (const r of results) {
      const li = document.createElement('li');
      li.className = 'post-entry';
      const header = document.createElement('header');
      header.className = 'entry-header';
      header.textContent = r.title;
      li.append(header);
      if (r.snippet) {
        const p = document.createElement('div');
        p.className = 'entry-content';
        p.textContent = r.snippet;
        li.append(p);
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
      const { total, results } = await client.search(query, { limit: 20 });
      if (current === seq) render(query, total, results);
    } catch (err) {
      console.error(err);
      if (current === seq) summary.textContent = '検索に失敗しました（詳細はコンソール）';
    }
  };

  input.addEventListener('input', () => {
    clearTimeout(timer);
    timer = setTimeout(run, 150);
  });

  // ?q=キーワード で開いたら検索済みの状態にする
  // クライアントの読み込み中に入力された値も拾う
  const q = new URLSearchParams(location.search).get('q');
  if (q && !input.value) input.value = q;
  if (input.value.trim()) run();
  input.focus();
}
