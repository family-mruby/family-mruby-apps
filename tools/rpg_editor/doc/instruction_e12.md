# RPG エディタ E12 の指示書: ブラウザで試す

> 前の段: report_e1〜e11.md。エンジンの約束: apps/rd_engine/doc/contract.md。
> 下見 (親、2026-12-16): fmruby-core の develop で作ったブラウザ版に rd_engine と rpg_demo のファイルを
> `/flash/app/usr/<id>/` へ 1 つずつ書き (tools/fmrb_web.rb put、合わせて数秒)、パスで起動すると、タイトル・
> 城・野・戦闘まで動いた。Fiber・全画面・大きなメモリの指定も問題なし。

## 目的

エディタから、作っているゲームを**ブラウザ版の Family mruby でその場で遊べる**ようにする。docker のランタイムも
端末も要らない。音も出る (ブラウザの audio worklet)。

## 形

- エディタの画面に「ブラウザで試す」を置く。押すと、ブラウザ版のページ (エディタのサーバが配る) が別のタブか
  エディタの中の枠で開き、そのゲームと依存 (rd_engine) のファイルを書き込んで、そのゲームを起動する
- 書き込むのは今の作業のファイル (保存済みのもの) で、焼いた地図・絵も含む。何を送るかは app_files と依存の解決
  (fmrb_dev の device push と同じ決まり) に揃える。手で同じ表を持たない
- 2 回目からは、変わったファイルだけ送るか、ページを開き直して全部送るかを選んでよい (速く・確かな方)。
  `/app` はタブを閉じると消える作りなので、開くたびに送る前提でよい
- ブラウザ版の中身 (bundle) は手元のものを使う。置き場所を設定で指せるようにし、既定は
  `~/fmrb/family-mruby/fmruby-core` の `rake wasm:dist` の出力を探す。見つからなければ、作り方の 1 行を画面に出す。
  公開のサイトから取ってくる形は作らない (別の段)
- ページとのやり取りは、ブラウザ版がもう持っている仕組み (`?drive=1` の命令の受け渡し、`seed`、`put`・`launch`。
  tools/fmrb_web.rb と fmruby-core の wasm の dev server) を読んで使う。同じことができるなら新しい口を足さない。
  ブラウザ版 (fmruby-core) の変更が要ると分かったら止まる

## 触ってよい範囲

- 作業木 ~/fmrb/wt/rpg-editor (ブランチ dev/rpg-editor) の tools/rpg_editor と、要れば tools/ の共有の道具
- fmruby-core・graphics-audio・ユーザの checkout (~/fmrb/family-mruby-apps) は読むだけ
- 端末は使わない (親が見る)

## 止まる条件

- ブラウザ版 (fmruby-core) を変えないとできないと分かったとき
- 利用者から見た動き (仕様) が変わる直し方を選ぶ必要が出たとき
- 見立てと食い違う事実 (例: ブラウザ版で動かない語がある) が出たとき。その語と再現を書いて返す

## 確認

- `rake rpg_editor` と `rake` (apps) を最後に 1 回
- ヘッドレスの Chrome で、エディタから「ブラウザで試す」を押し、rpg_demo と star_well がそれぞれタイトルから
  最初の地図まで動く写しを撮る (`.work/rpg_editor/shots/e12_*`)。地図を 1 か所直して保存 → もう一度試すと、
  直したものが出ることを 1 回見る
- 音はヘッドレスでは聞かない (数えるなら任意)

## 決まり

- コミットの件名は `rpg_editor: ...` (英語)、本文も英語。末尾に
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` と
  `Claude-Session: https://claude.ai/code/session_01Ay4JVQtvCrK2E7qBG9KRWK`。push しない
- コードのコメントは ASCII だけ。手元の値 (IP・ホスト名・機械の名前・/home の下の絶対パス) を書かない (`~/fmrb/...` と書く)
- エディタのサーバ・ブラウザ・開発サーバは自分で起こしたものを自分の PID で止める (`pgrep -x ruby -a` で正確な PID。
  自分のシェルの命令行にも当たる形で探さない)。ユーザが起こしたサーバには触らない。ポートは 8762〜8764 と 8006 を避ける
- 作業木はきれいにして終える。一時ファイルは残さない
- 報告は tools/rpg_editor/doc/report_e12.md (常体)。書き込みを断られたら、回り道をせず本文を返す
