# RPG エディタ E14 の報告: 残りの片付け 16 件

> 指示書: instruction_e14.md。前の段: report_e1〜e13.md、エンジンの約束: apps/rd_engine/doc/contract.md
>
> 実装はサブ (Opus)。サブの側では .md の報告を書き込めなかったため、この本文はサブの返した本文から親が置いた。

止まる条件には当たらなかった。2 (新しく始めた後に止まる件) は 5 回試して再現しなかった (原因が fmruby-core に
あるとは言えないので、止まらずに次へ進めた)。エンジン (apps/rd_engine の engine/) とゲームのファイルは変えて
いない (変えたのは rd_engine の doc/events.md だけ)。rpg_demo の遊びは変わらず、registry も変わらない。
16 件すべて手を付けた。

## コミット

| コミット | 件名 |
|---|---|
| 199e630 | rpg_editor: a save asked above the levels table is made at its top, and says so |
| fec13ff | rpg_editor: English names, new keys on their own line, short bake records, exits told less |
| 11fad0b | rpg_editor: delete, rename and resize maps; pick and copy tunes; add pictures several at once; forms instead of prompts |
| c437b69 | rpg_editor: says written one after another are one talk box, a blank line between them |
| afb87ee | rpg_editor: the balance tab runs n battles in a row at each place of encounters |
| 5053ba8 | rpg_editor: try in the browser from the square chosen, sending only the files changed |
| e93bf0e | rpg_editor: an ASCII comment on the small form |

8〜10 と 12 は test/run.rb と places.js の小窓 (plForm) を共有するので 1 つにまとめた。

## A. 直す

### 1. レベルの表より上を頼んだセーブ

- mksave.rb は次のレベルの経験値が無くなったら止める。表の上限で作り、標準エラーに `top N` を出す
- 「ランタイムで試す」(と 15 のブラウザ版) は、結果に「レベル N はレベルの表の上限を超えるので、上限の M で作りました」と出す
- 試験: star_well (上限 20) に Lv 30 を頼んで 20 秒以内に終わり、隊のレベルが 20 で `top 20` が出る

### 2. 新しく始めた後に止まる件 (再現せず)

自分のコンテナで、端末のセーブを退けてから 5 回試した (3 回は立ち上げ直した直後)。

| 回 | ゲーム | やり方 | 結果 |
|---|---|---|---|
| 1 | star_well | 立ち上げ直後、初めから → 150 ms ごとに 16 枚写す | 吹き出し約 1 秒の後、ふつうに文字が出る |
| 2 | star_well | 吹き出しの間に決定を押す | 吹き出しの間の決定は捨てられ (待ちが :sleep のため、作りどおり)、その後はふつう |
| 3 | rpg_demo | 立ち上げ直後、ゆっくり | ふつう |
| 4 | star_well | 立ち上げ直後、rd_engine.rb に一時の計測 (呼ばれる間隔と 60 ms を超えたフレーム) | 遅いフレームは go_to のフレームの 127 ms の 1 つだけ。呼ばれ遅れなし |
| 5 | rpg_demo | 同じ計測、写すたびに決定 | 決定はすべて進む。遅いフレームは 143 ms の 1 つだけ |

- コードを読んだ範囲: `@arrive_next` は立てたフレームの中で必ず下ろされる (`@fighting`・`@titling` の間は残るが、
  新しく始めた直後には重ならない)。エンジンの中に止まり続ける道は見つからなかった
- 気づいたこと 2 つ (どちらも作りどおりで、止まりではない): 着いたときの吹き出しの間 (BALLOON_MS) は決定が効かない。
  開いた直後の 1 フレームだけ、題名の地図の残りと水色の帯が見える (170 ms 未満)
- 計測は元に戻した。写し: `e14_new_game_star_well_seq.png`・`e14_new_game_rpg_demo_seq.png`
- ユーザの環境で起きたときは、起きた時刻と、そのとき吹き出しが出ていたか・決定を押していたかが切り分けの手がかりになる

