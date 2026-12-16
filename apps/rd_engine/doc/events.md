# イベントの書き方

- 2026-12-16: 書いた (rd_engine 1.2.0、RPG エディタ E13)
- 2026-12-16: 続けて書いた `say` をエディタで 1 つの欄にまとめる形を 3 章に足した (RPG エディタ E14)
- 2026-12-16: リージョン (`encounter ..., region:`・`player.region`) と、メソッドの引数をそのまま言う `say text` を足した
  (rd_engine 1.3.0、RPG エディタ E15)

ゲームを書く人のための、イベント (`scenario/events/<地図>.rb` と `scenario/events/common.rb`) の書き方の一覧。
言葉の正は rd_engine の `engine/event.rb` の頭、エンジンとゲームの約束は [contract.md](contract.md)。

イベントはそのまま動く Ruby で、RPG エディタはそれを読んで画面のブロックとして見せる。**この一覧の形で書いた所は
ブロックになり**、エディタの欄で直せる。それ以外の書き方 (繰り返し、変数を渡す、エディタと違う字下げ・括弧など) は
「Ruby のまま」の箱になる。箱は書いたとおりに残り、画面ではテキストとして直せる。**箱になっても、遊ぶ結果は同じ**
(エンジンが動かすのは Ruby で、ブロックか箱かはエディタの見え方だけ)。

一覧の例は `rake rpg_editor` が 1 つずつエディタに読ませ、ブロックになることを確かめている
(`<!-- check: ... -->` の下の表とコードの欄)。名前 (`:elder`・`"薬草"` など) は例で、ゲームにあるものを書く。

## 1. 地図に置くもの

ファイルの一番上に書く。`do ... end` の中身は 3 章の命令 (例の `do ... end` は中身を省いた形)。

<!-- check: top -->
| 語 | 例 | 意味 |
|---|---|---|
| 人 | `person :elder, look: "Mage-Blue", at: [5, 5] do ... end` | 見た目 (game.json の looks)・場所。話しかけると中身が動く |
| 人の向き・歩く | `person :kid, look: "Archer-Purple", at: [9, 12], dir: :left, walk: 2 do ... end` | `dir:` は書かなければ下、`walk:` は家から歩き回る広さ (0: 立っている) |
| いなくなる | `person :guard, look: "Soldier-Blue", at: [12, 15], gone: :asked do ... end` | フラグが立つと地図に出ない |
| 現れる | `person :dancer, look: "Mage-Red", at: [14, 8], appear: :lamp_lit do ... end` | フラグが立ってから地図に出る |
| 声 | `person :elder, look: "Mage-Blue", at: [5, 5], voice: :low do ... end` | その人の台詞の音 (`high` `low` `soft`、`:none` で鳴らない)。書かなければ game.json の `voice` |
| 鍵語の順 | `person :dancer, look: "Mage-Red", at: [14, 8], appear: :lamp_lit, walk: 1 do ... end` | `look:` `at:` ほかの鍵語はどの順でもよい。エディタは書いた順のまま保存する |
| 宝箱 | `chest at: [2, 2], item: "銅の鍵"` | 開けると道具 |
| お金の宝箱 | `chest at: [13, 2], gold: 120` | 開けるとお金 |
| 調べる | `search at: [16, 5] do ... end` | そのマスか、その前で調べるキー |
| 踏む | `step at: [9, 13] do ... end` | そのマスに乗ると動く |
| 着いたとき | `arrive do ... end` | 歩いてこの地図に入ったときとタイトルの後。warp・ヌケミチで来たときは、`arrive: true` が付いているときだけ |
| 敵が出る | `encounter every: 20, foes: [:jelly, :bat], most: 3` | およそ `every` 歩に 1 回、1〜`most` 体 (`most:` は書かなければ 3) |
| 敵が出る所 | `encounter every: 18, foes: [:bee], area: [0, 0, 20, 10]` | 四角 (x0, y0)-(x1, y1) の中だけ。最初に当てはまった行が使われる |
| 敵が出るリージョン | `encounter every: 18, foes: [:bee], region: 2` | 地図に塗ったリージョン 2 のマスだけ (下の「リージョン」。1.3.0 から) |
| 所とリージョン | `encounter every: 18, foes: [:bee], area: [0, 0, 20, 10], region: 2` | 両方を満たすマスだけ |
| 外への道 | `outside :field, 8, 22, :down` | ダンジョン: ヌケミチで出る先 (カエリミチは使えない) |
| 外への道 (場所) | `outside :field, :well` | 出る先を、その地図の名前の場所で |
| 外への道と着いたとき | `outside :field, :well, arrive: true` | 出た先の地図の arrive を、呪文の後に動かす (1.2.0 から) |
| 曲 | `music :town` | 地図の曲 (scenario/sounds/town.fmsq) |

