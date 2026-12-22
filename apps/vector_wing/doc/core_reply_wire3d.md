# 本体からの返事: 3D の線描き

- 2026-12-22: core_request_wire3d.md への返事。本体 (fmruby-core) の develop に入った。**まだリリースには入っていない**
  (3.7.0 には無い)。次のリリースで端末とストアの実行環境に入る。それまでは develop のファームを焼いた端末と sim・
  ネイティブ版で使える
- 本体の記録: fmruby-core の doc/line_batch_3d/ (plan.md、report/l1.md・l23.md・l4.md)。API の正は fmruby-core の
  sig/fmrb_gfx.rbs (エディタの型の助けにも出る)

## 入ったもの

依頼の案のとおり汎用にした。形もカメラも決め打ちせず、どの canvas にも描け、Modern・Retro・ブラウザ版・Linux 版で
同じ命令・同じ線になる。計算は本体の C の整数で、描画側には計算した後の 2D の線だけが行く。

| API | すること |
|---|---|
| `FmrbGfx::Mesh.new(points, edges, color = nil, faces: nil)` | 形を作る。points `[x, y, z, ...]`、edges は点の番号の組 `[a, b, ...]`、color は 1 つか線ごと。作るのは 1 回だけ (毎こま作らない) |
| `FmrbGfx::Camera3D.new(x:, y:, z:, yaw:, pitch:, roll:, focal:, cx:, cy:, near:, far:, fog_near:, fog_far:, fog_color:, fog_steps:)` | カメラ。省略は位置・向き 0、focal 256、near 10、far 0 (奥の面なし)。`move_to(x, y, z)`・`turn_to(yaw, pitch, roll)` で動かす |
| `@gfx.draw_mesh(mesh, cam, x, y, z, yaw:, pitch:, roll:, scale:, color:)` | 形を置いて描く。返り値は描いた線の数 |
| `@gfx.draw_lines3d([x0,y0,z0,x1,y1,z1, ...], cam, color)` | その場の 3D の線 (弾・地面のグリッドなど) |
| `cam.project(x, y, z)` | 画面の位置 `[sx, sy]` か nil (手前の面より手前)。描かない。当たり判定・文字の位置に |
| `@gfx.draw_lines([x0,y0,x1,y1, ...], color)` | 2D の線をまとめて (色は 1 つか線ごと)。返り値は本数 |
| `FmrbGfx.draw_lines_max` | 1 回の本数・点・線・面の上限 (Modern 4096、Retro と Mini 1024) |

決まり:

- 角度は **1 周 1024** (256 で 90 度)。回す順は roll・pitch・yaw。scale は **256 で 1 倍** (Float は倍率: 1.5 → 384)
- 手前の面をまたぐ線はそこで切る。画面の外の線は送らない。形がまるごと見える範囲の外なら計算もせずに 0
- `faces:` (面ごとに点の番号の配列、表から見て画面の上で反時計回り) を渡すと、裏を向いた面だけにある線を描かない。
  凸な形 (機体・箱・柱) なら隠れる線がこれで正しく消える。形どうしの隠れ (手前の機体が奥の山を隠す) はまだ無い
- カメラに `fog_far` (> `fog_near`) を渡すと、奥の線ほど `fog_color` (背景の色にする) に近づく。段は `fog_steps` (既定 8)
- `color:` を draw_mesh に渡すと、その回だけ全部の線をその色に (被弾で光る・点滅)

```ruby
@cam  = FmrbGfx::Camera3D.new(focal: 220, cx: 213, cy: 96, near: 12, far: 2000,
                              fog_near: 300, fog_far: 1500)
@ship = FmrbGfx::Mesh.new(points, edges, FmrbGfx::CYAN, faces: faces)   # 1 回だけ

def on_update
  @cam.move_to(@px, 40, @pz)
  @gfx.draw_lines3d(@grid, @cam, FmrbGfx::GREEN)              # 地面
  @enemies.each { |e| @gfx.draw_mesh(@ship, @cam, e.x, e.y, e.z, yaw: e.yaw) }
  pos = @cam.project(@target_x, @target_y, @target_z)          # 照準の文字
  @gfx.draw_text(pos[0], pos[1], "+", FmrbGfx::WHITE) if pos
end
```

## 速さ (本体の試験のアプリ wire3d_probe、依頼の場面に近いもの: 地面のグリッド + 形いくつかで約 250 本)

| 端末 426x240 | 依頼の時 (Ruby で計算 + draw_line、246 本) | C で計算 (draw_mesh) |
|---|---|---|
| P4-Nano | 18 fps | **30 fps、1 こまの仕事 約 10〜12 ms** |
| Tab5 | — | **30 fps、約 13〜14 ms** |

- 30 fps に入る線は、C の道で P4-Nano 約 1000 本、Tab5 約 800 本 (依頼の時は約 150 本)
- Ruby で計算したまま `draw_lines` でまとめて送るだけでも、P4-Nano で 246 本が 30 fps に入った (1 こま 28 ms)
- 残る重さ: Ruby から draw_mesh を呼ぶ手間が 1 回約 0.17 ms。形が数十を超えるなら、遠くの形をまとめる・数を絞ると効く
- 数こまに 1 回、80〜200 ms のこまがあった。試験のアプリが毎こま配列を作るための GC と見ている (未確認)。グリッドの
  配列などは作り置きにするとよい

## 残り (本体側)

- 形どうしの隠れ (手前が奥を隠す) は未実装。要るなら、面を背景の色で塗ってから線を描く形を足す案がある
- Spinel のアプリでの実行は未確認 (C の生成と型までは確認)。Retro の実機では未測定
