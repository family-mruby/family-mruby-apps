# RPG エディタ E12 の報告: ブラウザで試す

> 指示書: instruction_e12.md。前の段: report_e1〜e11.md、エンジンの約束: apps/rd_engine/doc/contract.md
>
> 実装はサブ (Opus)。サブの側では .md の報告を書き込めなかったため、この本文はサブの返した本文から親が置いた。

止まる条件には当たらなかった。ブラウザ版 (fmruby-core) は変えていない。ページがもう持っている `?drive=1` の命令
(status・fs の put/ls/rm・launch・reload) だけで足りた。ブラウザ版で動かない語は出なかった。

## コミット

| コミット | 件名 |
|---|---|
| fb4cac9 | rpg_editor: try the game in the browser build of Family mruby |

変えたファイル: tools/rpg_editor/lib/web_try.rb (新規)・server.rb・public/app.js・public/index.html・test/run.rb (17 節)。

## 1. 形

- メニューに「ブラウザで試す」を置いた。どのタブでも押せる。押すと次の順に進む
  - 地図に保存していない変更があれば保存する
  - 焼く (make_maps.rb・bake_gfx.rb)
  - ブラウザ版のタブを開く
  - ゲームと rd_engine を書き込み、タイトルから起動する
- ブラウザ版のページはエディタのサーバが配る (`/web/<token>/index.html?drive=1&autostart=1`)。COOP/COEP を付けて配るので、
  coi-serviceworker は登録されず、ページの読み直しも起きない
- ページとのやり取りは、`rake wasm:serve` が tools/fmrb_web.rb のために持つ中継と同じ形 (ページが `drive/cmd` を取りに
  来て `drive/res` に答える)。両端ともエディタのサーバが持つ。新しい口は足していない
- タブごとに token を付け、命令の列を分ける。ブラウザ版のファイルも token の下でだけ配る
- 送るファイルの表は `Manifest.install_files` (ストア・device push と同じ表) から、依存は `FmrbDev::Runtime#requires_of`
  から作り、依存 (rd_engine) を先に送る。置き場は `/flash/app/usr/<id>/`、表に無い古いファイルは消す。起動は
  `/app/usr/<id>/<id>.app.rb`
- 2 回目: タブが開いているとき (3 秒以内に命令を取りに来ていれば) は、ページを起動し直してから全部送る (外からゲームを
  止める命令が無いため、確かな方)。閉じていれば新しいタブを開く
- タブはクリックの扱いが続くうちに (焼く前に) 開く。ポップアップを止められたら、その旨と URL を結果に出す
- 音: autostart で起動するので、そのタブでキーかクリックを 1 回すると出る (ページのもとからの動き)。結果の欄にそう書く
- 地図以外のタブに保存していない変更があれば「保存していない変更は入りません」と出す。保存はしない (「ランタイムで試す」と同じ)

### ブラウザ版の置き場

- `--web DIR` か `RPG_EDITOR_WEB` で指す。DIR は `rake wasm:dist` の出力そのものか、それを作った fmruby-core の checkout
  (その `wasm/build/dist` を見る)
- 指さないときは `~/fmrb/family-mruby/fmruby-core/wasm/build/dist`、次にこの checkout の隣の
  `family-mruby/fmruby-core/wasm/build/dist` を探す。押すたびに探し直す
- 見つからなければ、作り方の 1 行 (`cd ~/fmrb/family-mruby/fmruby-core && rake wasm:dist`) と別の場所の指し方を出す。
  公開のサイトから取ってくる形は作っていない

## 2. 確認の結果

ブラウザ版は fmruby-core の develop で `rake wasm:dist` から作り直したもの。ヘッドレスの Chrome を CDP で動かし、
エディタのボタンを押した。ゲームの中のキーは、ブラウザ版のタブに実キーとして送った。

| 確認 | 結果 | 写し (.work/rpg_editor/shots/) |
|---|---|---|
| rpg_demo: 新しいタブで | 66 ファイル (261 KB)。押してから起動まで約 2.5 秒 (焼くのを含む)。タイトル → オープニング → 城 | e12_editor_log・e12_demo_title・e12_demo_castle |
| 城の (9, 4) に物を 1 つ置いて保存 → もう一度 | 開いているタブを起動し直して全部送った (4.3 秒)。置いた物が城に出た | e12_editor_again・e12_demo_castle_changed |
| star_well: タブを閉じてから | 新しいタブで 57 ファイル (206 KB)。タイトル → オープニング → 村 | e12_star_editor・e12_star_title・e12_star_village |

- 直した城のファイルは確認の後に git で戻した
- 音は聞いていない
- `rake rpg_editor`: all checks passed。足した 17 節は、ブラウザ版が無いときの案内、送るファイルの表、token の下でだけ
  配ること・COOP/COEP、代わりのページに中継で答えさせて全ファイルが同じバイトで届き古いものが消えパスで起動されること、など
- `rake` (apps): 問題なし (validate 40 本、registry は生成と同じ)
- 親の検収: 両方を流し直して通った。作業木がきれいなこと、差分に手元の値が無いこと、写し (エディタの結果の欄・直した城・
  star_well の村) を見た

## 3. 気づいたこと

- 17 節が 1 度だけ落ちた。試験の中の代わりのページのスレッドと本体が、外側の同じ局所変数を書いていた。ブロック局所に
  して直した。エディタ本体の不具合ではない
- 焼いた記録に絶対パスが出る件 (E11 の 4.2) は、ボタンを押すたびに結果の欄に出る
- ブラウザ版の `/flash/app/usr` は IndexedDB に残り、タブを閉じても消えない。同じ origin (エディタのポート) で前に送った
  ゲームはランチャーにも出る。開くたびに全部送るので、遊ぶ結果には効かない
- セーブ (`/home/<id>.save.json`) もブラウザ版に残るので、「続きから」が前の回のまま出る
- 「ランタイムで試す」のような、選んだマスから始めるセーブはブラウザ版には送っていない (範囲がタイトルからの起動のため)

## 4. 残件

- 選んだマスから始める試し方をブラウザ版にも (セーブを `/flash/home` に put すれば作れる見込み)
- 公開のサイトからブラウザ版を取ってくる形 (別の段)
- 変わったファイルだけ送る形 (今は毎回起動し直して全部送る。66 ファイルで数秒なので急がない)
