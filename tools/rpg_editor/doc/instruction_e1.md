# RPG エディタ E1 の指示書: 土台と地図エディタ

> 企画: apps/rpg_demo/doc/editor.md (決定は 2026-12-15 の行)。この段は作る順番の 1 と 2

## 作るもの

### 土台 (作る順番 1)

- `ruby tools/rpg_editor/server.rb apps/rpg_demo [--port N]` で起動し、`http://localhost:N/` を開く。
  127.0.0.1 だけで待つ
- HTTP は Ruby の標準ライブラリで。`webrick` は Ruby 3.4 では同梱の gem でなく別の gem なので、
  入っていない PC でも動くよう、無ければ `socket` だけの小さな HTTP で済ませるか、入っていることを前提にして
  README に書くかを読んで決める (gem を増やさないのが企画の方針)。画像は今のツールと同じ chunky_png
- API (JSON): プロジェクトの一覧 (game.json の地図・タイルセット)、地図を読む・書く、タイルセットを読む
  (文字・層・通れるか・焼いた絵のマス)、焼く (`tools/make_maps.rb`)、試す (`tools/fmrb_dev.rb run`)
- **元のファイルが正**: `scenario/src/maps/<map>.txt` と `scenario/src/<set>.tiles` を読み書きする。
  エディタ専用の形式を作らない。書く前に今のツールと同じ検査をし、だめなら書かずに画面へ。上書きの前の版は
  `.work/rpg_editor/` に残す
- 地図の形 (文字の絵と `exit` などの行) は make_maps.rb と preview_map.rb を読んで、同じ読み方を 1 か所に
  まとめて使う (ツールの側を直すなら、ツールの出力が変わらないこと)

### 地図エディタ (作る順番 2)

- 左にタイルのパレット (`.tiles` の文字ごと、焼いた絵で)、真ん中に地図 (canvas、拡大の切り替え)
- 塗る・四角で塗る・塗りつぶし・スポイト・元に戻す/やり直す
- 出口 (`exit`) を置く・消す (行き先の地図と場所を選ぶ)。人・宝箱・調べる場所などイベントの物は、
  この段では印を見せて場所を動かせるだけ (中身の編集は E4)
- 保存、焼く、ランタイムで試す (開いている地図のその場所から始めるセーブを作る。`.work/mksave_rpg.rb` が手がかり)

### 見た目

Family mruby の画面に合わせる: メニューバー・タブ・ツールバー、テーマの色、ピクセル風の字。
画像のフォントを使うなら fmruby-core の flash/usr/share のもの (ライセンスを読む)。特定の製品の見た目に寄せない

## 作業場所

- `/home/kishima/fmrb/wt/rpg-editor` (ブランチ dev/rpg-editor、dev/games から)。ここだけで作業する。
  ユーザの checkout (~/fmrb/family-mruby-apps) は触らない。別のセッションが dev/games で rpg_demo を作っている
- `apps/rpg_demo/` の engine・scenario・tools は読むだけ。直す必要が出たら止めて報告する
  (地図の読み方を 1 か所にまとめるためにツールを直すときも、先に報告)
- 公開リポジトリ: コードのコメントは ASCII、実在の IP・ホスト名・端末名を書かない

## 止まる条件

- rpg_demo の engine・scenario・tools を直す必要が出たとき
- 今のデータを開いて保存すると、意図しない差分が出るとき
- 見立てと違う事実が出たとき

## 確認

- rpg_demo の全部の地図を開いて、何も変えずに保存し、`git diff` が空であること (道具で回せる試験に)
- 1 マス塗って保存 → 焼く → ランタイムで試す、が通ること。画面は headless のブラウザ (playwright か
  chromium の headless) で写しを撮って見る。無ければ API の試験だけ
- `rake` (リポジトリの検査) が通ること

## report

tools/rpg_editor/doc/report_e1.md: 形、決めたこと (HTTP の作り、地図の読み方のまとめ方)、確認の結果、残件。
