# rd_engine とゲームの約束

- 2026-12-16: rpg_demo の engine/ を 1 つのアプリ (rd_engine) に切り出したときに書いた (版 1.0.0)
- 2026-12-16: 台詞の音 (game.json の `voice`、`person ... voice:`) を足した (版 1.1.0)
- 2026-12-16: 戦闘の選ぶ箱を画面の左に置いた (版 1.1.1。約束は変わらない)
- 2026-12-16: `warp`・`outside` に `arrive: true` を足した (版 1.2.0)
- 2026-12-16: リージョン (地図に塗る番号の層、`encounter ..., region:`、`player.region`) を足した (版 1.3.0)
- 2026-12-16: 敵の出ないマスから範囲・リージョンへ歩いて入った 1 歩目では戦いにならない (数え直す)。版 1.3.1 (約束は変わらない)
- 2026-12-17: 押し続けて歩くとき、マスの終わりのフレームも描く (1 マスごとに 68ms 止まって 4px 跳んでいた)。人に阻まれて立った後の 1 歩は跳ばない。版 1.3.2 (約束は変わらない。歩く速さは同じ)
- 2026-12-17: 地図の描き足しを、見えている所はすぐ、まわり 1 マスは 1 フレームに 5 マスずつ present の後に描く (ESP32-P4 では列が入るフレームが 20〜30ms 重く、1 マスごとに present が 60ms 空いていた)。リングの canvas は 480x288 になった。版 1.3.3 (約束は変わらない。歩く速さ・見た目は同じ)
- 2026-12-18: 立っている所から歩き出す 1 歩は、方向キーを押したフレームから動く (前は押したフレームが 0px で、1 フレーム遅れて動き出していた)。版 1.3.4 (約束は変わらない。歩く速さ・止まり方・阻まれた後に跳ばないことは同じ)

イベントの書き方 (エディタでブロックになる形の一覧と、同じ意味の書き換え) は [events.md](events.md)。

rd_engine は見下ろし型の RPG のエンジン。ゲームは別のアプリ (`apps/<id>`) で、物語 (`scenario/`) だけを持ち、
`app_requires = ["rd_engine"]` で端末の `/app/usr/rd_engine/` にあるこのエンジンを読む。
ここに書いたことが、ゲームが頼ってよい所 (約束) のすべて。エンジンの版が上がっても、この範囲で書いたゲームは
そのまま動く。ここに無いもの (RdWorld・RdBattle などの中身、クラスの名前、定数) は約束ではなく、変わりうる。

## 1. 起動の入口

ゲームの `<id>.app.rb` はエンジンを読み、`RdGameApp` の子のクラスを 1 つ作るだけ:

```ruby
begin
  require "/app/usr/rd_engine/rd_engine"
rescue LoadError
  raise "Needs the RPG engine (rd_engine). Install it from App Store."
end

class MyGameApp < RdGameApp
end
```

- `RdGameApp` (`rd_engine.rb`) が画面と入力を持つ。物語はゲームの `.app.rb` の隣の `scenario/`
  (`FmrbApp.script_path` から引く)
- `<id>.app.toml` に要るもの:
  - `app_requires = ["rd_engine"]` と `app_requires_min = { rd_engine = "<書いたときの版>" }`
  - `app_handle_name = "<id>"`: セーブ (`/home/<名前>.save.json`)・設定 (`/home/<名前>.settings.json`)・
    曲の写し (`/cache/app/<名前>/`) の名前になる
  - `default_window_mode = "fullscreen"`、`large_memory = 1`、`task_stack_kb = 32` (地図に入るときイベントを
    eval し、コンパイラが C のスタックを 16 KB より多く使う)
  - `app_files`: `scenario/` のうち端末で読むもの (game.json・members.json・monsters.json・items.json・
    spells.json・maps/・gfx/・events/・sounds/)。`scenario/src/` と `art/` は PC だけ
  - `app_env = ["modern"]`、`app_min_width = 426`、`app_min_height = 240`
- 端末の版: `app_min_os` は rd_engine と同じかそれより新しく

