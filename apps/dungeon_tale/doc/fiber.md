# Fiber がほしい（本体への引き継ぎ、2026-12-08）

Dungeon Tale のイベント（会話・質問・選択肢・戦闘）を、プレイヤーの入力を待ちながら上から順に走らせたい。
Family mruby 3.4.0 には `Fiber` が無い（ランタイムで `Object.const_defined?(:Fiber)` が false、使うと NameError）。
本体に Fiber（mruby-fiber）を入れる作業は本体のセッションで行う。それまでゲームの開発は休止する。
→ 3.5.0（2026-12-09）で入った。

## ゲームでの使い方

```ruby
# イベントのブロックを Fiber で走らせる（on_event の中から resume する）
@fiber = Fiber.new { script.instance_eval(&event.block) }
@fiber.resume

# DSL の側: 入力が要る所で止まる
def ask(text)
  show_question(text)
  Fiber.yield          # キーが来たら resume(true / false) で戻る
end
```

シナリオ（floors/*.rb、common.rb）は `eval("proc do\n...\nend")` で作った proc を
`instance_eval(&proc)` で走らせる。Fiber.yield はその中の、さらに `if` やメソッド呼び出しの中から呼ぶ。

## 入ったら確かめること（ランタイムと P4-Nano 実機の両方で）

mruby の Fiber は C の関数をまたいで yield できない。次のそれぞれの中から `Fiber.yield` して、
`resume` で戻れるかを見る。確かめるコードは `.work/probe/probe.app.rb` に書いてある（コミットはしていない）。

1. 素の Fiber（`resume` の値と `Fiber.yield` の値の受け渡し、`alive?`）
2. 普通のメソッドの中
3. `instance_eval(&proc)` のブロックの中（いちばん大事。イベントはこれで走る）
4. `eval` で作った proc を `instance_eval` したものの中
5. `Array#each`、`Hash#each` のブロックの中
6. `proc.call` の中
7. `on_create` で作った Fiber を、`on_event` の中から `resume` する（`on_event` は C の `_spin` から呼ばれる）

**結果（2026-12-09、Family mruby 3.5.0 のランタイム）: 1〜7 すべて戻れた。** さらに、Fiber の中で
`eval` → `GC.start` → 新しいコードの中で `Fiber.yield` も通った（階段で別の階へ行くイベントがこの形になる）。
これで 7f を行った。
**実機（P4-Nano、3.5.0、2026-12-10）**: 町 → 地下1階に入る（再起動なし）、骸骨兵2体と戦って勝つ、階段の問いに N で
「今はやめておいた。」まで動いた。on_event から resume して待つ形が基板でも通った。
基板を最新のファームウェアにし、ランタイムを 3.5.1 にしてからも、戦闘・「いいえ」・「はい」で町へ、まで同じように動いた。

あわせて実機で測ること（まだ）:

- Fiber 1つが使う VM のメモリ（`FmrbApp.ps` の `mem_used` の差）。イベント1つにつき Fiber 1つを作って捨てる
- `on_event` の中で resume したときの C スタック（`stack_water`）。アプリは `task_stack_kb = 32`
  （7e で、`on_event` の中の eval が 16KB をあふれさせたため）
- 止まったままの Fiber が GC で回収されること（イベントの途中で町に戻るなど）
