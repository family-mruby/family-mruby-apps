# RPG エディタ E6 の報告: イベントの言葉を揃える (読む)

> 指示書: instruction_e6.md。企画: apps/rpg_demo/doc/editor.md の「イベントの言葉を揃える」

## 1. エンジンに足した言葉

窓口は `engine/script_view.rb` の小さなクラス群。中では RdGame・RdWorld を読むだけで、イベントの書き手は
`@game` を触らない。窓口は RdScript を作るときに 1 度だけ作って使い回す。仲間の窓口 (`party[:id]`) だけは
呼ぶたびに作るが、中身は仲間への参照 1 つの軽いもの。

| 言葉 | 中身 |
|---|---|
| `party` | `size`・`leader`・`[:id]` (いなければ nil)・`include?(:id)`・`ids`・`each`・`map`・`any?`・`all?`・`count` |
| `party[:id]`・`party.leader` | `id` `name` `level` `hp` `max_hp` `mp` `max_mp` `exp` `next_exp` `power` `armor` `speed` `alive?` `asleep?` `poisoned?` `equipped?("名")` `equip` (名前の並び、空きは除く) `knows?("呪文")` |
| `bag` | `["薬草"]` (個数、無ければ 0)・`has?("名")`・`items`・`size` |
| `money` | 所持金 |
| `flags` | `[:f]`・`[:f] = true/false` |
| `vars` | `[:v]` (無ければ 0)・`[:v] = n`。整数以外は ArgumentError。`vars[:v] += 1` が書ける |
| `me` | `id`・`x`・`y`・`first_time?`・`self[:a]` (読み書き、まだ無ければ nil、false か nil を入れると消える) |
| `player` | `map` (シンボル)・`x`・`y`・`facing`・`in?(:map)` |
| `stats` | `steps`・`battles`・`wins`・`escapes`・`play_time` (秒)・`saves` |
| 乱数 | Ruby の `rand(n)` がそのまま使える (エンジンの他の所も使っている。ランタイムで確かめた) |

- Enumerable は使わず、`each` などを while で書いた (端末の Ruby に合わせ、ブロックの呼び出しを減らす)
- `me.self` のために `def self` というメソッドを持つ。端末の mruby で動くことをランタイムで確かめた。
  1 行の def (`def self = ...`) は読み違えるおそれがあるので普通の def にした

### 消した言葉と書き直し

`flag?`・`has?`・`gold?`・`in_party?` を RdScript から消し、scenario/events を書き直した。

| 前 | 後 |
|---|---|
| `flag?(:f)` | `flags[:f]` |
| `has?("x")` | `bag.has?("x")` |
| `gold?(n)` | `money >= n` (使っている所は無かった) |
| `in_party?(:id)` | `party.include?(:id)` |

6 ファイル・22 行・24 か所。中で同じ RdGame のメソッドを呼ぶので、条件も結果も前と同じ。`set`・`clear` は動詞として残した。

### me (今動いているイベントの持ち主)

| 持ち主 | `me.id` | 記録の名前 (セーブの中) | `me.x`・`me.y` |
|---|---|---|---|
| 人 | 人の id (`:king`) | `<地図>/<id>` | 話しかけた時に立っている所 |
| 調べる・踏む | `:<地図>_search_<x>_<y>` など | `<地図>/search_<x>_<y>` | その場所 |
| 着いたとき | `:<地図>_arrive` | `<地図>/arrive` | 隊のいる所 |

人の id は地図ごとに重なりうるので、記録は地図の名前を頭に付けて分けた。宝箱・扉・メニュー・道中の戦闘など
エンジン自身のイベントには持ち主が無い (記録も付かない)。中身の無い人 (「特に変わったものはない」) も付けない。

### first_time? の時点 (決めたこと)

**イベントが動き始めた時点で記録を付け、その 1 回目の間ずっと true** にした。`if me.first_time?` で
「初めて話した時だけ」が素直に書け、途中で戦闘に負けてイベントが切れても 2 回目は false になる。終わった時点で
付ける形だと、1 回目が負けで切れたとき次がまた「初めて」になる。event.rb の冒頭に書いた。

### 統計の数え方

