# RPG エディタ E6・E7 の指示書: イベントの言葉を揃える

> 企画: apps/rpg_demo/doc/editor.md の「イベントの言葉を揃える」(決めたことはそこが正)。
> 前の段: report_e1〜e5.md、仕組み: round_trip.md

E6 (読む) を終えて確認してから E7 (動詞) に進む。段ごとにコミットを分ける。

## E6 読む

### エンジン (apps/rpg_demo/engine)

`RdScript` (event.rb) に窓口を足す。窓口は event.rb の近く (例 `engine/script_view.rb`) に小さなクラスで置き、
中では `RdGame`・`RdWorld` を読むだけにする。イベントの書き手から `@game` を触らなくて済むこと。

| 言葉 | 中身 |
|---|---|
| `party` | 並び順の仲間。`size`・`leader`・`[:id]` (いなければ nil)・`include?(:id)`・`ids`・`each`/`any?`/`all?`/`map`/`count` (Enumerable で足りるなら) |
| 仲間 (`party[:id]`、`party.leader`) | `id`・`name`・`level`・`hp`・`max_hp`・`mp`・`max_mp`・`exp`・`next_exp`・`power`・`armor`・`speed`・`alive?`・`asleep?`・`poisoned?`・`equipped?("名")`・`equip` (名前の並び)・`knows?("呪文")` |
| `bag` | `["薬草"]` は個数 (無ければ 0)・`has?("名")`・`items` (名前の並び)・`size` |
| `money` | 所持金の額 |
| `flags` | `[:f]` と `[:f] = true/false` |
| `vars` | `[:v]` (無ければ 0) と `[:v] = n`。整数だけ。`vars[:v] += 1` が書けること |
| `me` | 今動いているイベントの持ち主: `id` (人なら id、宝箱・調べる所・踏む所は地図と座標から作る名前)・`x`・`y`・`first_time?` (このイベントが初めて動いたか)・`self[:a]` 読み書き (イベント専用の記録、ツクールのセルフスイッチ) |
| `player` | `map` (名前のシンボル)・`x`・`y`・`facing` (:up など)・`in?(:map)` |
| `stats` | `steps`・`battles`・`wins`・`escapes`・`play_time` (秒)・`saves` |
| 乱数 | Ruby の `rand(n)` が端末 (mruby) とホストの両方で使えるか確かめる。使えなければ `rand` を足す |

- `vars`・`me.self`・`me.first_time?` の記録・`stats` は RdGame に持たせ、セーブに入れる。古いセーブに
  無い項目は空・0 として読む (E3 の「知らない名前は読み飛ばす」と同じ考え)。セーブの "version" を上げるかは読んで決める
- `first_time?` の記録の付け方 (最初に動いた時点で付くのか、終わった時点か) は、`once`
  の使い道 (「初めて話した時だけ」) が素直に書けるほうを選び、event.rb の冒頭に書く
