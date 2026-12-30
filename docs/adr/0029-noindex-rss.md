# ADR-0029: RSSは配信を続け、X-Robots-Tag で検索の登録対象から外す

- ステータス: 採用
- 日付: 2026-12-31

## コンテキスト

Hugo はホーム・記事・タグなどのページごとに RSS（`index.xml`、約3,100本）を出力し、各ページの head から `rel="alternate"` でリンクしている。Google がこれを見つけ、`/tags/zimbra/index.xml` のようなタグ別RSSについて「インデックス登録に失敗した」と知らせてくる。RSS は購読用で、検索結果に載せる必要はない。

## 決定

`static/_headers` で、`index.xml` で終わるURLすべてに `X-Robots-Tag: noindex` を付ける。RSS そのものと head のリンクは残す。

`_headers` は Cloudflare Workers の静的アセットの機能で、Hugo が `public/` の直下にコピーしたものが読まれる。

## 結果・影響

- RSS の購読には影響しない。HTMLのページと `sitemap.xml` にはヘッダーが付かない
- Search Console から該当URLが消えるのではなく、Google が再クロールした後に「noindex タグによって除外されました」へ移る
- 名前が `index.xml` で終わるファイルを検索に載せたくなったら、この設定から外す必要がある

## 却下した代替案

- **タグ別RSSの出力をやめる** — 購読できなくなり、消したURLが404として報告される。RSSをなくす必要はないと判断した
- **robots.txt で `index.xml` をブロックする** — クロールが止まるので noindex も読まれず、「robots.txt によりブロックされました」という別の報告に変わる