- 歩数: 先頭が 1 マス歩き終えるたび (RdWorld#arrived)
- 戦闘・勝ち・逃げ: RdWorld#battle の結果で (イベントの戦闘も道中の戦闘も)。負けは戦闘の数にだけ入る
- 遊んだ時間: RdWorld#update の時刻の差を足す。題の画面の間は数えない。1 秒を越える間 (アプリが止まっていた等) は 1 コマ分
- セーブ: RdWorld#save_game が書く前に 1 足す (書いたセーブに自分の回数が入る)

どれも遊びの結果には使わない (数えるだけ)。

## 2. セーブの形

"version" を 2 から 3 に上げた。中身が増えた印で、読む側は版を見ずに、無い項目を空として読む。

```
"vars": {"talks": 2}, "self": {"town/fisher": {"n": true}}, "seen": ["town/fisher"],
"stats": {"steps": 12, "battles": 1, "wins": 1, "play_time": 95, ...}
```

- 古いセーブ (版 2) は vars・self・seen・stats が空・0 で読む (E3 の「知らない名前は読み飛ばす」と同じ考え)
- 遊んだ時間は内部ではミリ秒、セーブには秒で入れる (1 秒未満は落ちる)

## 3. エディタ

### 「もし」の条件の部品

| 部品 (画面) | 書く形 |
|---|---|
| フラグ | `flags[:f]` |
| 変数 | `vars[:v] <比較> n` |
| この物の記録 | `me.self[:a]` |
| 初めて動いた | `me.first_time?` |
| 仲間にいる | `party.include?(:id)` |
| 仲間の人数 | `party.size <比較> n` |
| 仲間の数値 | `party[:id].<level・hp・max_hp・mp・max_mp・exp・next_exp・power・armor・speed> <比較> n` (先頭の仲間なら `party.leader`) |
| 仲間の状態 | `party[:id].alive?`・`asleep?`・`poisoned?` |
| 装備している | `party[:id].equipped?("x")` |
| 呪文を覚えている | `party[:id].knows?("呪文")` |
| 持ち物 | `bag.has?("x")` |
| 持ち物の数 | `bag["x"] <比較> n` |
| お金 | `money <比較> n` |
| 向き | `player.facing == :up` (`!=` も) |
| いる地図 | `player.in?(:map)` |
| 記録の数 | `stats.<steps・battles・wins・escapes・play_time・saves> <比較> n` |
| 戦って勝つ・はい・いいえ | 今どおり |

比較は `==` `!=` `>=` `<=` `>` `<`。「でない」(`!`) は比べない部品にだけ付く。比べる部品の否定は比較の向きで書く
(`!(money > 3)` は「Ruby のまま」の箱)。

### || を足した (決めたこと)

条件のつなぎを「かつ」「または」から選べる。**全部が `&&` か全部が `||` の 1 段だけ**。混ざったもの
(`a || b && c`)・括弧は「Ruby のまま」。モデルは if と elsif ごとに `or: true` (`&&` のときは書かないので、
今のブロックの JSON は前と同じ)。

### 値を入れるブロック

| ブロック | 書く形 |
|---|---|
| 変数 | `vars[:v] = n`・`vars[:v] += n`・`vars[:v] -= n` |
| フラグに入れる | `flags[:f] = true/false` |
| この物の記録に入れる | `me.self[:a] = true/false` |

`vars[:a] = "x"`・`vars[:a] *= 2` などは「Ruby のまま」。往復の決まり (round_trip.md) は変えていない。
round_trip.md の例と「ブロックになるもの」は新しい形に直した。

### 名前の参照 (lib/refs.rb)

- 追う所を足した: `bag.has?("x")`・`bag["x"]`・`party.include?(:id)`・`party[:id]`・`.equipped?("x")`・
  `.knows?("呪文")`。データベースの名前の変更がこれらにも届く。`has?`・`in_party?` は外した
- 記録の一覧 `Refs#records`: フラグ (`set`・`clear`・`flags[:f] =` で書く、`flags[:f]`・人の `gone:` で読む)・
  変数・`me.self` (物ごと: 名前は `<地図>:<物の行>:<名前>`) の、書く所と読む所。`+=` は読むと書くの両方
- 書かれずに読まれるだけの名前 `Refs#unwritten` は、イベントの画面の右に「読まれるだけの名前」として出す。保存は止めない
- イベントの画面の候補に、変数・この物の記録・呪文の名前を足した

## 4. 確認

- `rake rpg_editor`: 全部通る。足したもの:
  - 17 種の条件の部品と 3 種の値を入れるブロック、`||` が全部ブロックになり、書き戻すと同じ文
  - 古い言葉 (`flag?(:a)`)・`||` と `&&` の混ざり・否定した比較・`true` との比較・数でない値・`*=` は「Ruby のまま」
  - 記録の一覧: 読まれるだけの名前を見つける (見本で 2 つ)。rpg_demo には無い
  - 窓口で読む名前 (`party[:mina]`・`equipped?`・`knows?`・`bag[...]`) を参照として追う
  - 書き直した 8 つの events: 物 69 個が全部ブロック (「Ruby のまま」は 0)、書き戻すと同じバイト、HTTP で何も変えずに
    保存して差分なし。ブロックで「もし」を足す試験は `bag.has?` の形で書かれる
  - 古いセーブ (old_save.rb): 版 2 のセーブが vars・記録・seen・統計を空で読み、ほかは前どおり。版 3 で
    vars・記録・初回の記録・統計 (遊んだ時間は秒に丸めて) がセーブを通って戻る
- `rake` (apps): 通る。エンジンを直したので registry.json・registry.tsv の rpg_demo の行を作り直してコミットに入れた
- ランタイム (別の名前のコンテナ・別のポート、develop の native .deb を FMRB_DEB で): 町の漁師の頭に新しい言葉を
  使う 4 行を仮に足し、エディタの「試す」(町 (12, 11)・上向き・Lv 3・フラグ quest・薬草 2 つ) で話しかけた。
  1 回目「回数1 初true / town 12,11 up / 金0 薬草2 歩0」「ユウ Lv3 HP46 / 記録true fisher 12,10 / 乱3 旗true 人1」、
  2 回目「回数2 初false」。端末の mruby で `vars[:v] += 1` (窓口の演算子の代入)・`me.self[:n] = true`・
  `def self`・`rand` が動いた。写しは `.work/rpg_editor/shots/e6_0_title.png`〜`e6_3_second_talk.png` (git の外)。
  仮の行は戻した

## 5. 残件

- `me.self` に入れる値はブロックでは true/false だけ。手で書けば数も入る (エンジンは受ける)
- 同じ地図に同じ id の人が 2 人いると、記録と初回の記録を分け合う (今のシナリオには無い)
- 記録の一覧は画面に出すだけで、フラグ名などの一括の置き換えは無い