## 2. シナリオの置き場と形

`scenario/` (端末に入るもの):

| ファイル | 中身 |
|---|---|
| `game.json` | `title` `subtitle` (空なら題の下に何も出さない) `title_map` `opening` (ページの行の配列) `credits` (行の配列) `tilesets` `maps` (この順が焼いた地図の番号) `looks` (chars.png の行の順) `start` `home` (`{map, x, y, dir}`) `party` (初めの仲間の id) `key_item` (鍵のかかった扉を開ける道具の名前、無くてよい) `voice` (台詞を 1 文字ずつ出すときの音: `high` `low` `soft`、`none` か書かなければ鳴らない。1.1.0 から) |
| `members.json` | `levels` (Lv ごとの経験値) と `members` (`id` `name` `look` `hp` `mp` `power` `armor` `speed` `equip` (4 つ) `grow`) |
| `items.json` | `items`: `name` `kind` (tool・key・weapon・armor・shield・helmet) と値段・強さ・`who` |
| `spells.json` | `spells`: 仲間の呪文とモンスターの技 (`name` `who` `level` `mp` `kind` ...) |
| `monsters.json` | `monsters`: `id` `name` `pic` (art/monsters の絵) `hp` `power` `armor` `speed` `exp` `gold` `skills` `big` |
| `maps/<map>.rdb` | 焼いた地図 (RdBin。区画の形は `tools/make_maps.rb` の頭) |
| `gfx/` | `tiles_<set>.png` `chars.png` `monsters.png` `big.png` (焼いた絵。並びは `tools/bake_gfx.rb` の頭) |
| `events/<map>.rb` | 地図ごとの人・宝箱・調べる所・踏む所・敵・曲 (3 節の言葉)。`events/common.rb` (あれば) の def は全部のイベントから呼べる |
| `sounds/<name>.fmsq` | 曲。エンジンが名前で鳴らすのは `title` `ending` `battle` `boss` `win` `level` `inn`。地図の曲は `music :名前`。無い曲は鳴らないだけ |

`scenario/src/` と `art/` (PC だけ。エンジンの道具が読む):

- `src/<set>.tiles` (タイルの意味。形は rpg_demo の `world.tiles` の頭)、`src/maps/<map>.txt` (地図の文字の絵と
  `exit` `edge` `place` の行、塗った地図だけ最後に `--- regions` の後のリージョンの層。形は `tools/map_text.rb` の頭)、`src/music/*.mml`、`src/balance.json`
  (RPG エディタの戦闘バランスの見込み)
- `art/`: 素材の PNG と `CREDITS.md` (CC0 だけ)

焼くのはエンジンの道具で、引数はゲームのディレクトリ:

```
ruby apps/rd_engine/tools/make_maps.rb apps/<id>     地図と tiles_<set>.png
ruby apps/rd_engine/tools/bake_gfx.rb apps/<id>      chars.png・monsters.png・big.png
ruby apps/rd_engine/tools/make_music.rb apps/<id>    曲 (FMRB_CORE に fmruby-core)
ruby apps/rd_engine/tools/preview_map.rb apps/<id> MAP OUT.png [--border]
```

焼いた形 (RdBin の区画、絵の並び) はエンジンの道具とエンジンの組で決まる。エンジンの版を上げて焼いた形を
変えるときは、読む側が古い形も読めるようにする (焼き直していないゲームが壊れないように)。

## 3. イベントの言葉

正は `engine/event.rb` の頭の一覧 (地図の言葉 `RdMapDsl`: person・chest・search・step・encounter・
outside・arrive・music、イベントの中の言葉 `RdScript`: say・ask・choose・set・give・warp・join・leave・battle・
shop・inn・church ほか) 。イベントが読むもの (`party` `bag` `money` `player` `stats` `me`
`flags` `vars`) も同じ一覧にあり、中身は `engine/script_view.rb` の小さな見せ方。名前で指すもの:

- 効果音: `RdSound::SE` の名前 (`engine/sound.rb`)
- 台詞の音: `RdSound::VOICES` の名前 (同じファイル)。`person ... voice: :low` でその人の台詞だけ変わる
  (`:none` で鳴らない)。書かなければ game.json の `voice`。1.1.0 から
