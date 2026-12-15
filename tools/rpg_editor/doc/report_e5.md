# RPG エディタ E5 の報告: タイルと絵、ゲームの設定

> 指示書: instruction_e5.md。企画: apps/rpg_demo/doc/editor.md (画面の 5・6、作る順番 6)

## 0. E4 の残り

- **名前の参照に balance.json**: `lib/refs.rb` が `scenario/src/balance.json` の見込みの名前を拾う。仲間は
  `party` の id と `equip` の鍵、道具は `equip` の中身と `bag` の鍵。鍵になっている名前は道筋の最後を `:key` にした
  (`["expect", "field:1", "bag", "薬草", :key]`)。名前の変更 (`Database#plan_rename`) は鍵をその場で書き換え
  (並びは変わらない)、ファイルは戦闘バランスのタブと同じ形 (`Balance#render`、1 地方 1 行) で書く。見込みが
  使っている道具・仲間はデータベースで消せず、使っている所の一覧に balance.json の行が出る
  (`Database#texts` に balance.json を足した。版の照合もこれを含む)
- **地方の並び**: `Balance#story_order`。見込みの Lv の順、同じ Lv なら見込みに書いた順、その次に地図の順。
  見込みの無い地方は最後。今のゲームでは field:3 → field:1 → cave:0 → アナグモ → イシモリ → field:2 → 塔 → ガズ →
  field:0 → lair1 → lair2 → ガンクリュウ (話の順と同じ)

## 1. タイルと絵 (タブ「タイルと絵」)

ツールバーで 4 つに分けた: タイル・人・モンスター・素材と CREDITS。

### タイル

| ファイル | 役目 |
|---|---|
| `lib/tiles_text.rb` | .tiles を 1 行ずつ読み (make_maps.rb の read_tiles と同じ見分け方: entry・art・kin・prefab とその行)、変えた行だけ元の桁の位置で書き直す。足す行はすぐ上の entry の桁に合わせる |
| `lib/art.rb` | 表の読み書き・見本・人・素材 (下) |
| `public/tiles.js` | 画面 |

- 左: 表。1 行 1 文字で、見本 (make_maps.rb が描く 1 マス)・文字・層・描き方・絵の場所・下・通れるか・地図で使うマスの数。
  下に art 行 (素材) と kin 行 (形の仲間) の一覧。「足す」「写す」「消す」(地図にある文字は消せない)
- 中: 素材の PNG (格子は pitch ごと)。押すと絵の場所に入り、Shift+押すで足し (tile は `+`、vary・ends は `/`)、
  引くと stamp の `X,Y,W,H` になる。選んだ行の絵を赤、開いた絵 (扉・宝箱) を緑、隣で形が変わる描き方の元の塊を黄で囲む。
  行を選ぶとその行の素材が出る
- 右: 行の形。文字は空いている文字だけ (英字・数字・記号の順。`|` と空白は使えない)、層、描き方 (10 種と説明)、
  絵の場所、下 (地面の文字)、通れるか (通れる・通れない・カウンタ・扉・鍵の扉・宝箱、と開いた絵)、図で押すと何に入るか
- **見本**: 直すたびに `POST /api/tiles/SET/preview`。サーバがゲームの make_maps.rb を読み込み、その `SRC` (元の置き場) を
  下書きを置いた一時のディレクトリに向けて read_tiles・build_cells を回す。だから隣で形が変わるタイル (auto・blob3・
  forest・wall・kwall・kpath) は E1 のパレットと同じく、3x3 の塊の左上を地面の上に描いた絵になる。読めない書き方は
  make_maps.rb の言葉でそのまま表の上に出る
- 保存 (`PUT /api/tiles/SET`): 文字の重なり・層・描き方・WALK・下の文字・地図にある文字を消していないかを見て、
  ゲーム全体の写しで make_maps.rb を回し、通ったら書く (前の版は `.work/rpg_editor/backup/`)。版の照合 (409) は他と同じ。
  保存すると地図のタブの同じタイルセットを読み直す。prefab の行 (kenney の家や店) は表に出さず、そのまま残す
- 「焼く」の後、地図のタブは新しいタイルで描き直す (`S.sets` を捨てて開き直す)

### 人とモンスターの絵 (bake_gfx.rb の表)

**bake_gfx.rb の「表」はもともとコードの中に無かった**。どの素材を使うかは `game.json` の `looks` (art/characters/ の
ファイル名) と `monsters.json` の `pic`・`big` で、データとしてすでに外にある。コードにあるのは Puny Characters の
シートの切り方 (向きの行 DIRS、足の列 STEPS、32 px のセル、人の幅と足の位置) と 64x64 の決まりだけで、どの素材にも
同じ。だから表は外に出していない。

