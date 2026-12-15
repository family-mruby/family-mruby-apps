# RPG エディタ E1 の報告: 土台と地図エディタ

> 指示書: instruction_e1.md。企画: apps/rpg_demo/doc/editor.md

## 形

```
ruby tools/rpg_editor/server.rb apps/rpg_demo [--port N]   (既定 8750、127.0.0.1 だけで待つ)
→ http://localhost:N/
```

| ファイル | 役目 |
|---|---|
| `server.rb` | 起動、API の振り分け、静的ファイル。Host が localhost 以外のものと、変更の要求で `X-Rpg-Editor: 1` が無いものは断る (他のサイトのページから叩かれないように) |
| `lib/http.rb` | socket だけの小さな HTTP/1.1 (1 接続 1 要求、接続ごとにスレッド) |
| `lib/map_text.rb` | 地図の `.txt` の読み書き (エディタの中で唯一の読み方) |
| `lib/events_text.rb` | `events/<map>.rb` の `person` `chest` `search` `step` の `at: [X, Y]` を見つけて動かす |
| `lib/tiles.rb` | タイルの絵: ゲームの `tools/make_maps.rb` の定義を読み込んで使う |
| `lib/project.rb` | 一覧・読む・描く・確認して書く・焼く・試す |
| `lib/mksave.rb` | その場所から始めるセーブを、ゲームのエンジンで作る (別プロセス) |
| `public/` | 画面 (素の HTML・JS・CSS、ライブラリなし) |
| `test/run.rb` | 試験。`rake rpg_editor` |

API: `GET /api/project`、`GET /api/tilesets/SET`、`GET /api/tilesets/SET/art/NAME.png`、`GET /api/maps/MAP`、
`POST /api/maps/MAP/render`、`PUT /api/maps/MAP`、`POST /api/bake`、`POST /api/try`。

## 画面

Family mruby の既定のテーマの色 (system_conf の `[theme]` の RGB332 を RGB に) で、メニューバー
(保存・焼く・ランタイムで試す)、タブ (地図のほかはまだ押せない)、ツールバー、Window の枠と題。

- 左: タイルのパレット。`.tiles` の文字ごとに、焼いたときと同じ絵 (形で選ぶタイルは 3x3 の塊の左上の角、
  stamp は左上)。選ぶと下に層・形・通れるかが出る
- 真ん中: 地図 (canvas、1〜4 倍、格子・通れないマス・物の印の切り替え)
- 道具: 塗る (B)・四角 (R)・塗りつぶし (F)・スポイト (I)・出口 (E)・動かす (M)、戻す (Ctrl+Z)・やり直す (Ctrl+Y)、
  保存 (Ctrl+S)。stamp の文字は W×H の塊で塗る
- 右: 選んだマスの中身、出口の一覧 (場所・行き先の地図・場所・向きを直す、消す、選んだマスに置く)、
  端から出る (edge)、試すときのレベル・向き・フラグ・持ち物
- 物 (人 P・宝箱 $・調べる ?・踏む !) と出口は「動かす」で引きずって場所を変えられる。中身の編集は E4
- 下: 結果 (保存・焼く・試すの出力)

塗ると、まずパレットの絵をそのマスに置き、少し後にサーバが形を決め直した絵に替える
(道や森の縁は隣で決まるため)。make_maps が描けない形 (森が 1 マスの太さなど) はその場で状態の行に出す。

## 決めたこと

### HTTP の作り: socket だけで書いた

webrick は Ruby 3.0 から標準ライブラリでなく別の gem で、この PC には入っているが、入っていない PC がある。
企画の「gem を増やさない」に合わせ、`socket` だけの小さな HTTP (`lib/http.rb`、約 100 行) にした。
相手は同じ PC の 1 人のブラウザなので、1 接続 1 要求で足りる。要るのは Ruby 3.3 以降 (Prism) と chunky_png
だけで、今のツールと同じ。

### 地図の読み方のまとめ方: ツールは直さず、2 つに分けた

- **文字の絵と行 (`.txt`) は `lib/map_text.rb` の 1 か所**。make_maps の read_map と同じ区切り
  (頭・`---`・行・`---`・命令) で読み、変えていない行はバイトのまま書き戻す。出口は元の行の番号を持ち、
  中身が同じならその行をそのまま、変わったら `exit X Y MAP X Y [DIR]` に書き直し、新しいものは最後の
  `exit` の後に足す。コメントの行は残る
- **タイルの意味と絵の形はゲームの `tools/make_maps.rb` そのもの**。make_maps.rb は読み込める形
  (ライブラリ) になっておらず、上から全部の地図を焼くスクリプトなので、Prism で一番上の `def`・定数・
  `require` だけを取り出し、エディタの中の 1 つのモジュールに読み込む (地図を焼く部分は走らない、
  `abort` は例外になる)。だから地図の見た目は焼いたものと同じで、ツールの形の規則が増えてもエディタは
  直さなくてよい。`read_tiles` `load_arts` `build_cells` が無くなったら、その名前を出して止まる
