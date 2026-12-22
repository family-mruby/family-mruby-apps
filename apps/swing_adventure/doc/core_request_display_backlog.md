# 本体への連絡: 描く側に命令がたまった時の、再起動と気づけない遅れ

2026-12-22、P4-Nano（3.7.0-67-ga82ac2e1-dirty）、横スクロールの試作 `swing_adventure`（全画面 426x240、30 fps）で見つけた。
アプリは、たまらない描き方に変えて避けた。大事な順に 3 つ。原因は本体の中のことなので調べていない。

## 1. 本体が落ちて再起動する（1 回。シリアルのログあり）

1. 毎こま、`draw_tile_raw` で 426x240（抜け色なし）と 426x150（抜け色 0x01）の景色を全画面の canvas に描き、`present`
   （横にずらすので、つなぎ目がある時はそれぞれ 2 命令）。別の canvas に地図とスプライト 21 個
2. 十数秒で命令がたまる。その状態で `create_canvas_gfx(width: 512, height: 240, z_offset: 1)` を呼ぶ
3. 待ち切れず `Failed to create canvas: -6 (RuntimeError)` でアプリが終わる
4. 約 3.7 秒後に描く側がたまった命令へ追いつき、**もう居ないアプリの canvas（id=5）を作り**、そのあとアプリの canvas と絵を消す。
   消し終わった直後に落ちる

```
16:11:35.785 host: slow loop passes: n=1 max=9581ms (msgs=66)
16:11:35.933 fmrb_gfx: send_gfx_sync_via_host: timeout
16:11:35.933 fmrb_gfx: Failed to create canvas: 512x240, error=-4
16:11:36.157 app_canvas: [Rope and Ruins] Deleted window canvas 3   (4 も)
16:11:39.880 display_local: Canvas alloc: id=5 512x240 (buffer 512x240) z=3 transp=0/0
16:11:39.904 display_local: Canvas free: id=3
16:11:39.956 display_local_spr: Delete all for canvas 4: 6 images, 21 instances
Guru Meditation Error: Core  0 panic'ed (Store access fault).
MEPC 0x4ff32678  RA 0x4002911a  MCAUSE 0x00000007  MTVAL 0x4054a290   ELF SHA256: a4cfaecf7
```

最初に気づいた時（ログなし）も、同じ操作の直後に端末の応答が切れ、起動し直していた。同じ落ち方だと思うが、確かめていない。

望むこと: 落ちないこと。時間切れで失敗を返した作成は、後から実行しない（または、できた物をすぐ片づける）こと。

## 2. たまっていることがアプリから分からない

上の描き方の時、画面が変わる間隔は約 **100 ms**（`/sys/info` の `shown_us` の中央値 100126）だったが、アプリの側では
1 こま平均 20 ms・21 fps と見えた。`draw_tile_raw` も `present` も待たずに戻るので、遅れは操作の遅れ（数秒）になるまで見えない。

望むこと: 次のどれか。
- `present` が、描く側に何こまも残っている時は待つ
- 残っているこまの数（または最後に画面に出たこま）をアプリが読める

## 3. 大きな `draw_tile` と canvas の重なりの速さ（望み。急がない）

| 景色の描き方 | 合成と出力（平均・最大） | 画面が変わる間隔（中央値・95%・最大） |
|---|---|---|
| なし（地図の canvas だけ） | 22.5・23.2 ms | 33.0・34.7・35.6 ms |
| 遠い景色の canvas 1 枚を `set_viewport` でずらす | 25.3・34.9 | 33.0・35.1・43.9 |
| 景色の canvas 2 枚（うち 1 枚は抜け色）をずらす（採用） | 29.6・30.5 | 32.9・34.5・36.9 |
| 毎こま `draw_tile_raw` 2 枚 | 23.7・24.7 | 100・102・106 |

採用した形は 30 fps に収まるが、33 ms のうち 30 ms を使い、余りは 3 ms ほど。3 枚目の景色（手前の草など）は載らない見込み。
- 見えない所（全部が上の canvas に隠れる canvas。今はアプリ自身の canvas がそれ）の合成を省けると、その分が空くかもしれない
- `create_canvas_gfx` の説明に「大きい絵を毎こま動かすなら `draw_tile` でなく canvas と `set_viewport`」とあると、同じ失敗をしない

## 返事（2026-12-22、本体のセッションから）

1 と 2 が develop で直った（まだリリースには入っていない）。

- 1: 作成が時間切れになっても落ちない。待つ相手がいない作成は送らないか、できた物をすぐ消す。原因は、先に抜けた後に届いた返事が、
  もう無いスタックへ書いていたこと
- 2: 同じ canvas の `present` が 2 つ終わらずに残っていると、次の `present` が 1 つ終わるまで待つ（最長 1 秒、canvas ごとに数える）。
  アプリの変更は要らない。`/sys/info` の `present_waits` は [待った回数, 合計 ms, あきらめた回数]
- 3: 手を付けていない
- P4-Nano で本体側が確かめたこと: 落ちた時の版は 10 fps と表示され（実際の速さと同じ）、M で canvas が 2 枚でき、動き続けた。
  swing_adventure と Vector Wing は約 33 ms のまま、待ちは 0 回
