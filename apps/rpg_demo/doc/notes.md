# RPG デモ ノート

段ごとに、したこと・測ったこと・罠と回り道を書く。今の形は `plan.md`。

## 計画（2026-12-14）

- 作り直す前の rpg_demo（1.0.0、作者 Family mruby）: 320×240 の全画面で、64×64 マスの地図を歩くだけ。
  地形8種（草原・森・砂漠・海・丘・山・洞窟・城）、主人公は4方向×2コマ、BGM と三角波の効果音。
  地図は JSON を端末で読むと 39 秒かかったので、詰めた `world.map.bin` を読んでいた。Retro と Modern
- 素材探し: OpenGameArt のページは Claude の Web 読み取りでは 403 になったが、curl では読めた
  （ページの `license-name` の欄でライセンスを確かめた）。itch.io と kenney.nl は読み取りで読めた
- RGB332 で見え方を試すのに `ffmpeg -vf format=rgb8` を使った（ディザが入るので目安。本番はディザなしで焼く）

## 第0段: 素材の取り込み（2026-12-14）

- `art/` に元画像: `world/`（Puny World）、`dungeon/`（Puny Dungeon のタイル1枚）、
  `characters/`（Puny Characters の10枚）、`monsters/`（正面だけ。`mNN.png` と色違い `mNN_alt.png`、
  56種×2。背面は戦闘で使わないので入れない）と `Credits.txt`。出どころは `art/CREDITS.md`
- Puny の zip には LICENSE が無かった（計画では「同梱の LICENSE は CC0」と書いたが誤り）。
  OpenGameArt のページの CC0 に従う
- `tools/rgb332.rb`（dungeon_tale の写し + `blit`）と `tools/bake_gfx.rb` で `scenario/gfx/` の4枚を焼く
  - Puny World は 432×1040 だが下半分は空。空き行を切って 432×608
  - Puny Characters の1枚は 768×256 = 32×32 の枠が 24列×8行。行が向き（0 下、2 右、4 上、6 左。
    奇数行は斜め）、列の 0〜3 が歩き。人は枠の x 8〜23、y 3〜23 に収まるので、下端をそろえて 16×24 で切る
  - モンスターは黒と4色の 64×64。RGB332 でも色が崩れない
- 実行環境で `.work/rpg_probe`（試作、コミットしない）に4枚を読み、フィールド・ダンジョン・戦闘の見本と
  モンスター一覧を描いた。どれも崩れず、1画面の描画は約 22 ms。VM は約 490 KB（絵は描画側に置かれる）
- `load_bmp` は PNG の色を上位 3/3/2 ビットで RGB332 にする（丸めない）。焼いた色は r*255/7 などで、
  上位ビットが元の値と一致するので、そのまま正しく入る
- モンスターの見立て（剣と魔法に合いそうなもの）: #1 鎧の巨人、#9 剣の幽霊、#22 ろうそくの幽霊、
  #11 竜蛇、#12 甲虫、#13 水晶、#24 ふくろう、#26 大蛇、#33 鎧の騎士風、#41 岩の巨人、#42 獣、
  #43 野牛、#44 竜、#52 スライム風、#53 クモ。決めるのは第3段・第6段
- 罠: runtime_up が「Boot complete が来ない」と失敗したが、前から動いていたコンテナがそのまま使え、
  app_run は通った

## 第1段: 地図を歩く（2026-12-14）

- 本体の地図の仕組みは `fmruby-core/lib/gems/picoruby-fmrb-app/mrblib/fmrb-tilemap.rb`（Ruby で書かれている）。
  TileMap の詰めた形（"FMAP"、タイル1バイト、0xFF が空、層を順に並べる）は、そのファイルの頭に書いてある。
  PC の試験でもこのファイルを load して使える（`.work/test_rpg_walk.rb`）
- RdBin の中の FMAP 区画は `byteslice` で切り出し、`RdTileMap < TileMap` が TileMap の private の
  `load_packed` を呼んで読む
- 試作 `.work/rpg_probe2` で確かめたこと:
  - 実行環境の `FmrbConst::CHIP_MODEL` は "linux"。それでも `set_viewport` と TileRing は効く（Modern 専用の機能）
  - `create_canvas_gfx(z_offset: 2, transparent: true, transparent_color: 0x01)` の canvas は 0x01 が透け、地図の上に重なる。
    第2段のウィンドウはこれで重ねる
  - 地図の canvas は 448×256（画面 + 1マス）。歩いている間の1コマは約 1 ms、地図に入った直後に
    全面を押すのが約 22 ms
