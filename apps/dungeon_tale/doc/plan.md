# Dungeon Tale 計画

セッションをまたいで引き継ぐための記録。**今どうなっているか**をここに書き、
**どうやってそうなったか**は `notes.md` に書く。シナリオ言語の詳しい書き方は
`../SCENARIO.md`。

## 目的

Family mruby（Modern、426x240）で遊べる、一人称視点のダンジョン RPG。
ウィザードリィのような「4人パーティで迷宮を潜り、町で鍛えて、また潜る」遊び。

- ジャンルだけを借り、名前・魔物・呪文・絵などはすべてオリジナルにする
- 王道ファンタジー風
- エンジンとシナリオ（データ）を分け、シナリオは作者（プログラムを書ける人）が
  Ruby のシナリオ言語で書き足していく
- メモリは常に節約し、コードはきれいに保つ（large_memory を使ってもよいが、
  それに甘えない）

## 作り

### ディレクトリ

```
apps/dungeon_tale/
  dungeon_tale.app.rb    アプリ本体: 画面の配置と入力だけ。ルールは持たない
  dungeon_tale.app.toml  manifest。app_files = ["engine/", "scenario/"]、app_min_os = "3.4.0"
  dungeon_tale.png       ストア用の画像（戦闘画面）
  engine/                エンジン（端末に入る）
  scenario/              シナリオ一式（端末に入る）。丸ごと差し替えれば別の物語
  SCENARIO.md            シナリオ言語の説明（端末には入らない）
  doc/                   この計画とノート（端末には入らない）
  tools/                 PC 専用ツール（chunky_png が要る）
  art/                   素材の元画像と CREDITS.md（CC0）
```

### engine/（クラス名はすべて Dt で始まる）

| ファイル | 役割 |
|---|---|
| `game.rb` | DtGame: ゲームの状態と規則の中心。モード、メッセージ（最大4行）、町、セーブ、階の出入り |
| `floor.rb` | DtFloor: 1階分の地図。セルごとに4辺の種類（2ビット×4）を整数1つで持つ。自動マップ |
| `party.rb` | DtMember（能力、装備、状態異常、成長）、DtParty（袋、位置、歩行時の毒） |
| `battle.rb` | DtFoe / DtFoeGroup / DtBattle: 命令の入力→素早さ順に1行動ずつ再生 |
| `camp.rb` | DtCamp: 迷宮内での回復呪文・道具の使用 |
| `town.rb` | DtTown: 宿屋・馬小屋・寺院・商店・迷宮へ・はじめから |
| `shop.rb` | DtShop: 種類→品物→（装備品なら）誰が、の順に聞く |
| `dsl.rb` | シナリオ言語: DtText、DtEvent、DtFloorDsl（階を作る）、DtScript（イベントの中の self） |
| `event.rb` | DtEventRunner（記録した手順を再生）、DtChoice（イベントの選択肢メニュー） |
| `scenario.rb` | DtScenario: JSON の表を読み、言語を1つ選び、階のファイルを読み込む |
| `save.rb` | DtSave: セーブファイルの読み書き（一時ファイルに書いてから置き換える） |
| `view.rb` | DtView（焼き込み済みの遠近アトラスから3D 風の視界を描く）、DtMinimap |
| `layout.rb` | DtLayout: 視界のパネル配置（アプリと焼き込みツールが共有する） |
| `ui.rb` | DtPartyPanel、DtMenuPad（2列×3段のボタン）、DtFoeView（魔物の絵） |

**メニューの共通インターフェース**（DtBattle、DtCamp、DtTown、DtShop、DtChoice）:
`labels`、`enabled?(i)`、`choose(i)`、`cancel`、`cancellable?`、`actor`。
DtMenuPad が描く。戻れるメニューは最後の枠が「戻る」になるので、選択肢は5つまで。
戻れないメニューは6つまで。

**DtGame のモード**: WALK、ASK（はい/いいえ）、BATTLE、CAMP、OVER（全滅）、
TOWN、WAIT（会話の「次へ」待ち）、CHOICE（イベントの選択肢）。

### scenario/

| ファイル | 中身 |
|---|---|
| `scenario.json` | タイトル、`floors`（階ファイルの順番）、方角、`look`、`town`（名前、宿代、寺院の基本料、`shop` の品目）、`levels`（次のレベルまでの経験値）、`jobs`、`party`、`spells`、`text`（共通の文） |
| `monsters.json` | 魔物: name, sprite, hp, power, armor, speed, exp, gold, 省略可で hits（攻撃回数）、inflict（["poison", 30] のように状態異常とその確率%） |
| `items.json` | 道具: name, kind（weapon / armor / heal / mana / cure）, price, power または armor, jobs（装備できる職業） |
| `floors/b1.rb`, `b2.rb` | 各階（シナリオ言語） |
| `common.rb` | どの階からも `play` で呼べる場面（scenario.json の `common` で指定。常にメモリにある） |
| `gfx/look_stone.png` | 石壁の遠近アトラス（`tools/bake_look.rb` で作る） |
| `gfx/monsters.png` | 魔物の絵を32px で横に並べたもの（`tools/bake_monsters.rb`） |
| `gfx/town.png` | 町の絵 252x168（`tools/bake_town.rb`） |

