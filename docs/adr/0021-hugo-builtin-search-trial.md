# ADR-0021: Hugo v0.172 の内蔵検索を /search-hugo/ で試験導入し、Fuse.js 版の /search/ は残す

- ステータス: 採用（試験中）
- 日付: 2026-12-12

## コンテキスト

Hugo v0.172.0 で内蔵の静的検索（`search` 設定と `site.SearchClient`）が入った。公式ドキュメント上も experimental 扱いで、設定やJSクライアントのAPIは今後変わりうる。

現行の検索は PaperMod の Fuse.js 版（`/search/`、`params.fuseOpts`、ホームの JSON 出力 `index.json`）。`index.json` は約5.2MBあり、検索ページを開くと全部を読み込む。

Hugo を 0.171.2 → 0.172.1 に上げても、出力の差分は `<meta name=generator>` のバージョン表記だけだった（本番と同じ `hugo --gc --minify` で比較）。

## 決定

- Hugo を 0.172.1 に上げる（`build.sh` と `medium-import.yml`）
- `hugo.yaml` で `search.enable: true`、索引対象は `/posts` 配下の `kind: page` のみ。`fields` などは既定値
- 試験ページ `content/search-hugo.md`（レイアウト `layouts/search-hugo.html`、JS `assets/js/hugo-search.js`）を追加する。メニューには載せない
- Fuse.js 版の `/search/` と `fuseOpts`、JSON 出力はそのまま残し、比較できるようにする

## 結果・影響

日本語での確認結果（hugo server と本番ビルドの両方で確認）:

- `meta.json` の analyzer は `none:none:v1`。日本語用の形態素解析はなく、CJK は2文字単位（バイグラム）で照合しているとみられる
- 2文字の語（渋谷・東京・写真・カメラ・映画館など）はヒット件数が本文の grep 件数と一致した
- 3文字以上のカタカナ語は、どれかのバイグラムが合えばヒットするので件数が水増しされる（「アイブ」が「ライブ」で、「ウォーズ」が「ウォーク」「シリーズ」で当たる）。完全一致の記事は上位に来る
- ダブルクォートで囲むとフレーズ一致になり、件数が grep と一致する（`"アイブ"` → 1件）
- 中黒入りの語（ナオト・インティライミ等）も引ける
- 索引は `public/_search/` に約12MB・159ファイル。1回の検索で読むのは数十〜数百KB（初回は `meta.json` 込み）
- 本番ビルドでは索引ファイル名にハッシュが付く。古い索引ファイルは自動では消えない（公式ドキュメントより）。Cloudflare のビルドは毎回クリーンな環境なので現状は問題にならない

本採用する場合は、`/search/` の置き換え、`index.json` 出力と `fuseOpts` の削除、キャッシュヘッダーの設定を別途検討する。

## 却下した代替案

- **`/search/` をいきなり置き換える** — experimental で日本語の挙動も未知数だったため、まず並べて比較する
- **PaperMod の `search.html` をオーバーライドする** — Fuse.js 版と比較できなくなる