直したのは 1 つ (許可の範囲、別のコミット): bake_gfx.rb を make_maps.rb と同じく**読み込める形**にした。シートを作る
`chars_sheet(looks)`・`monster_sheets(list)` は絵を返すだけにし、書き出しは `if $PROGRAM_NAME == __FILE__` の下へ。
エディタはこれを読み込んで `chars_sheet([名前])` を呼び、人をゲームと同じ切り方で見せる (`GET /api/gfx/look/NAME.png`)。

**焼いた PNG がバイトで同じであることの証拠**: 直す前に `scenario/gfx/*.png` と `scenario/maps/*.rdb` の sha256 を取り、
直した後に `bake_gfx.rb` と `make_maps.rb` を回して `sha256sum -c` → 14 ファイルすべて OK (`chars.png`・`monsters.png`・
`big.png`・`tiles_*.png` 3 つ・`*.rdb` 8 つ)。`git status` も空。同じことを `rake rpg_editor` の最後に足した
(「make_maps.rb and bake_gfx.rb bake the same bytes as committed」: 焼き直して git status が空)。

- 人: `looks` の並び (= chars.png の行) を 1 行ずつ、8 コマの絵・使っている所 (members.json の look、events の `look:`) と
  いっしょに。並べ替え・art/characters/ から足す・外す (使っていれば外せない)。保存は game.json を JsonText で
  (`PUT /api/gfx/looks`、エンジンの読み込みを確かめてから)。**art/characters/Slime.png は 480x32 の別の形**で人として
  切れないので、足す候補に「人の形の素材でない」と出して選べなくした (サーバも断る)
- モンスター: monsters.json の行ごとに絵・id・名前・素材・大きい (ボス)。右に art/monsters/ の絵を全部並べ、押すと
  選んだ敵の絵になる。保存はデータベースの保存 (`PUT /api/db`) をそのまま使う (並び・強さはデータベースのタブ)

### 素材と CREDITS

- art/ の PNG を全部 (131 枚): 大きさ・バイト・CREDITS.md に書いてあるか (ファイル名か、表の Directory の行で)・
  使っている所 (.tiles の art 行・人・モンスター)
- 足す: PNG・置き場 (`DIR/NAME.png`)・素材の名前・作者・出典・ライセンス。CREDITS.md の表の最後の行の下に
  `| \`dir/\` | 素材 (\`file\`) | 作者 | 出典 | CC0 |` を足す。PNG を選ばなければ、もうあるファイルの行だけ書く
  (CREDITS に無いファイルには「書く」ボタン)
- **ライセンスが CC0 と読めないものは足せない** (サーバが 422: "only CC0 pictures are added here ...")。画面にも書いた

## 2. ゲームの設定 (タブ「ゲームの設定」)

`lib/settings.rb`、`public/settings.js`。

### game.json

- 題名・副題・題名の後ろの地図・オープニング (ページごと、1 行ずつ)・スタッフ・始まりの場所・倒れたとき戻る場所・
  初めの隊・鍵の道具・タイルセットと地図の並び。人の絵 (looks) は「タイルと絵」のタブへ案内
- 場所は「地図で選んだマス」で地図のタブで最後に押したマスが入り、「地図で見る」でそこへ飛ぶ
- 書き戻しは E2 の `JsonText` (変えた所だけ)。書く前に: 名前 (隊の仲間・鍵の道具・地図・タイルセット・地図が
  使うタイルセットが一覧にあるか)、場所 (地図の中、make_maps.rb が描いて通れるマス)、エンジンが読めるか
  (`check_engine.rb`)、make_maps.rb (写しで)。だめなら書かない
- **はみ出し**: E3 と同じく、エンジン (`engine/panes.rb` の RdPanes W・H と RdPaneCard LINE) を Prism で読んで、
  オープニングの各行・スタッフの各行が 426 px を超えないか、オープニングの 1 ページが 13 行 (240 / 18) を超えないか、
  題名 (16 px の字の 2 倍) が幅に収まるかを見る。打つたびに画面の右下に出る。今のゲームのものはどれも収まる

### .app.toml

- 見せて直す: 名前 (en/ja)・説明 (en/ja)・`app_images`・`app_version`。その鍵の行だけを書き直し、無い鍵
  (`app_images`) はストアの鍵の最後の後に足し、空に戻すと行を取る。ほかの行は動かない
- 版: README の決まり (「端末のストアは app_version で新しい版を知る。変えたら上げる」) を画面に書き、
  +0.0.1・+0.1.0・+1.0.0 のボタン。X.Y.Z でなければ断る (下げるのは断らない: 上げ間違いを戻せるように)
- `app_images`: アプリのディレクトリの PNG (`*.thumb.png` は除く) を選んで並べる。4 枚まで、640x480・65,536 バイトまで
- `app_min_os` と `stage` は見せるだけ。`app_min_os` の欄に、ゲームが develop の API (`set_visible`:
  `engine/window.rb:215`) を使っていて、リリースの 3.5.2 にはまだ無いこと、その API のリリースが出たら上げることを出す

## 見立てと違った点