- 文はすべて `{"ja": ..., "en": ...}`。読み込み時に端末の言語の方だけを残す
- 呪文: `kind` は harm / heal / ward / cure、`target` は enemy / group / ally / party
- 職業: `grow`（レベルアップ時の伸び幅 [最小, 最大]）、`spells`（[[呪文, 覚えるレベル], ...]）

### シナリオ言語（詳しくは SCENARIO.md）

```ruby
floor "地下２階", en: "B2F" do
  start 0, 0, :east
  encounters 12, [[:kobold, 2, 3]], [[:shade, 1, 2]]
  map <<~MAP
    +-+-+
    |u h|
    +-+-+
  MAP
  event :h do
    talk "老いた冒険者" do
      line "南の奥に石の番人がおる。"
      choose "何を聞く？", "番人のこと", "何も" do |i| ... end
    end
  end
end
```

- 階のファイルは、その階に入るときに `eval("proc do\n" + 中身 + "\nend")` で
  proc にし、DtFloorDsl で `instance_eval` する。読み込む前に `GC.start`
- イベントのブロックは DtScript を self にして実行する。言ったこと・したことは
  「手順」（小さな Array）として記録し、後から順に再生する
- 待ちのある命令（ask、choose、talk の line、fight）は、その後に起きることを
  ブロックで受け取る（picoruby に Fiber がないため）
- 条件（`flag?`、`count`、`has?`、`gold?`、`level?`）は、そのブロックが始まった時点の状態で判定する
- イベントの起き方: 入ったとき（既定）、`bump: :east`（ぶつかったとき）、`search: true` /
  `search: :east`（探したとき。向きを指定できる）
- `zone :dark / :quiet, x, y, w, h`: 暗闇（視界が黒く、地図に残らない）、呪文が使えない
- カウンター: `add :name, n`、`count(:name)`。`clear :name` で 0 に戻る
- 場面: `scene :name do ... end`（common.rb か階のファイル）を、イベントから `play :name` で呼ぶ。
  場面はその場に書いたのと同じに動く（引数はない）
- `recover`: 生きている仲間の HP・MP を満たし、状態異常を治す

### セーブ

`/home/dungeon_tale.save.json`（ランタイムでは `.work/user/home/`）。町にいるとき
（戻ったとき、休んだとき、買い物のたび）に自動で書く。

```
{"version": 1, "gold", "members": [{level, exp, hp, mp, max_hp, max_mp, power, armor,
 speed, weapon, gear, status}], "bag": {id: 個数}, "flags": {名前: true}, "counts": {名前: 数},
 "seen": {"階番号": "0101…"}, "opened": {"階番号": [x, y, 方向, …]}}
```

一度だけのイベントは `"階番号:文字"` のフラグで覚える。壊れたセーブは無視して新しく始める。

### 画面（426x240、全画面）

```
+-------------------------+  +----------------+
| 視界 252x168 (4,4)      |  | 場所の名前      |
|  町では町の絵           |  | 座標 方角   金  |
|  戦闘では魔物の絵と一覧  |  | パーティ / 地図 |
+-------------------------+  |  (x262, w160)   |
| メッセージ 4行 (4,176)   |  +----------------+
| 幅240px = 全角20文字     |  | ボタン (y172〜) |
+-------------------------+  +----------------+
```

- **キーボードだけで遊ぶ。** タッチの入力はない
- 歩行中は右下にキーの案内（4行: ↑↓ 進む・下がる、←→ 向き、C 呪文 / F 探す、Tab 地図・仲間）。
  文は scenario.json の `help_*`（`"キー|説明"` の形）。WASD、Enter / Space（探す）、P（地図・仲間）も効く
- 右の欄（地図 / 仲間）は Tab / P で切り替える
- 暗闇のマスでは視界が黒くなる
- メニュー: 2列×3段のボタンで選択肢を見せる。キーは矢印・Enter・Esc（戻る）・1〜6
- はい/いいえ（Y・Enter / N・Esc）、次へ（Enter・Space・↓）、全滅時は「何かキーで町から」

## これまでに決めたこと

すべて 2026-12-07。