### 3. star_well の「村に帰ってきた」

- mksave で村 (12, 16) Lv 5、フラグ asked、星のかけらを持ったセーブを作り、続きから → 南の野原へ出て北から戻る →
  「トキ「村に帰ってきた！星のかけらを祠に戻そう。」」が出た。写し: `e14_village_back.png`

## B. 小さな直し

- **4. 英名**: 雛形から作るとき英名を聞く (空なら id から作る: my_game → My Game、英字でない名前は断る)。
  公開前の確認に「名前 (en)」の行 (英字でないときは知らせる、止めない)。new_game.rb にも `--name`
- **5. 新しい鍵は自分の行に**: JsonText が新しい鍵を足すとき、その物の中の最後の改行入りの区切りを写す。1 行の物は
  1 行のまま。star_well の game.json に今ある 1 行 (`"voice": "high", "key_item": "井戸の鍵"`) は、registry を動かさない
  ため直していない
- **6. 焼いた記録の相対パス**: 焼くの結果はゲームのディレクトリからの相対。試験で絶対パスが無いことを見る
- **7. 出口の上の物の知らせ (決めたこと)**: 扉・鍵の扉の出口は「通れる」に数え、その上の物・そこへ着く道は知らせない
  (扉は向こうへ行く所として置くもの)。出口のマスに置いた「踏む」は知らせる (出口が先に効き、その踏むは決して起きない)。
  places.rb の頭に書いた

## C. 新しい機能

### 8. 地図を消す・名前を変える・大きさを変える (lib/map_ops.rb)

地図の選択の隣に「名前」「大きさ」「消す」。どれも先に計画 (何を書き換えるか・何が邪魔か) を出し、その間にファイルが
変わっていなければ書き、最後に焼く。前の版は .work/rpg_editor/backup に残る。

- 消す: その地図へ来る物 (出口・端・warp・outside・始まりの場所・倒れたとき戻る所・題名の後ろの地図) があれば一覧を
  出して断る。イベントのファイルも消すかは小窓のチェックで聞く。焼いた .rdb も消す
- 名前: 地図とイベントのファイル、game.json (maps・start・home・title_map)、全部の出口・端・warp・outside、
  balance.json の `地図:` の鍵を書き換える。一覧 → 確認 → 書く
- 大きさ: 右と下で足す・削る。足したマスは選んだ地面で塗る (既定は地図で一番多い地面)。削る所に物・出口・名前の場所・
  ほかから来る道があれば、それを並べて断る
- 写し: `e14_8_map_rename_form`・`e14_8_map_rename_list`・`e14_8_map_delete_refused`・`e14_8_map_delete_list`・
  `e14_8_map_resize_form`・`e14_8_map_resize_refused`

### 9. 音楽を選ぶ (lib/music.rb)

- ゲームの設定のタブに「音楽 (scenario/sounds)」: 地図ごとの曲 (イベントの `music` の行。選ぶとすぐ書く。その地図の
  イベントを編集中なら断る)、場面の曲 (title・battle・boss・win・level・inn・ending。エンジンが名前で鳴らすので、
  ほかの曲をその名前に写す。上書きは確認)、ほかのゲームの曲を写す (譜面 .mml があれば一緒に)
- 試し聞きはない。写し: `e14_9_music.png`

### 10. 絵をまとめて足す

- 「素材を足す」はファイルを複数選べる。作者・出どころ・ライセンスは 1 回だけ聞く
- CREDITS.md は同じ置き場・素材名・作者・出どころ・ライセンスの行が既にあれば、その行にファイル名を足す。同じパスを
  2 つ渡すと何も書かずに断る
- 既存の小窓の欄が増えただけなので写しは取っていない

### 11. 長い会話

