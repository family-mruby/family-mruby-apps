# RPG エディタ E15 の報告: リージョンと細かい残件

> 指示書: instruction_e15.md。前の段: report_e1〜e14.md、エンジンの約束: apps/rd_engine/doc/contract.md
>
> 実装はサブ (Opus)。サブの側では .md の報告を書き込めなかったため、この本文はサブの返した本文から親が置いた。

止まる条件には当たらなかった。rpg_demo と star_well 本体のファイルは変えていない (変えたのはエンジンと道具と doc)。
エンジンの変更は `region:`・`player.region`・塗った地図 (`REGN`) があるときだけ効くので、2 つのゲームの遊びは
変わらない。焼き直した 2 つのゲームの地図はコミットしたものとバイト単位で同じ。

## コミット

| コミット | 件名 |
|---|---|
| 305c743 | rd_engine: regions, a layer of numbers painted on a map's squares (1.3.0) |
| ba237a7 | rpg_editor: paint regions on the map, and use them in encounters and conditions |
| 8a4d4b6 | rpg_editor: say of a method's parameter, as in common.rb's rest_here, is a block |
| 31a1efe | tools: from_core leaves rpg_demo alone, apps/rpg_demo being the original now |

registry.json / tsv は 305c743 に入れた (rd_engine の版とハッシュ)。ゲームの行は変わらない。

## 1. リージョン

### 地図のテキスト

塗った地図だけ、命令の欄の後ろに `--- regions` の部分を置く。コメントの行 (作るとき 1 行入れる) の後に、地図の行と
同じ並びで 1 マス 1 文字 (`.` は 0、`1`〜`9`)。地図の行の真下に同じ形で並ぶので、手で読み書きしやすい。

```
exit 19 5 well1 top
--- regions
# a square's region: . none, 1 to 9 (encounter region:, player.region)
........................
............222222222...
```

- 塗っていない地図は今のテキストのまま (部分を書かない)。全部のマスを消すと部分ごと消え、元の文に戻る
- RdMapText (tools/map_text.rb) が読み書きする。変えていなければバイトのまま。大きさの違う層・知らない文字は止める
- 地図の大きさを変えると (MapOps の右と下)、層も一緒に足す (`.`)・削る

### 焼く

make_maps.rb が新しいチャンク `REGN` に入れる: 枠なしの地図の 1 マス 1 バイト (0〜9)、行ごと。1 つでも塗ったマスが
ある地図だけ持つ。塗っていない地図のバイトは前と同じ (試験で確かめる)。

### エンジン (1.3.0)