- ウィザードリィ風の一人称ダンジョン RPG を段階的に作る。中身はオリジナル
- 対象は Modern（426x240）だけ。`large_memory = 1`。それでも省メモリに気を配り、コードはきれいに保つ
- 世界観は王道ファンタジー
- 題名は「ダンジョン物語」を英語にした **Dungeon Tale**（日英共通）、ID は `dungeon_tale`
  （最初の仮 ID `deep_maze` から変更）
- エンジンとデータを分ける
- 壁と床のテクスチャは CC0 だけ、ドット絵風。Claude が探して取得し、出典を記録する
  （OpenGameArt「Dungeon Crawl 32x32 tiles」）。魔物と町の絵も同じ素材集から取った
- テクスチャは実行時に変形せず、PC で遠近アトラスに焼き込む（メモリと速度のため）
- 第1〜4段のあとは、Claude のおすすめ順（はじめから → 店とアイテム → 状態異常 → ストア準備）で進める
- 区切りごとにコミットする（`git add` と `git commit` は許可なしで実行してよい設定にした）。プッシュはユーザーが頼んだとき
- **シナリオは JSON ではなく Ruby の DSL で書く。** 書くのはユーザーかプログラムを書ける人
- DSL の書き方（`go`、`talk` / `line`、`choose`、`fight` のブロックなど）は提示した案で了承
- **ディレクトリ付きの配布を使う**（main で app_files にディレクトリを書けるようにした。3.4.0 以降が必要）。
  engine/ と scenario/ に分ける案は Claude の提案で、そのまま進めた
- 魔物・道具・職業などの表は JSON のまま（表はデータなので、JSON のほうが読み込みもメモリも軽い）。
  最初は Claude の判断で、2026-12-07 にユーザーが「JSON のまま」と決めた
- 長い文は実行時に折り返さない。点検ツールで幅を超えた行を警告する（Claude の判断）
- 第7段（DSL の拡張）を地下3階より先にする（ユーザーが Claude のおすすめどおり選んだ）
- 「探す」ボタンは、歩行パッドの「仲間/地図」ボタンと入れ替えた。切り替えは右の欄のタップと Tab に移した
  （パッドは 2段×3列のまま。4列にするとボタンが細くなりすぎる。Claude の判断。次の決定で置き換え）
- **キーボードだけで遊ぶ前提にする**（2026-12-07、ユーザー。ウィザードリィにも歩行ボタンはない）。
  歩行パッドを外し、その場所にキーの案内を出す。タッチの入力も外す（Claude の判断。キーボード前提なら要らないため）。
  メニュー（戦闘・町など）のボタン表示は、選択肢の一覧として残す（数字キー 1〜6 と矢印・Enter で選ぶ）
- 場面は引数を取らない（picoruby に `instance_exec` がないため。違いはイベント側に書く）

## 段の一覧

| 段 | 中身 | 状態 |
|---|---|---|
| 1 | JSON から1階分の迷宮を作り、3D 風に歩ける | 済 |
| 2 | イベント（メッセージ、質問、フラグ、ワープ、回転床、階段、鉄格子） | 済 |
| — | CC0 テクスチャ（石壁・扉・鉄格子）、遠近アトラスの焼き込み | 済 |
| 3 | 戦闘とパーティ（4人、呪文、キャンプでの回復、ボス） | 済 |
| 4 | 町（宿屋・馬小屋・寺院）、セーブ、レベルと呪文の習得 | 済 |
| 5a | はじめから（セーブを消す） | 済 |
| 5b | 商店、装備（武器・防具）、道具の袋 | 済 |
| 5c | 状態異常（毒・眠り）、毒消し、浄化 | 済 |
| 5d | ストア用の画像、validate、registry | 済 |
| 6a | engine/ と scenario/ へのディレクトリ分け | 済 |
| 6b | シナリオ言語（Ruby DSL）、会話、選択肢、点検ツール、SCENARIO.md | 済 |
| 7 | DSL の拡張:「探す」ボタン、マスの性質（暗闇、呪文封じ）、カウンター、どの階からも呼べる場面、`recover` | 済 |
| 7b | キーボードだけで遊ぶ: 歩行パッドとタッチ入力を外し、キーの案内を出す | 済 |
| 8 | 地下3階以降、宝箱、罠、新しい魔物 | 予定 |
| 9 | 実機（Tab5 / P4-Nano、3.4.0 以上）で試す | 予定 |
| 10 | PR を出してストアに公開する | 予定（ユーザーが頼んだら） |

## 次にやること

1. 8（地下3階以降、宝箱、罠、新しい魔物）。第7段の書き方を使う
2. テストが `.work/` にあってコミットされていない。`apps/dungeon_tale/test/` のような、端末に入らない場所へ移すか決める
3. ストア用の画像を撮り直す（今のものはテスト用に書き換えたセーブで撮ったので、オルンに「眠」の印が付いている）
