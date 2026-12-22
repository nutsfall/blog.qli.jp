---
title: "“Tweet-Local”なるものを作ってみました"
date: "2009-03-21T15:31:47.000Z"
tags: ["twitter", "web-app"]
slug: "1b41ce0d-0c2c-4b49-9eec-3d586f0a84cf"
---
きっかけはちょっとした思いつきだったのですが、作ってみたので公開します。その名も”{{< deadlink "http://tweetlocal.qli.jp/" >}}Tweet-Local{{< /deadlink >}}”です。一応アルファとしていますが、コンセプトレベルでの公開といった方が正しいでしょうね。(23:08 追記: 名前解決できているのですが、qli.jpのサブドメインではまだアクセスできないみたいです。{{< deadlink "http://tweetlocal.appspot.com/" >}}appspotのサブドメイン{{< /deadlink >}}ではアクセスできるのでぜひ）

簡単に説明すると、今開催中のイベントとイベントに紐付いたμブログでのつぶやきが見れるツールになっています。ここから会話を広げていくというよりも、とりあえず今は表示することに重きを置いてます。

イベントの情報は、いつも使わせていただいている[eventcast](http://clip.eventcast.jp/)さんから。そして、つぶやきの情報はジオ系μブログである{{< deadlink "http://brightkite.com/" >}}brightkite{{< /deadlink >}}と、μブログの代表サービス[twitter](http://twitter.com/)から取得しています。

イベントの情報とtwitterのつぶやきをどうやって結びつけるかというと、それがハッシュタグです。イベントにハッシュタグを追加していくことによって、そのハッシュタグに結びついたタイムラインを取得しています。

Uploaded with [plasq](http://plasq.com/)’s [Skitch](https://web.archive.org/web/20090321151904/http://www.skitch.com/)!

イベントの取得先についても、タイムラインの取得先についても、増やしていければいいなぁとは思っています。とっても使いやすいTODOリストツールであるcheckpadに[機能要望のリスト](http://www.checkpad.jp/list/show/850075)を作りましたので、よければ要望などいただければ。

twitterでご意見いただけるときは、#tweetlocal というハッシュタグでつぶやいていただければ拾いに行きます。

今回は、Google App Engineで作ってみました。フレームワークはGoogle App Engine Oilを使っています。不得手なpythonで困ったところはいっぱいあったので、はやくGAEでrubyが使えるようにならないかなぁとか思っていたり、思っていなかったり。