- 間に何も挟まずに 2 つ以上続いた `say` は、イベントのタブで 1 つの「会話 (台詞をまとめて)」の欄になる。空行で次の
  `say` に分かれ、1 つの台詞の中の改行は窓の改行。欄の下に台詞ごとのはみ出しを出す
- モデルは `say` のまま (欄は見せ方だけ) なので、保存は 1 行に 1 つの `say`、読み戻すと同じ欄。空の `say` と、中に
  空行を含む `say` はまとめない。「+ 命令を足す」に「会話」
- apps/rd_engine/doc/events.md の 3 章に書いた (例は説明書の確認に入る)
- 写し: `e14_11_talk_box.png`

### 12. prompt() をやめる

- 1 つずつ聞いていた所を小窓 1 つに: 新しいゲーム、ほかのゲームを開く、新しい地図、データベースの名前の変更、名前の
  場所、タイルセットに素材を足す。public/ の prompt() は 0 になった
- 小窓 (plForm) は、選択の中身をほかの選択に合わせて入れ直せる。Enter で決定、Esc でやめる
- 写し: `e14_12_new_map_form.png`・`e14_12_new_game_form.png`

### 13. 始まりの場所を地図で選ぶ

- E8 で既に入っていた (ゲームの設定の「地図で選ぶ」が plPick を開く)。変えていない。写し: `e14_13_start_pick.png`

### 14. 続けて n 戦

- 戦闘バランスの道具の列に「続けて n 戦」(0〜50、0 で回さない)。出会う地方ごとに、1 つの隊が n 戦を回復なしで続けて
  戦う。組は出る割合どおりに引き、勝って上がったレベルはそのまま、袋の薬草は方針どおりに使う
- 地方の表に「続けて n 戦 (通し)」の列: 勝ち抜いた割合と最後の残 HP。見込み (balance.json) には書かない
- 写し: `e14_14_streak.png` (star_well、50 回・10 戦: field 96%・cave1 90%・well2 94%)

## D. ブラウザ版

### 15. 選んだマスから

- 地図の右の「選んだマスから試す」に「ブラウザ版でここから」。ランタイムと同じセーブを作り、ページの
  /flash/home/ID.save.json に置いてから起動する。前のセーブは .work/rpg_editor/saves/ に残す
- ゲームは題名から始まり、「続きから」が選ばれた状態になる (それを選ぶと選んだマスから)
- 写し: `e14_15_web_here_editor.png`・`e14_15_web_here_page.png`

### 16. 変わったファイルだけ送る

- このサーバが前に置いたときの SHA-256 と、ページが今 ls で返す大きさが同じなら送らない。ページが保存先を
  persistent と言うときだけ信じる
- **ページの起動し直しは避けられない**: ページにアプリを止める命令が無い (fmruby-core の main.js の drive の命令は
  status・fs・launch・seed・reload・reset など)。止めずに書き換えて起動すると前のゲームと 2 つ並ぶ
- 本物のブラウザ版で、1 回目 57 個 (207 KB)、2 回目は 0 個 (4.1 秒)。写し: `e14_16_web_again_page.png`

## 確認

- `rake rpg_editor`: all checks passed。`rake` (apps): validate 40 apps no problems、registry は変わらず
- 試験に足したもの: 1・4・5・6・7・8・9・10・14・15・16
- ランタイムは 2・3 だけ。コンテナは down した
- 親の検収: 両方を流し直して通った。作業木がきれいなこと、差分に手元の値が無いこと、apps の変更が events.md だけな
  こと、public/ の prompt() が 0 なことを見た。写し (地図を消すのを断る・新しい地図の小窓・会話の欄・続けて n 戦) を見た

## 残件

- 2 は再現しなかった。ユーザの環境で起きたら、時刻と、吹き出し・決定の有無を手がかりにする
- ブラウザで試すの 2 回目にページの起動し直しを無くすには、ブラウザ版 (fmruby-core) の drive にアプリを止める命令が要る
