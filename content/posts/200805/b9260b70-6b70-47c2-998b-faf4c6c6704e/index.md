---
title: サードパーティに影響を与えそうなMac OS X 10.5.3
date: "2008-05-29T09:25:03.000Z"
tags: ["mac-os-x", "spanning-sync", "address-book"]
slug: "b9260b70-6b70-47c2-998b-faf4c6c6704e"
---
Leopardはおそらく今までで爆発的に売れているバージョンな訳ですが、さまざまな細かいバグも残っていました。それ故、リリース後も開発は続けられていたわけですが、ついに本格的なバグつぶしアップデートでもある10.5.3([概要記事](https://web.archive.org/web/20080828103354/http://support.apple.com/kb/HT1141))がリリースされました。

10.5.3の最大のポイントは、アドレス帳です。なんとYahoo!MailやGmailのアドレス帳と同期できるようになりました。これは3G iPhoneへの序章なのでしょうか？

これに対してビックリしているのが、Spanning Sync。Spanning SyncはiCalとgoogle Calendarの同期ツールなのですが、次のバージョンである2.0にて、Address bookとGmail連絡先との同期に対応することになっていて、現在public betaで鋭意開発中でした。[ファーストインプレッション](https://web.archive.org/web/20080829172541/http://blog.spanningsync.com/2008/05/apple-releases.html)をブログにて報告するとのことなのですが、Spanning Syncのロードマップに変更が生じるのかどうなのかは注目したいと思っています。

なお、アドレス帳の同期を実施してみましたが、.Mac Syncと同じタイミングで同期を行うようになっているようです。整合性確認なども.Mac Syncのおなじみの方法となっています。

追記(5/30 19:15)：他のブログ記事をみていると、”iPhone/iPod Touchと同期したことのないMacではあらわれない”とか、”iPhoneとの同期がトリガーとなって同期される”と書いてあったりしました。これについて実験した見たところ、

*   iPhone/iPod Touchをsyncしたことのないmacでも、したことのあるMacと.Macでつながっていれば同期の設定項目があらわれる
*   同期はiPhoneとの同期の他に、手動で.Mac Syncをすると行われる。自動では行われない（ようだ）

というところまで分かっています。