- 罠と回り道:
  - **SpriteInstance は8コマまで**（`FMRB_SPRITE_MAX_FRAMES` = 8）。9コマ以上は ArgumentError。
    人は 4向き × 2歩 にした（Puny の歩きの列 1 と 3）
  - **スプライトは色 0 しか抜かない**。透過色 0x01 で作った絵でも、0x01 の所は濃い青で見えた（load_bmp で読んでも、
    set_transparent しても同じ）。0 で作った絵は抜ける。そこで「0 が透ける色」に揃え、元の黒は (36,0,0) に焼く
  - TileSheet は透過色 0 で絵を作る（`fmrb-tilemap.rb`）。上の約束のおかげで本体の TileSheet をそのまま使える
  - 黒の代わりの色は、初め (36,36,0) にしたら洞窟の外がオリーブ色に見えた。いちばん暗い (36,0,0) にした
  - `.tiles` の `#` で始まる行を注釈として読み飛ばし、壁の文字 `#` が消えた。6項目で2つ目が g/o の行は注釈にしない
  - 町に入った直後、押したままの↓で縁から出てしまった。地図を移ったら、押したままのキーは離すまで数えない
  - キーをすぐ離すと on_update の前に押下が消え、歩かないことがあった。押した向きを `@tap` に残して1歩歩く
  - screenshot は遅れることがある。地図の移り変わりは log（`rpg_demo: map ...`）で確かめた
- 試験用の地図（本番は第6段）: フィールド 40×26、町 25×19、城の中 19×15、洞窟 30×12。
  フィールド ↔ 町（入口と縁）・城（入口と縁）・洞窟（入口2つと階段2つ）を実行環境で行き来した
- メモリ: 実行環境（64ビット）で VM 約 570 KB（空のアプリ約 460 KB）。端末ではおよそ半分の見込み
- 本体の拡張の候補（今は回り道で済んでいる）:
  - `TileMap.from_bytes(str)`（今は private の load_packed を呼んでいる）
  - スプライトが絵の透過色（0x01 など）を使う、または8コマより多く持てる
  - TileSheet の透過色を選べる
  - TileMap の walkable_tiles は 30番未満のタイルしか速く引けない（今は使わず CELL 区画で持つ）
  - 改善案は family-mruby 側に書いた: `fmruby-core/doc/game_tiles_sprites/plan.md`（2026-12-14）。
    描画の実装は2つ（graphics-audio と display_local）あり、上限も不具合も別。
    **この実行環境は Linux 版で、P4 と同じ display_local で描く**（fmruby-core の sim ではない）

## 本体の改善を取り込み、回り道を外す（2026-12-14）

- 本体（fmruby-core develop）に入ったもの: 透過色の直し（display_local が鍵を RGB888 と読んでいた）、
  `SpriteInstance#source_rect=`、Modern の上限 256 枚・16 コマ、`TileMap.from_bytes`、TileSheet の
  `transparent_color:`、TileRing の `clear_color`（既定 0）と `invalidate`。ユーザが develop の版を手で
  実行環境に入れた。調べ用アプリ `.work/rpg_probe3` で、どれもあることを確かめた（版の表示は 3.5.3 のまま）
- 外したもの:
  - `RdTileMap < TileMap` → `TileMap.from_bytes(@bin.slice("FMAP"))`
  - 人ごとに 8 枚の SpriteImage を切り出していたのをやめ、`chars.png` 1枚の SpriteImage を全員で使う。
    `RdView#place` はコマが変わったときだけ `source_rect=` を送る。絵の数は人の数によらず1枚
  - 「色 0 が透ける、黒は (36,0,0)」の約束 → 透ける所は PNG で透けたまま焼き、透過色 0x01 で読む。
    実行環境で、人の縁取りの黒がそのまま黒く出て、透ける所に濃い青 (0,0,85) が残らないことを確かめた
- 残したもの: 地図のまわりの水増し（見た目の決まり、ユーザ決定）。CELL 区画（縁と通れるかを持ち、
  本体の歩ける表とは役目が違う）。RdJson（J1 は本体で解消済みだが、P4 で測ってから外す）
- ついでに: ダンジョンの外の暗い灰色 (23,23,23) は、(36,36,0) のオリーブに丸まっていた（第1段から）。
  黒を使えるようになったので、とても暗い色は黒に焼く
- 測ったこと: 地図に入った直後の全面の押しが 22 ms → 約 37 ms（TileRing がマスごとに塗る分、
  448 マス × 約 0.03 ms）。歩いている間は1列ぶんなので差は小さい。VM 約 563 KB（前と同じくらい）
- フィールド ↔ 城を行き来し、4人の向き（下・上・左）と歩きのコマを見た
- 公開の前に: 改善の入ったリリースを `runtime/release.env` に入れ、manifest に `app_min_os` を付ける