リージョンは、地図のマスに塗る番号 (1〜9)。エディタの地図のタブの「リージョン」の道具 (番号を選んで塗る・四角・
塗りつぶし・消す) で塗る。地図のテキスト (`scenario/src/maps/<地図>.txt`) では、最後の `--- regions` の後に、地図の
行と同じ並びで 1 マス 1 文字 (`.` は塗っていない) に書かれる。塗っていない地図にはこの部分が無い。

## 2. 共通のメソッド (common.rb)

`scenario/events/common.rb` の一番上の `def` は、どのイベントからも名前で呼べる。中身は 3 章の命令。

<!-- check: top -->
| 語 | 例 | 意味 |
|---|---|---|
| メソッド | `def rest_here(text) ... end` | 引数は括弧の中に書く (括弧が無い・1 行の def は箱) |
| 引数なし | `def cheer ... end` | 呼ぶときは `cheer` |

メソッドの中で、その引数をそのまま台詞にする `say 引数` は「台詞 (引数)」のブロックになる。引数の名前を変えたら、
この台詞の欄でも選び直す。メソッドの中でその引数に入れ直している (`text = ...`) ときと、引数でない変数・式
(`say text + "！"`) は箱のまま。

<!-- check: top -->
```ruby
def rest_here(text)
  say text
  recover
  se :heal
end
```

呼ぶ側は 3 章の「メソッドを呼ぶ」。エディタの「名前を一括で変える」で「メソッド」を選ぶと、def と呼ぶ所を
一緒に変える。

## 3. 中身の命令

`do ... end` の中に 1 行ずつ書く。上から順に動く。

<!-- check: stmt -->
| 語 | 例 | 意味 |
|---|---|---|
| 会話 | `say "長老「よく来たな。」"` | 窓に出し、キーを待つ。`\n` で改行 (窓は 3 行) |
| フラグを立てる | `set :asked` | |
| フラグを消す | `clear :asked` | |
| フラグに入れる | `flags[:door_open] = true` | `true` か `false` |
| 変数に入れる | `vars[:coins] = 3` | 整数。書くまでは 0 |
| 変数に足す | `vars[:coins] += 1` | |
| 変数から引く | `vars[:coins] -= 1` | |
| この物の記録 | `me.self[:told] = true` | その人・その所だけの記録 (セーブに入る) |
| 数を選ばせる | `vars[:n] = number "いくつ？", max: 9` | 0〜max を選ばせて変数に入れる |
| 渡す | `give "薬草"` | |
| 取る | `take "銅の鍵"` | |
| お金 | `gold 50` | 負の数で払う |
| 仲間に入れる | `join :seri` | members.json の id。地図のその id の人が隊に入る |
| 立ち去る | `leave :guard` | 地図のその人がいなくなる (入り直すと戻る。`gone:` と組にする) |
| 戦う | `battle :jelly, :bat` | 結果を使うなら 4 章の条件に書く |
| ボスと戦う | `battle :akarikui, boss: true` | 逃げられない |
| 店 | `shop "薬草", "銅の剣"` | 売り買い |
| 宿 | `inn 4` | 1 人の値段。泊まった所が全滅の後に起きる所になる |
| 教会 | `church` | 倒れた仲間を生き返らせる |
| 回復 | `recover` | 立っている全員の HP・MP を戻す (ただ) |
| 移る (場所) | `warp :village, :plaza` | 名前の場所へ、その向きで。イベントは移った先で続く |
| 移る (座標) | `warp :village, 12, 9, :up` | 向きは書かなければ今のまま |
| 移って着いたとき | `warp :village, :plaza, arrive: true` | 移った先の arrive を、このイベントが終わった後に動かす (座標の形でも。1.2.0 から) |
| おしまい | `ending` | クレジットからタイトルへ (イベントの最後に) |
| 待つ | `wait 500` | ミリ秒 |
| フキダシ | `balloon :player, :surprise` | `:player` は先頭、`me` はこの人。種類は `:surprise` `:question` `:music` `:heart` `:anger` `:silence` `:sweat` |
| 人を動かす | `move me, :up, :up, :left` | 1 マスずつ |
| 向かせる | `turn :guard, :left` | |
| こちらを向く | `face_player` | この人が隊の方を向く |
| 暗くする | `fade_out` | |
| 明るくする | `fade_in` | |
| 揺らす | `shake 800` | ミリ秒 (書かなければ 400) |
| 光らせる | `flash` | |
| 効果音 | `se :heal` | engine/sound.rb の `SE` の名前 |
| 曲を変える | `bgm :boss` | `bgm` だけで地図の曲に戻す |
| HP を戻す | `heal :all, 30` | `:all` は全員、ほかは仲間の id |
| ダメージ | `hurt :yuu, 5` | 全員倒れると家で起きる |
| 経験値 | `exp :all, 100` | |
| レベルを上げる | `level_up :seri` | |
| 呪文を覚える | `learn :seri, "ヒバナ"` | |
| 装備させる | `equip :yuu, "銅の剣"` | 前の物は袋へ |
| ゲームオーバー | `game_over` | タイトルへ (イベントの最後に) |
| セーブの画面 | `save_menu` | |
| メソッドを呼ぶ | `rest_here "石がほのかに光っている。"` | common.rb の def。値は文字列・数・シンボル・`true`/`false`、数は def に合わせる |
| メソッドを呼ぶ (括弧) | `rest_here("石がほのかに光っている。")` | 括弧で書いてもよい |
| 引数なしで呼ぶ | `cheer` | |
| メモ | `# ここから 2 階` | 行まるごとのコメント。空行もそのまま残る |

