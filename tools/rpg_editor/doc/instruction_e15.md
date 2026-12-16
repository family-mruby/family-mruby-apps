# RPG エディタ E15 の指示書: リージョンと細かい残件

> 前の段: report_e1〜e14.md。エンジンの約束: apps/rd_engine/doc/contract.md、書き方: apps/rd_engine/doc/events.md
> ユーザの指示 (2026-12-16):「リージョン、細かい点について、進めて」。

## 1. リージョン (塗る層)

E8 で後回しにした「塗る層」(apps/rpg_demo/doc/editor.md の座標の章、report_e8.md の残件)。地図のマスに番号を塗り、
敵の出方とイベントの条件に使う。今の四角の範囲 (`encounter ..., area:`) はそのまま残す。

- **地図のテキスト**: 地図ごとに、マスと同じ大きさの番号の層 (0 = 塗っていない、1〜9 くらい) を持つ。置き場と書き方は
  今の地図のテキスト (map_text) を読んで、手で読み書きしやすい形を決める。塗っていない地図は今のテキストのまま
  (層を書かない)
- **焼く**: 層を .rdb の新しいチャンクに入れる (PLAC と同じ扱い)。層の無い地図はチャンクを持たない
- **エンジン**:
  - `encounter every: 20, foes: [...], region: 2` で、その番号のマスだけで出る。最初に当てはまった行が使われる今の
    決まりに合わせる (`area:` と `region:` の両方を書いたら両方を満たすマス)
  - イベントの中で今いるマスの番号を読める (`player.region`。名前は E6 の見え方に揃えて決める)
  - 版は 1.3.0 (足す変更)。contract.md に書く
- **エディタ**:
  - 地図のタブに「リージョン」の塗る道具 (番号を選んでペン・矩形・塗りつぶし・消す)。層は半透明の色と番号で重ねて
    描き、表示の on/off がある
  - 敵の出方の行に `region:` を選ぶ欄。条件のブロックに「今いるマスのリージョンが n」
  - 説明書 (events.md) に書き足す (例は説明書の確認に入れる)
- 確かめ: star_well か rpg_demo の写しで、ある番号の所だけで出る敵の組を作り、ランタイムでその所で出て外で出ない
  ことを見る (写し 1〜2 枚)。rpg_demo と star_well 本体の遊びは変えない (使うなら別のゲームの写しで試す)

## 2. 細かい残件

- **ヌケミチで外へ出る (`outside`) をランタイムで歩いて確かめる**: rpg_demo か star_well のダンジョンで、ヌケミチを
  使って外の決めた所に出ること、`arrive: true` を付けたときに出た先の arrive が動くこと (写し 1 枚ずつ)。動かなければ直す
- **tools/from_core.rb の rpg_demo の表が古い**: rpg_demo はもう apps の側が元 (rd_engine を使う形) で、ファームの
  game/rpg_demo とは別物になっている。from_core が rpg_demo を上書きしないようにする (表から外すのが素直なら外し、
  理由を表のそばに書く)。from_core:check が rpg_demo について何も言わなくなることを見る
- **`say text` (変数を渡す台詞)**: common.rb のメソッドの中で、そのメソッドの引数をそのまま台詞にする `say text` を、
  「台詞 (引数 text)」のブロックとして読めるようにする。引数以外の変数・式は今までどおり箱。star_well の common.rb が
  全部ブロックになることを見る。説明書を書き足す

## 触ってよい範囲

- 作業木 ~/fmrb/wt/rpg-editor (dev/rpg-editor) の tools/ (rpg_editor・from_core.rb)、apps/rd_engine、apps の doc
- fmruby-core・ユーザの checkout は読むだけ。端末は使わない

## 止まる条件

- 上に書いていない所で、利用者から見た動き (仕様) が変わる直し方を選ぶ必要が出たとき
- rpg_demo の遊びの結果が変わると分かったとき
- fmruby-core の変更が要ると分かったとき

## 確認

- `rake rpg_editor` と `rake` (apps) を最後に 1 回
- 新しい画面の写しを 1 枚ずつ (`.work/rpg_editor/shots/e15_*`)。ランタイムは 1 と 2 の outside だけ。コンテナは
  `FMRB_APPS_CONTAINER=fmrb-e15-sub FMRB_APPS_PORT=15630`、
  `FMRB_DEB=~/fmrb/family-mruby/fmruby-core/native/build-deb/family-mruby_3.5.3+git49.ff67b52f_amd64.deb`。終わったら down

## 決まり

- コミットはまとまりごと。件名は `rpg_editor: ...` / `rd_engine: ...` / `tools: ...` (英語)、本文も英語。末尾に
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` と
  `Claude-Session: https://claude.ai/code/session_01Ay4JVQtvCrK2E7qBG9KRWK`。push しない。registry は変えたコミットに入れる
- コードのコメントは ASCII だけ。手元の値を書かない (`~/fmrb/...`)
- サーバ・ブラウザは自分の PID で止める。PID は `pgrep -x ruby -a` のように名前で正確に探し、`pgrep -f` や
  `ps | grep` のような、自分のシェルの命令行にも当たる形では探さない (自分のシェルを止めてしまう)。ユーザのサーバに
  触らない。ポートは 8762〜8764 と 8006 を避ける
- 作業木はきれいにして終える。報告は tools/rpg_editor/doc/report_e15.md (常体)。断られたら回り道をせず本文を返す