- `RdMap#region(x, y)`: 地図を読んだ String から 1 バイト読むだけ。`REGN` が無い・地図の外は 0
- `encounter every: 20, foes: [...], region: 2`: その番号のマスだけで出る。`area:` と両方を書いたら両方を満たすマス。
  最初に当てはまった行が使われる決まりはそのまま (RdWorld#zone)
- `player.region`: 隊の先頭のいるマスの番号 (0: 塗っていない)。E6 の見え方 (`player.x`・`player.facing` ...) に揃えた
- contract.md に書き、版を 1.3.0 に上げた (rd_engine.app.toml と RD_ENGINE_VERSION)。`REGN` を持たない地図は古い
  エンジンでも読める

### エディタ

- 地図のタブの道具の列に「リージョン」: 番号 (1〜9) を選び、塗る (G)・四角・塗りつぶし・消す。塗りつぶしは、押したマスと
  同じタイルで同じリージョンのつながったマス (何も塗っていない地図で全部が埋まらないように。全体は四角で塗れる)
- 層は番号ごとの半透明の色と番号の文字で重ねて描き、「リージョン」の印で表示の on/off。リージョンの道具を選ぶと
  表示が on になる。マスの欄とカーソルの位置にも番号を出す
- 戻す・やり直すは地図の他の変更と一緒。保存で層を送る
- 敵の出方: イベントのタブの「敵が出る」に「リージョン」の欄 (書かない / 1〜9)。地図のタブの「敵が出る (範囲・
  リージョン)」でも選んだ行のリージョンを選べ、そのリージョンのマスに枠が付く。`region:` が 1〜9 のときだけ
  ブロック (0 や 10 は箱のまま、生成では断る)
- 条件のブロック「今いるマスのリージョン」(`player.region == n`、比べ方は 6 つ)
- 戦闘バランスの道具の地方の一覧に `region` も載せた (表示は変えていない)
- 説明書 events.md: 1 章に `region:` の 2 行と塗り方、4 章に `player.region`、6 章に版。例は説明書の確認に入る

### 確かめ

- 写し: `e15_1_regions_map.png` (star_well の写しの野原に 2・3 を塗り、ペンで 5 を 3 マス。リージョン 2 の敵を選んで
  枠)、`e15_2_encounter_region.png` (イベントのタブの「敵が出る」のリージョンの欄)、`e15_3_region_condition.png`
  (`if player.region == 2` のブロック)
- ランタイム (自分のコンテナ、終わって down): star_well の写しの野原にリージョン 2 を塗り、出方を
  `encounter every: 2, foes: [:bat], most: 1, region: 2` の 1 行だけにした。塗っていないマスを 16 歩で戦いは無し
  (`e15_4_runtime_outside_region.png`)、リージョン 2 に 1 歩入るとヨルコウモリと戦いになった
  (`e15_5_runtime_region_battle.png`)

## 2. 細かい残件

### ヌケミチで外へ出る (outside)

直すところは無かった。rpg_demo の写し (初めの隊に rita を足し、洞穴の敵を消し、野原に arrive を足した) で:

- 洞穴 (4, 3) からリタのヌケミチ → `rd_engine: map field (5, 36)`、cave_gate の場所に下向きで出た。野原の arrive は
  動かない (`e15_6_runtime_outside.png`)
- 洞穴の `outside :field, :cave_gate, arrive: true` にして同じことをすると、出た先で野原の arrive が動いた
  (`e15_7_runtime_outside_arrive.png`)

### from_core.rb の rpg_demo

表から rpg_demo を外し、理由を「ファームの木から離れたアプリ」の説明の後に書いた (apps/rpg_demo/ が元で、ファームの
game/rpg_demo とは別のゲーム。写すと上書きしてしまう)。`from_core:check` の出力の rpg_demo の行は 212 行から 0 行に
なった。midi_apu の表にあるファームの `app/game/rpg_demo/bgm.fmsq` (ファームの側のファイル) はそのまま。

### `say text`

- common.rb の def の中で、その def の引数 (普通の引数と省略できる引数) をそのまま言う `say 名前` を「台詞 (引数)」の
  ブロックにした。欄では def の引数から選ぶ。「+ 命令を足す」にも出す (引数のある def だけ)
- 箱のままのもの: def の中でその引数に入れ直している (`text = ...`)、引数でない名前、`say(text)`、式
- 保存は、台詞 (引数) がその def の引数を指していなければ断る (読み戻しの確認だけでは箱として通ってしまい、呼んだときに
  初めて止まるため)
- star_well の common.rb は全部ブロックになった (E13 の試験の「`say text` だけ箱」を「全部ブロック」に直した)
- 説明書の 2 章に書き (例は確認に入る)、5 章の「変数を使う所」の行を直した。round_trip.md にも 1 行
- 写し: `e15_8_say_arg.png`

## 確認

- `rake rpg_editor`: all checks passed (261 件)。足したもの (20 節): 塗って保存すると部分が付き読み戻せる、`REGN` が
  焼けて塗っていない地図は前と同じバイト、`RdMap#region` と `RdWorld#zone`、大きくして戻すと同じ文、全部消すと元の文・
  大きさの違う層は断る、`region:` のブロックと箱、台詞 (引数) のブロックと箱と保存の断り
- `rake` (apps): validate 40 apps no problems、registry はコミットしたものと同じ
- ランタイムは 1 と 2 の outside だけ。コンテナは down した
- 親の検収: 両方を流し直して通った。作業木がきれいなこと、差分に手元の値が無いこと、rpg_demo と star_well のファイルが
  変わっていないこと、写し (塗った地図・リージョンでの戦闘) を見た

## 決めたこと

- **層は命令の欄の後ろの `--- regions` の部分**: 地図の行と同じ形で並べるのが手で一番読み書きしやすい
- **`REGN` は枠なしの地図の大きさ**: ゲームとイベントが使う座標で引けるため
- **リージョンは 1〜9**: 1 文字で書けるため。0 は「塗っていない」
- **塗りつぶしは同じタイルで同じリージョン**: 何も塗っていない地図で押すと地図全部が埋まるのを避けた
- **台詞 (引数) は普通の引数と省略できる引数だけ**: `*rest` や鍵語の引数は値の形が台詞と限らないので箱のまま

## 残件

- 敵の範囲・リージョンの外から中へ歩いて入ると、1 歩目で戦いになる (地図に入ったときの猶予は、入った所が出る所でないと
  0 から数えるため)。`area:` でも前から同じで、rpg_demo の遊びが変わるので触っていない
- リージョンの塗りつぶしの範囲 (同じタイルに限る) は使ってみて決め直してよい
- `player.region` はランタイムでは見ていない (エンジンの試験と、ブロックの読み書きだけ)