- フキダシ: `RdEffects::BALLOONS` の名前 (`engine/effects.rb`)

RPG エディタはこの 3 つのファイルからイベントの言葉と名前の一覧を読む。書き方の例は [events.md](events.md)。

着いたときのイベント (`arrive`) は、歩いて地図に入ったときとタイトルの後に動く。イベントの `warp` と呪文
(ヌケミチの `outside`) で移ったときは動かない。ただし `warp :map, :place, arrive: true` (座標の形
`warp :map, x, y, arrive: true` でも) と書いたときは、着いた地図の arrive を、その warp をしたイベントが終わった後、
その地図を描いた更新の終わりに動かす。1 つのイベントで warp を何度かしたときは、最後の warp が決める。
`outside :map, :place, arrive: true` は、ヌケミチで出た先の arrive を、呪文の後に動かす。1.2.0 から
(使うゲームは `app_requires_min` を 1.2.0 にする)。

リージョンは地図のマスに塗る番号 (1〜9、0 は塗っていない)。地図のテキストの最後の `--- regions` の後に、地図の行と
同じ並びで 1 マス 1 文字 (`.` が 0) に書き、焼くと地図の `REGN` の区画に入る (塗っていない地図は区画を持たない)。
`encounter every: 20, foes: [...], region: 2` はその番号のマスだけで出る。`area:` と両方を書いたら両方を満たすマス
で、今までどおり最初に当てはまった行が使われる。イベントの中では `player.region` で隊の先頭のいるマスの番号を読める
(塗っていなければ 0)。1.3.0 から (使うゲームは `app_requires_min` を 1.3.0 にする)。`REGN` を持たない地図は
1.2.0 以前のエンジンでも今までどおり読める。

台詞の音は、文字が出るたびに SUB APU の矩形波で短く鳴る (空白・句読点・中黒・三点リーダでは鳴らない)。
続けて鳴るのは BLIP_GAP (60 ms) に 1 回までなので、速い文字 (戦闘) では数文字に 1 回になる。ほかの効果音が
鳴っている間は鳴らさない。タイトルの「音: なし」と端末の音量に従う。戦闘の文はゲームの `voice` で鳴る。

## 4. セーブ

- `/home/<app_handle_name>.save.json`。`RdGame#save` の `"version"` が版 (今は 3)
- 新しいエンジンは古い版のセーブを読む (後から足したもの: 足りない所は空で始まる)
- 道具は名前、仲間は id で残る。シナリオでその名前・id を変えると、古いセーブのその道具は消え、その仲間は
  隊に入らない (誰も残らなければ game.json の初めの隊)
- セーブの版を上げるときは、古い版を読む道を残す

## 5. 版の上げ方

`rd_engine.app.toml` の `app_version` と `rd_engine.rb` の `RD_ENGINE_VERSION` は同じにする
(`rake rpg_editor` が確かめる)。

- 直し (約束は変わらない): 3 つ目を上げる (1.0.1)
- 足す (新しい言葉、無くてよい新しい鍵、新しい効果音): 2 つ目を上げる (1.1.0)。それを使うゲームは
  `app_requires_min` をその版にする
- 約束を壊す (言葉を消す・意味を変える、鍵を要るものにする、セーブや焼いた形の古い版を読めなくする):
  1 つ目を上げる (2.0.0)。ただし店は依存を全部のゲームに 1 つだけ入れ、どれかのゲームの
  `app_requires_min` で新しくすると全部のゲームがその版で動く。だから、壊す前に、このリポジトリの
  rd_engine を使うゲームを同じ変更で全部直す。直せないゲーム (外のもの) があるなら、壊さずに別の名前の
  エンジン (rd_engine2 のような別の app_id) として出す

## ゲームパッド（1.3.7 から）

ゲーム側は何も書かなくてよい。十字キー・左スティック＝矢印、○・Start＝決定、×・△＝取り消し（歩いている時はメニュー）。