- **今の問いの言葉 `flag?`・`has?`・`gold?`・`in_party?` を消し**、scenario/events/*.rb を新しい形に書き直す。
  書き直しの形 (エディタが作る形と同じにする):
  - `flag?(:f)` → `flags[:f]`、`set :f` / `clear :f` は残す (動詞)
  - `has?("x")` → `bag.has?("x")`
  - `gold?(n)` → `money >= n`
  - `in_party?(:id)` → `party.include?(:id)`
  - ゲームの動きは変えない (同じ条件・同じ結果)
- event.rb の冒頭の言葉の一覧を書き直す (読む言葉・書ける所・動詞の 3 つに分けて)

### エディタ (tools/rpg_editor)

- 「もし」の条件の部品を足す。ツクールの条件分岐の並び (スイッチ・変数・セルフスイッチ・タイマー以外・アクター・
  向き・お金・アイテム・武器防具) を目安に、決まった形をブロックにする:
  - `flags[:f]`、`vars[:v] <比較> n` (`==`・`!=`・`>=`・`<=`・`>`・`<`)、`me.self[:a]`、`me.first_time?`
  - `party.include?(:id)`、`party[:id].level <比較> n` (`hp`・`mp` も)、`party.leader.level ...`、
    `party[:id].equipped?("x")`・`poisoned?`・`alive?`、`party.size <比較> n`
  - `bag.has?("x")`、`bag["x"] <比較> n`、`money <比較> n`
  - `player.facing == :up`、`player.in?(:map)`、`stats.<名> <比較> n`
  - `!`・`&&` の扱いは今と同じ。`||` を足すかは読んで決める (足すなら全部が && か全部が || の 1 段だけ)
- 値を入れるブロック: `vars[:v] = n`・`vars[:v] += n` (`-=` も)・`flags[:f] = true/false`・`me.self[:a] = true/false`
- この形から外れた書き方は今どおり「Ruby のまま」の箱。往復 (round_trip.md) の決まりは変えない
- 名前の参照 (`lib/refs.rb`): `party[:id]` などの仲間の id、`bag[...]`・`equipped?` の品物、`knows?` の呪文を
  照らし合わせる。`vars`・`flags`・`me.self` の名前は、どこで書いてどこで読むかの一覧が出せるとよい
  (書かれずに読まれるだけの名前を知らせる。止めはしない)
- 条件の部品の言葉の日本語は、今の画面の言い方に揃える

### 確認

- `rake rpg_editor` に足す: 新しい形の条件・値を入れるブロックの往復が差分なし、全イベントのファイルを
  何も変えずに保存して差分なし、書き直した rpg_demo のイベントが全部ブロックになる (Ruby の箱が増えないこと)
- 古いセーブ (版 2) が読めること。`test/old_save.rb` に足す
- エンジンで: 新しい言葉を使うイベントを 1 つ足した仮のシナリオで、ランタイム (別の名前のコンテナ) で動かす
  (台詞に値を出して画面で確かめる)。足した仮のイベントは残さない
- `rake` (apps) が通ること

## E7 動詞

ツクールのイベントコマンドを目安に、今の DSL に無いものを足す。端末で無理なく描けるものだけ。

- 演出: `wait ms`、フキダシ (`balloon :id, :surprise` など。絵が要るなら今の素材から作れる範囲、
  無理なら文字で)、人を動かす (`move :id, :up, :up, :left`、`me` も)、向かせる (`turn :id, :left`・
  `face_player`)、画面 (`fade_out`・`fade_in`・`shake`・`flash`)、効果音 (`se :name`、今の RdSound の名前)、
  曲を変える (`bgm :name`、戻すのも)
- 数を変える: `heal :id, n`・`hurt :id, n` (倒れる処理を通す)・`exp :id, n` (レベルが上がれば上がる表示)・
  `level_up :id`・`learn :id, "呪文"`・`equip :id, "名"`。`:id` の代わりに `:all` を受けるか読んで決める
- 人: `person ... appear: :flag` (`gone:` の逆)
- 入力: `number "いくつ？", max: 99` (数を返す)、`pick_item "どれを？"` (名前か nil を返す)
- 流れ: 共通の処理 `scenario/events/common.rb` (メソッドを書けば全部のイベントから呼べる)、`game_over`、
  `save_menu`
- エディタ: 各動詞のブロック (選ぶもの: 仲間・品物・呪文・効果音・曲・向き)。`refs.rb` に名前を足す
- event.rb の冒頭の一覧に足す

### 確認

- E6 と同じ型 (往復・参照・`rake`)。演出はランタイムで画面を数枚撮って確かめる (`.work/rpg_editor/shots/e7_*`)

## 決まりごと

- `/home/kishima/fmrb/wt/rpg-editor` (dev/rpg-editor) だけ。ユーザの checkout (~/fmrb/family-mruby-apps) は読むだけ
- engine・scenario・tools の直しは美しい形になる場合だけ。**遊びの結果は変えない** (今のイベントは同じに動く)
- 公開リポジトリ: コードのコメントは ASCII、実在の IP・ホスト名・端末名を書かない
- ランタイムは別の名前のコンテナ (`FMRB_APPS_CONTAINER`・`FMRB_APPS_PORT` を自分のものに)、終わったら down。
  共有の fmrb-apps-runtime は使わない
- コミットの件名は `rpg_editor: ...` / `rpg_demo: ...`。push はしない
- 端末のメモリ: 窓口のオブジェクトは呼ぶたびに大きなものを作らない (使い回すか、軽い Struct 程度)

## 止まる条件 (止まって report に書いて返す)

- 今のイベントの動き (遊び) が変わる直し方しか無いとき
- 端末の mruby で動かない書き方しか無いとき (例: 演算子の代入が窓口で効かない)
- 絵の素材を新しく足さないと作れない演出 (報告して、その言葉は後回し)
- 見立てと違う事実が出たとき

## report

tools/rpg_editor/doc/report_e6.md と report_e7.md: 足した言葉の一覧 (エンジン・エディタ・参照)、
セーブの形、書き直したイベントの数、確認、決めたこと (first_time? の時点、|| を足したか、:all など)、残件