- **`app_images` はこのブランチの README に無い**。origin/main の 5bfc3b3 ("up to four store pictures, no 32x24
  thumbnail") で入った鍵で、dev/rpg-editor はその前から分かれている (main の 2 コミットを含まない)。エディタは main の
  README の決まり (4 枚・640x480・65,536 バイト、書かなければ `<id>.png`) で扱い、今の rpg_demo の toml には書いていない
  (このブランチの validate は鍵を知らないが、断りもしない)。main を取り込むかは判断待ち
- bake_gfx.rb の表はコードの中に無かった (上)。指示書の「表がコードの中にあるなら」の条件に当たらず、止まる条件ではない
- art/characters/Slime.png は人の形でない (上)

## 素材のライセンス (報告)

art/ に **CC0 と書いていないもの**が 2 つあるが、どちらも CREDITS.md にすでに書いてあり、新しく分かったことではない:

- `own/` (throne・mountain・land・tower): このゲームのために描いた絵で、アプリのライセンス (MIT)
- Puny World / Puny Dungeon / Puny Characters: zip に LICENSE が無く、OpenGameArt のページは CC0、作者の itch.io の
  ページの metadata は CC BY 4.0。CREDITS.md は OpenGameArt の CC0 に従い、どちらでも足りるよう Shade の名を出している
  (ゲームのスタッフにも出る)

Kenney の 2 つは同梱の License-*.txt が CC0、モンスターは Credits.txt が CC0。131 枚すべてが CREDITS.md の行に当たる。

## 確認

- `rake rpg_editor`: 全部通る (約 30 秒)。足したもの:
  - E4 の残り: 薬草と garo の名前の変更が balance.json に届き (10 か所・19 か所)、鍵は場所を変えず、見込みは問題なく
    読め、戻すと同じバイト。見込みが使う道具は消せず balance.json が出る。地方が話の順
  - 3 つの .tiles を読んで書き戻すと同じバイト。HTTP で何も変えずに保存 (force) して git status が空
  - タイルを 1 つ足す (`D  o  stamp  12,26,2,2  .  block`、見本も描ける) と消すで元のバイト。地図にある文字は消せない。
    無い素材の文字は make_maps.rb が断り何も書かない。古い版は 409
  - looks を並べ替えて戻すと差分なし。使っている look は外せない。Slime は look にならない。見せる人の絵は
    焼いた chars.png のその行と画素で同じ
  - CC0 でない素材は断る。art/ の全部が CREDITS にある
  - game.json と .app.toml を何も変えずに保存して差分なし。toml の版・説明 (" を含む)・app_images を変えるとその 3 行だけが
    変わり、戻すと元のバイト。版の形・5 枚・無い絵・ストア以外の鍵は断る
  - 始まりが通れないマス・地図の外、無い仲間、無い鍵の道具、無い題名の地図、地図が使うタイルセットを外す、は断る。
    game.json を 2 か所変えて 2 行だけ変わり、戻すと差分なし
  - 長すぎるオープニングとスタッフの行を見つけ、ゲームのものは見つけない
  - make_maps.rb と bake_gfx.rb で焼き直して生成物がコミットと同じ
- `rake` (selftest・runtime_test・validate・check_registry): 通る
- 画面 (headless Chromium、CDP。E2〜E4 と同じ): `.work/rpg_editor/shots/` (git の外)
  `e5_1_tiles_kenney.png` (kenney の表、カウンタ q を選んで素材の上に赤枠)、`e5_2_tiles_world_forest.png` (world の森 T:
  隣で形が変わる塊を黄枠)、`e5_3_tile_added_stamp.png` (新しい行に素材の上で 2x2 を引いて stamp、見本も出る。
  画面から保存して消して保存し、git status が空なのも確かめた)、`e5_4_looks.png` (人、8 コマと使う所)、
  `e5_5_monsters.png` (イシモリを選んで素材の一覧)、`e5_6_files_cc_by_refused.png` (CC BY 4.0 を足そうとして断られる)、
  `e5_7_settings.png` (長いオープニングの行のはみ出し、版を +0.0.1、app_min_os の知らせ)
- engine/ は直していない。ランタイム (コンテナ) は使っていない。scenario/ の生成物も変わっていない

## 残件

- `app_images`: このブランチは main の店の絵の変更 (5bfc3b3) を含まない。取り込むと rpg_demo.thumb.png の扱いも変わる
- prefab (kenney の家・店などの組み絵) は表で直せない (行は残る)。直すなら .tiles を手で
- 新しい art 行と kin 行はファイルの最後に足す。新しい entry は選んだ行の下
- 人の絵の素材の名前を変える (look の改名) は無い。足す・外す・並べ替えだけ
- 地図を game.json の一覧から外すときの確認は make_maps.rb (出口の行き先) とエンジンの読み込みに任せている
- 素材の「使っていない絵」(モンスターの _alt など 93 枚) は一覧に出すだけで、片付けはしない
