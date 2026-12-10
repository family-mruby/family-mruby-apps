# 調査メモ: `eval` がコンパイルしたものを解放しない

Family mruby 本体のセッションで調べるための引き継ぎ。dungeon_tale（family-mruby-apps の
`app/dungeon_tale` ブランチ）の作業中、2026-12-07 に見つけた。

## なぜ問題か

dungeon_tale は、階とイベントを Ruby の DSL（`scenario/floors/*.rb`）で書き、端末で
`eval("proc do\n" + ファイルの中身 + "\nend")` して読む。古い階を捨てて `GC.start` すれば
メモリが戻る想定だったが、戻らない。

いまは回避として「階ごとに1回だけ eval して proc を持ち続ける」（`engine/scenario.rb` の
`@compiled`）。これで増え続けはしないが、行った階のコードがすべて残るので、
**サイズを気にせず大きなゲームを作るには、eval で作ったコードが GC で解放されることが必要**。

## 起きていること（測定）

- 環境: family-mruby-apps のランタイム（`runtime/release.env` の FMRB_VERSION=3.3.0、Linux 版、64 ビット）、
  `large_memory = 1`（プール 3145728）。端末（32 ビット）では測っていない
- 測り方: アプリ内で同じ操作を N 回繰り返し、毎回 `GC.start`、終わったら止まる（`on_update` が 100000 を返す）。
  止まった後に MCP の `app_ps` の `mem_used` を見る。N=5 と N=45 の差を 40 で割る

| 1回ごとに繰り返したこと | mem_used（N=5 → N=45） | 1回あたり |
|---|---|---|
| `eval("1 + 1")` | 973008 → 1009624 | 約 0.9KB |
| 2.3KB の DSL ファイルを `eval("proc do\n...\nend")`、結果は捨てる | 1025920 → 1483824 | 約 11.4KB |
| 同じファイルの地図部分（391 バイトのヒアドキュメント）だけ | 986104 → 1113856 | 約 3.2KB |
| 同じファイルの地図以外（イベントのブロック）だけ | 1025328 → 1448576 | 約 10.6KB |
| 1回だけ eval した proc を、毎回 `instance_eval` し直す（回避後） | 983776 → 983776 | 0 |

- 結果を変数に持たず捨てても、`GC.start` しても戻らない。量はコードの大きさに比例する
- 間隔 5ms で「町 → 地下1階 → 地下2階 → 町」を回すと、1秒たたずに NoMemoryError で落ちた
  （`used=2477776 largest_free=5136 frag=1285`）

## 最小の再現

`.work/eval_leak/eval_leak.app.rb`（`app_run app: ".work/eval_leak"` で動かす）:

```ruby
ROUNDS = 5          # 5 と 45 で1回ずつ動かし、止まった後に app_ps の mem_used を比べる

class EvalLeakApp < FmrbApp
  def on_create
    @n = 0
    GC.start
  end

  def on_update
    return 100_000 if @n >= ROUNDS
    eval("1 + 1")
    @n += 1
    GC.start
    puts "eval_leak: done #{@n}" if @n == ROUNDS
    20
  end
end
```

`.work/eval_leak/eval_leak.app.toml`:

```toml
app_screen_name = "eval_leak"
app_id = "eval_leak"
large_memory = 1
default_window_width = 120
default_window_height = 60
```

期待: N=5 と N=45 の mem_used が同じ。
今（3.3.0）: N=5 で 431472、N=45 で 466544。40 回で 35072 増える（1回 約 877 バイト）。2026-12-07 に確認。

## 原因の見当（ソースを読んだだけ。試していない）

`fmruby-core/components/picoruby-esp32/picoruby/mrbgems/picoruby-eval/src/mruby/eval.c` の
`create_proc_from_string`:

```c
mrc_irep *irep = mrc_load_string_cxt(cc, &code, len);   // コンパイラが作る irep: refcnt = 1
...
proc = mrb_proc_new(mrb, (const mrb_irep *)irep);        // proc.c で mrb_irep_incref → refcnt = 2
...
//  mrc_irep_free(cc, irep);                             // ← コメントアウトされている
mrc_ccontext_free(cc);
```

- コンパイラ側の irep は `refcnt = 1` で作られる（`mruby-compiler/src/codegen.c` 508 行、285 行の注釈）
- `mrb_proc_new`（`picoruby-mruby/lib/mruby/src/proc.c` 64 行付近）は `mrb_irep_incref` する
- 作った側の参照（1）を誰も手放さないので、proc が GC で消えても refcnt は 1 のまま残り、irep（と子の irep、
  プール、シンボル表）が解放されない、と考えられる
- 本家 mruby のコード生成では、proc を作った直後に作った側の参照を `mrb_irep_decref` している（はず。要確認）

直し方の候補: `mrb_proc_new` の後に `mrb_irep_decref(mrb, (mrb_irep*)irep);`。
確かめること:
- mrc の irep（`mrc_irep`）が、`mrb_irep_decref` → `mrb_irep_free` でそのまま解放できるか
  （構造が同じか、アロケータ（`mrc_malloc` / `mrb_malloc`）が同じプールか、`mrc_resolve_intern` の後のシンボル）
- `mrc_irep_free(cc, irep)` をコメントアウトした理由（proc が使っている間に解放してしまった、など）
- `mrb_binding_eval` も同じ関数を通る
- アプリ本体の読み込み（`fmruby-core/main/app/fmrb_app.c` の `mrc_load_string_cxt`）は1回だけなので影響は小さい
- 1回の `eval("1 + 1")` で約 0.9KB は、irep だけにしては大きい。`mrc_ccontext` やパーサのプールに残りがないかも見る

## 直ったら、アプリ側ですること

- `engine/scenario.rb` の `@compiled` をやめ、入るたびに eval して、古い階を捨てて `GC.start` すれば戻る形に戻せる。
  そうすればメモリには、今いる階の分しか残らない
- dungeon_tale の `.work/probe_mem/`（コミットしていない測定用アプリ）の `:floor` / `:round` で、
  N を変えても mem_used が変わらないことを確かめる
- 直ったランタイムの版を `app_min_os` にする（古い端末では、今の回避のままにするか決める）
