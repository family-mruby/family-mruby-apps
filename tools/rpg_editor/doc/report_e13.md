# RPG エディタ E13 の報告: E11 で決めること 4 つと、イベントの書き方の説明書

> 指示書: instruction_e13.md。前の段: report_e1〜e12.md、エンジンの約束: apps/rd_engine/doc/contract.md
>
> 実装はサブ (Opus)。サブの側では .md の報告を書き込めなかったため、この本文はサブの返した本文から親が置いた。

止まる条件には当たらなかった。rpg_demo のファイルは doc (editor.md のリンク) のほかは変えていない。エンジンの変更は
`arrive: true` を書いたときだけ効くので、rpg_demo の遊びは変わらない。途中でユーザから足された 2 つ (説明書を
エディタから開く・箱の下の知らせ) も入れた (5 章)。

## コミット

| コミット | 件名 |
|---|---|
| 031dbf1 | rd_engine: warp and outside take arrive: true to start the map's arrive (1.2.0) |
| 522d3a4 | rd_engine: a guide to writing events, the forms the editor shows as blocks |
| 2139f25 | rpg_editor: person keywords in any order, calls of common.rb's methods, warp arrive |
| 821ef5a | star_well: back to the village with arrive: true after the boss (rd_engine 1.2.0) |
| ae10ceb | rpg_editor: open the events guide from the editor, and hint the block form beside near-miss Ruby boxes |

registry.json / tsv は 031dbf1 と 821ef5a に入れた。

## 1. 人の鍵語はどの順でも読む

- `person :id, ...` の鍵語 (`look:` `at:` `dir:` `walk:` `gone:` `appear:` `voice:`) はどの順でもブロックになる
- エディタの順と違うときだけ、モデルに書いた順 (`"order"`) を持ち、保存はその順で書く。値を変えても順は変わらない。
  新しく付けた鍵語はその後ろ、消した鍵語は消える。新しく足した人はエディタの順
- rpg_demo のように順どおりの人には `"order"` が付かない (今までのモデルと同じ)
- 写し: `e13_person_order.png` (`appear:` を `walk:` の前に書いた人を開き、歩く範囲を変えて保存。行の順はそのまま)

## 2. `if party[:seri]` は今のまま。説明書

- 説明書 `apps/rd_engine/doc/events.md` (常体) を置いた。地図に置くもの・common.rb のメソッド・中身の命令・条件を、
  語ごとに 1 行の例で並べた。選ぶ (`choose`) はコードの欄で 1 つ
- 5 章「同じ意味でも Ruby の箱になる書き方」に、箱になる形とブロックになる形を並べた (`if party[:seri]` →
  `if party.include?(:seri)` ほか 9 行)。箱でも遊ぶ結果は同じことを頭と 5 章に書いた
- contract.md と rpg_demo/doc/editor.md からつないだ。round_trip.md にも書き足した
- 説明書の `<!-- check: ... -->` の下の表とコードの欄を `rake rpg_editor` が読み、1 行ずつエディタに読ませる
  (地図 19・命令 47・条件 24・コード 1・書き換え 9)。地図と命令は書き戻して同じ文になること、条件は if の条件に
  なること、書き換えは左が箱・右がブロックであることを確かめる

## 3. common.rb のメソッドを呼ぶブロック

- 命令「共通のメソッドを呼ぶ」(`call`): common.rb の一番上の def から選び、値を欄で書く。値は文字列・数・シンボル・
  true/false。数は def に合わせる。`( )` の印で `name(...)` の形
- 読む側: `name 値, ...` / `name(値, ...)` / `name` で、name が common.rb の def にあり、値の数が合うときだけブロック。
  無い名前・合わない数・値でない引数 (変数など)・鍵語・ブロック付きは箱のまま。メソッドを消すと呼ぶ文は箱に戻るだけ。
  エディタの言葉 (say・give など) と同じ名前の def は数えない