- **書く前の検査も make_maps.rb そのもの**: tools/ と scenario/ を一時ディレクトリに写し (art/ はリンク)、
  新しい文を置いて make_maps.rb を走らせる。通らなければ書かずに、その出力を画面へ出す
  (行の長さ・知らない文字・描けない形・出口の行き先が立てない場所・始まりの場所、全部ツールのとおり)。
  約 1 秒

ツールの側を直していないので、ツールの出力は変わらない。make_maps.rb が `lib/map_text.rb` を使う形に
寄せることはできるが、rpg_demo の tools を直すことになるので、この段ではしていない (残件)。

### 書くとき

- 開いたときの版 (地図と events の SHA-256 の頭) を持ち、保存のときにディスクの版と違えば断る (409)
- 上書きの前の版は `.work/rpg_editor/backup/<時刻>/scenario/...` に残す。書くのは一時ファイルからの置き換え
- 物を動かしたときは、その行の `at: [X, Y]` の数字 2 つだけを書き換える (行がまだその場所を言っているか確認する)

### ランタイムで試す

保存 (変更があれば) → 焼く → `mksave.rb` でセーブを作る → ランタイムの `/home/<id>.save.json`
(`.work/user/home/`) に置く → `tools/fmrb_dev.rb` の `run_app` で起動、の順。セーブは企画どおり
`.work/mksave_rpg.rb` と同じやり方 (エンジンの RdScenario・RdGame を CRuby で読み、`save(where)`) で、
仲間は game.json の `party` をそのレベルまで上げる。フラグと持ち物は画面で足せる。
前からあったセーブは `.work/rpg_editor/saves/` に写してから置き換える。ランタイムが動いていることが前提
(動いていなければ fmrb_dev の言葉で断る。エディタからは起こさない)。

## 確認の結果

- `rake rpg_editor` (`test/run.rb`、約 10 秒): 48 項目すべて通る
  - 全 8 枚の地図と events を読んで書き戻すと同じバイト
  - HTTP で全 8 枚を開き、何も変えずに保存 (変更なしでも書かせる `force`) → `git status -- apps/rpg_demo/scenario` が空
  - 出口を足して edge を消し、元に戻すと同じ文。物を全部動かして戻すと同じ文
  - 行に制御文字 → 422、立てない場所への出口 → make_maps が断って 422、ファイルは変わらない、
    古い版からの保存 → 409、別の Host・印の無い変更 → 403
- `rake` (selftest・runtime_test・validate・check_registry): 通る
- headless の Chromium (Playwright の chrome-headless-shell を CDP で動かした。Playwright のライブラリは
  入っていない) で: field を開く → パレットで木 `t` → (23, 17) を塗る → (22, 17) を選ぶ → 保存 →
  ランタイムで試す (焼く・セーブ・起動まで) が通り、ランタイムで「続きから」を選ぶとその場所の木の隣に
  立っている。写しは `.work/rpg_editor/shots/` (git の外):
  `1_open.png` `2_painted.png` `3_tried.png` (エディタ)、`4_runtime.png` (題の画面)、
  `5_runtime_continue.png` (その場所から)、`6_town.png` (town、3 倍、格子と通れないマス)
- ランタイムは、ユーザの checkout から起こされた共有のコンテナを使わなかった。作業木からは fmrb_dev が
  「別の checkout のコンテナ」として断るうえ、使えば相手の `.work/user` にセーブとアプリを書くことになる。
  そこで環境変数だけで別の名前とポート (`FMRB_APPS_CONTAINER` / `FMRB_APPS_PORT`、イメージはユーザの
  ものと同じ `FMRB_DEB`) のコンテナを作業木に起こし、試した後に down した。.env や画面の大きさは変えていない
- 試験で塗って焼いた field.txt・*.rdb・tiles_*.png は `git checkout` で戻した

## 残件

- make_maps.rb (と preview_map.rb) が `lib/map_text.rb` の読み方を使う形にするか: rpg_demo の tools を
  直すのでユーザの判断。今はツールの定義を読み込む形で、ツールの出力も見た目も一致している
- 画像のフォント: fmruby-core の flash/usr/share に Web で使えるピクセルフォントは見当たらず
  (basic/font_b.bmp は BASIC の画像のフォント)、今は等幅の系のフォントで、字の滑らかさを切っている
- `gen_field.rb` の下書き、出口の行き先を地図の上で選ぶこと (今は数で書く)、文字が足りなくなったときの
  割り当ては後の段
- 画面の色は既定のテーマだけ。端末のテーマを読む形にはしていない
- ブラウザ版 (wasm) で試すのは、wasm にシナリオを入れる形ができてから (企画の作る順番 1 のとおり)
