# RPG エディタ E13 の指示書: E11 で決めること 4 つと、イベントの書き方の説明書

> 前の段: report_e1〜e12.md (とくに report_e11.md の 4.3)。エンジンの約束: apps/rd_engine/doc/contract.md
> ユーザが決めたこと (2026-12-16) をそのまま入れる。ここに書いていない動きは変えない。

## 1. 人の鍵語はどの順でも読む

`person :id, ..., walk: ..., appear: ...` の鍵語の順を問わずブロックとして読む。保存では書いたとおりの順を残す
(手で書いた人に差分を出さない)。新しく足した人はエディタの今の順でよい。往復の試験を足す。

## 2. `if party[:seri]` は今のまま。書き方の説明書を作る

`party[:id]` の真偽をブロックにはしない (Ruby の箱のまま)。代わりに、**イベントの書き方の説明書**を作る。

- 置き場: `apps/rd_engine/doc/events.md` (ゲームを書く人向け、常体、日本語)。contract.md と editor.md からつなぐ
- 中身: エディタでブロックになる書き方の一覧を、語ごとに 1 行の例で (人・宝箱・調べる・step・arrive・会話・選ぶ・
  条件・フラグ・変数・me・party・bag・money・動詞・場所・warp・common.rb のメソッドと呼び出し・声)。
  「同じ意味でも Ruby の箱になる書き方」を並べる節を置き、`if party[:seri]` → `party.include?(:seri)` のように
  ブロックになる書き方を示す。Ruby の箱になっても遊ぶ結果は同じであることも書く
- 一覧はエディタの読む側 (lib/) と食い違わないこと。例の 1 行ずつが本当にブロックになることを試験で確かめる
  (説明書の例をそのまま読ませる形が望ましい)
- 説明書の書き込み (.md) を断られたら、回り道をせず本文を返す。親が置く

## 3. common.rb のメソッドを呼ぶブロック

- 「共通のメソッドを呼ぶ」ブロックを足す。common.rb の一番上の `def` の一覧から選び、引数を欄で書く
  (引数の数は def に合わせる。文字列・数・シンボル・フラグ等の値)
- 読む側: 文の形 `name args` / `name(args)` で、name が common.rb の def にあるものをこのブロックにする。
  無い名前・合わない引数の数は Ruby の箱のまま
- E10 の名前の一括変更に「メソッド」を足し、def と呼ぶ所を一緒に変える
- star_well の `rest_here "..."` がブロックになることを確かめる

## 4. warp に `arrive: true`

- `warp :map, :place, arrive: true` (座標の形でも) と書いたときだけ、着いた地図の arrive を動かす。時機は E10 と同じく
  その地図を描いた更新の終わり。既定は今のまま (動かさない)。`outside` も同じ形にするかは、読んで揃うなら揃える
- rd_engine 1.1.1 → **1.2.0** (足す変更)。contract.md に書く。エディタの warp ブロックに「着いたときのイベントを動かす」
  の印を足す。star_well が使うなら使ってよい (版の requires_min を上げる)。rpg_demo の遊びは変えない

## 触ってよい範囲

- 作業木 ~/fmrb/wt/rpg-editor (dev/rpg-editor) の tools/rpg_editor・apps/rd_engine・apps/star_well・apps/rpg_demo の doc
- fmruby-core・ユーザの checkout は読むだけ。端末は使わない

## 止まる条件

- 上の 4 つの外で、利用者から見た動きが変わる直し方を選ぶ必要が出たとき
- rpg_demo の遊びの結果が変わると分かったとき

## 確認

- `rake rpg_editor` と `rake` (apps) を最後に 1 回
- ランタイムは 4 だけ (warp arrive: true で arrive が動く写しを 1 枚)。コンテナは自分の名前とポート
  (`FMRB_APPS_CONTAINER=fmrb-e13-sub FMRB_APPS_PORT=15610`、FMRB_DEB は E11 の指示と同じ)。終わったら down
- エディタの画面は 1 と 3 の写しを 1 枚ずつ (`.work/rpg_editor/shots/e13_*`)

## 決まり

- コミットの件名は `rpg_editor: ...` / `rd_engine: ...` / `star_well: ...` (英語)、本文も英語。末尾に
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` と
  `Claude-Session: https://claude.ai/code/session_01Ay4JVQtvCrK2E7qBG9KRWK`。push しない。registry は変えたコミットに入れる
- コードのコメントは ASCII だけ。手元の値を書かない (`~/fmrb/...`)
- サーバ・ブラウザは自分の PID で止める (`pgrep -x ... -a`。自分のシェルの命令行に当たる形で探さない)。ユーザの
  サーバに触らない。ポートは 8762〜8764 と 8006 を避ける
- 作業木はきれいにして終える。報告は tools/rpg_editor/doc/report_e13.md (常体)。断られたら本文を返す