選ばせる (`choose`) は 2 つの文の組で書く。選んだ番号で `when` に分かれる。

<!-- check: top -->
```ruby
person :grocer, look: "Soldier-Blue", at: [5, 7] do
  i = choose "道具屋「何にする？」", "買う", "話す", "やめる"
  case i
  when 0
    shop "薬草", "毒消し草"
  when 1
    say "道具屋「井戸には気をつけな。」"
  else
    say "道具屋「またどうぞ。」"
  end
end
```

`when 0 then say "..."` のように、1 つの命令を `then` の後に書いてもよい。

長い会話は `say` を続けて書く。間に空行・コメント・ほかの命令を挟まずに 2 つ以上続いた `say` は、エディタでは
1 つの「会話 (台詞をまとめて)」の欄にまとまり、**空行で次の `say` に分かれる** (1 つの台詞の中の改行は窓の改行)。
保存すると今までどおり 1 行に 1 つの `say` を書くので、読み戻すと同じ欄になる。中身が空の `say` と、中に空行を含む
`say` はまとめず、1 つずつの欄のまま。

<!-- check: top -->
```ruby
person :elder, look: "Mage-Blue", at: [5, 5] do
  say "長老「よく来たな。」"
  say "長老「井戸の奥から\n冷たい風が吹いてくる。」"
  say "長老「気をつけて行くのだぞ。」"
end
```

## 4. 条件 (if・unless・elsif)

`if 条件` ... `elsif 条件` ... `else` ... `end`、`unless 条件` ... `end`。条件は下の形を、全部 `&&` か全部 `||` で
つなぐ。比べる形でないものは前に `!` を付けてよい。