- 保存の前に、呼ぶメソッドがあること・値の数が合うことを確かめ、合わなければ書かない
- 名前の一括変更に「メソッド (common.rb)」を足した。def の名前と、全部のイベントのファイルの呼ぶ所を一緒に変える。
  もうある名前・エディタの言葉・無いメソッドは断る
- star_well の `rest_here "..."` (2 か所) はブロックになった。star_well で箱に残るのは common.rb の `say text` だけ
- 写し: `e13_call_method.png`

## 4. warp に `arrive: true`

- `warp :map, :place, arrive: true` と `warp :map, x, y[, :dir], arrive: true` で、着いた地図の arrive を、その warp を
  したイベントが終わった後、その地図を描いた更新の終わりに動かす (タイトルの後と同じ道)。1 つのイベントで warp を
  何度かしたときは最後の warp が決める。書かなければ今のまま
- `outside :map, ..., arrive: true` も揃えた (ヌケミチで出た先の arrive を呪文の後に動かす)
- rd_engine 1.1.1 → **1.2.0**。contract.md に書いた
- エディタ: warp のブロックと外への道の欄に「着いたときのイベントを動かす」の印。`arrive: false` は箱
- star_well: ボスの後の `warp :village, :plaza, arrive: true`。村の arrive に「星のかけらを持っていたら『村に帰って
  きた！祠に戻そう』」を足した。requires_min を 1.2.0 に
- ランタイム (専用のコンテナ、終わって down): star_well を well2 のボスの前から始め、ボスに勝つと村へ移り、そのまま
  村の arrive が動いた (`e13_warp_arrive_balloon.png`・`e13_warp_arrive.png`)。作ったセーブでは村の arrive が一度も
  動いていないので、出たのは初めての台詞の方。足した枝は画面では見ていない (窓に収まることはエディタの検査で確かめた)

## 5. ユーザから足された 2 つ

### 説明書をエディタから開く

- イベントのタブに「書き方」。押すと別のタブで説明書が開く。サーバがゲームのエンジン (`EngineDir.of`) の
  `doc/events.md` を、なければこの checkout の rd_engine のものを、小さな Markdown の読み手 (lib/guide_html.rb) で
  HTML にして配る (`GET /guide`、gem は足していない)
- 写し: `e13_guide.png`

### 箱の下の知らせ

- `lib/near_miss.rb` に「書き換え一つでブロックになる形」の一覧を置いた (9 つ: `party[:id]` の真偽 →
  `party.include?(:id)`、`== true`、`!(a > n)`、`v = v + n`、括弧の付いた命令、`'...'`、`arrive: false`・`boss: false`、
  フラグに 1)。箱の文をこの一覧で書き換え、書き換えた文が全部ブロックとして読めるときだけ、箱の下に
  「こう書けばブロックになります: ...」と出す。知らせるだけで、書き換えはしない
- 説明書 5 章の表はこの一覧と同じもので、行ごとに `rake rpg_editor` が比べる。各行の例に知らせが出ること、知らせる形が
  ブロックになることも確かめる
- 写し: `e13_nearmiss_hint.png` (`if party[:hero]` の箱の下に `if party.include?(:hero)`)

## 6. 確認の結果

- `rake rpg_editor`: all checks passed (243 件)
- `rake` (apps): selftest・validate 40 アプリ問題なし・registry は入れたものと同じ
- 親の検収: 両方を流し直して通った。作業木がきれいなこと、差分に手元の値が無いこと、rpg_demo の変更が doc の 1 か所
  だけなこと、説明書の頭と、箱の知らせ・エディタから開いた説明書の写しを見た

## 7. 残件

- エディタの「ランタイムで試す」のセーブ作り (mksave.rb) は、レベルの表より高いレベルを頼むと終わらない (star_well は
  20 まで、30 で止まった)。直していない
- 村の arrive の「村に帰ってきた」の枝はランタイムで見ていない
- 呼ぶブロックの値は値だけ (変数・式は箱)。`say text` のような def の中の変数は今までどおり箱
- 知らせの一覧は 9 つ。`else` のある `unless` のような、行をまたぐ書き換えは入れていない (説明書には箱のままのものとして書いた)