<!-- check: cond -->
| 語 | 例 | 意味 |
|---|---|---|
| フラグ | `flags[:asked]` | 立っているか |
| フラグが無い | `!flags[:asked]` | |
| 変数 | `vars[:coins] >= 3` | `==` `!=` `>=` `<=` `>` `<` |
| この物の記録 | `me.self[:told]` | |
| 初めて | `me.first_time?` | この物の 1 回目の間ずっと |
| 仲間にいる | `party.include?(:seri)` | |
| 仲間の人数 | `party.size >= 2` | |
| 仲間の数値 | `party[:seri].level >= 5` | `level` `hp` `max_hp` `mp` `max_mp` `exp` `next_exp` `power` `armor` `speed` |
| 先頭の仲間 | `party.leader.hp < 10` | |
| 仲間の状態 | `party[:seri].alive?` | `alive?` `asleep?` `poisoned?` |
| 装備している | `party[:yuu].equipped?("銅の剣")` | |
| 呪文を覚えている | `party[:seri].knows?("ヒバナ")` | |
| 持ち物 | `bag.has?("星のかけら")` | |
| 持ち物の数 | `bag["薬草"] >= 2` | |
| お金 | `money >= 100` | |
| 向き | `player.facing == :up` | `==` か `!=` |
| いる地図 | `player.in?(:village)` | |
| 立っている所 | `player.x >= 3` | `player.y` も |
| 今いるマスのリージョン | `player.region == 2` | 隊の先頭が立つマスに塗った番号 (塗っていなければ 0)。1.3.0 から |
| 記録の数 | `stats.wins > 3` | `steps` `battles` `wins` `escapes` `play_time` (秒) `saves` |
| 選んだ持ち物 | `pick_item("どれを渡す？") == "薬草"` | 袋から選ばせ、その名前と比べる |
| 戦って勝つ | `battle(:akarikui, boss: true)` | 勝てば真。全滅するとイベントはそこで終わる |
| はい・いいえ | `ask "手伝ってくれる？"` | はいで真。条件にはこれだけを書く (`&&` でつながない) |
| かつ | `flags[:asked] && party.include?(:seri)` | |
| または | `bag.has?("銅の鍵") \|\| money >= 50` | |

## 5. 同じ意味でも Ruby の箱になる書き方

左の形は箱になる (遊ぶ結果は右と同じ)。画面で直したいなら右の形に書き換える。エディタは、箱がこの形のどれかに
当たるとき、箱の下に「こう書けばブロックになります: ...」と出す (知らせるだけで、書き換えはしない)。この表と
エディタの知らせは同じ一覧 (tools/rpg_editor/lib/near_miss.rb) から来ていて、`rake rpg_editor` が食い違いを止める。

<!-- check: rewrite -->
| 箱になる | ブロックになる | 違い |
|---|---|---|
| `if party[:seri]` | `if party.include?(:seri)` | 値の真偽 (`party[:id]` は、いなければ nil) |
| `if flags[:asked] == true` | `if flags[:asked]` | `== true` を付けない |
| `if !(money > 3)` | `if money <= 3` | 比べる形に `!` を付けず、比べ方を変える |
| `vars[:coins] = vars[:coins] + 1` | `vars[:coins] += 1` | 足す・引くは `+=` `-=` で |
| `gold(50)` | `gold 50` | 命令は括弧なし (メソッドを呼ぶときは括弧があってもよい) |
| `say 'やあ'` | `say "やあ"` | 文字列は `"` で |
| `warp :village, :plaza, arrive: false` | `warp :village, :plaza` | `arrive:` は `true` のときだけ書く |
| `battle :akarikui, boss: false` | `battle :akarikui` | `boss:` も同じ |
| `flags[:asked] = 1` | `flags[:asked] = true` | フラグは `true`/`false` |

次のものは、ブロックの形が無いので箱のままでよい。

- 繰り返し (`3.times { ... }`、`while`)、変数を使う所 (`give item`、メソッドの引数をそのまま言う `say text` のほか)、
  式で組み立てた名前 (`flags[x]`)
- 後ろに置く `if` (`say "..." if flags[:a]`)、行の後ろのコメント
- `&&` と `||` の混ざった条件、`else` のある `unless` (`if !...` に書き換える)、`case` (`choose` の後の形のほかは)
- 自分で書いた Ruby のメソッドを、common.rb の外に置いたもの・値でない引数で呼ぶもの
- 1 行の def、括弧の無い引数の def

## 6. 版

- `voice` (game.json・`person ... voice:`): rd_engine 1.1.0 から
- `warp ..., arrive: true`・`outside ..., arrive: true`: rd_engine 1.2.0 から
- `encounter ..., region:`・`player.region` (と地図のリージョン): rd_engine 1.3.0 から

使うゲームは `.app.toml` の `app_requires_min` をその版にする ([contract.md](contract.md) の 5 章)。
