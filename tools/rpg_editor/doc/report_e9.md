# RPG エディタ E9 の報告: エンジンを 1 つのアプリに、新しいゲームの雛形

> 指示書: instruction_e9.md。企画: apps/rpg_demo/doc/editor.md の「先に要るエンジン側の準備」と、作る順番の 0・7。前の段: report_e1〜e8.md
>
> 実装はサブ (Opus)。この報告はサブの返した本文から親が置いた (サブの側では .md の報告を書き込めなかったため)。

止まる条件には当たらなかった。本体の変更は要らず、遊びと焼いた結果は変わらず、メモリも増えていない。

## コミット

| コミット | 件名 |
|---|---|
| 38e479d | rd_engine: the RPG engine becomes an app of its own; rpg_demo requires it |
| 26918af | rpg_editor: read the engine and its baking tools from rd_engine |
| d6b7423 | rd_engine: no band under the title when the subtitle is empty; its window closes at once |
| a10012d | rpg_editor: a new game from a template, and a check before the store |

registry.json / tsv は、それを変えたコミット (38e479d・d6b7423) に入れた。

## 1. rd_engine の形

### 置いたもの

```
apps/rd_engine/
  rd_engine.app.toml   app_version 1.0.0、app_category other、app_env ["modern"]、app_min_os 3.5.2 と stage dev
                       (rpg_demo と同じ注記)、app_files ["rd_engine.rb", "engine/"]
  rd_engine.app.rb     これだけを開いたときの小さな Window (何か、使っているゲームの一覧)。エンジンは読まない
  rd_engine.png        その Window の写し (ストアの絵)
  rd_engine.rb         ゲームが読む入口。エンジンを読み RdGameApp を定める。RD_ENGINE_VERSION = "1.0.0"
  engine/              rpg_demo/engine/ を git mv (24 ファイル)
  tools/               make_maps・bake_gfx・map_text・rdbin・rgb332・preview_map・make_music を git mv
  doc/contract.md      ゲームとの約束
```

- `RdGameApp` は前の `RpgDemoApp` の中身 (画面と入力) をそのまま移したもの。シナリオの場所は
  `FmrbApp.script_path` (3.1 から) の隣の `scenario/` から引く
- rpg_demo の名前が残っていた所を直した (頭のコメント `# rd_engine:`、ログの頭 `rd_engine:`、曲を写す先
  `/cache/app/<app_handle_name>/`。rpg_demo では前と同じ道)
- 道具はゲームのディレクトリを引数に取る (`ruby apps/rd_engine/tools/make_maps.rb apps/rpg_demo`)。make_maps と
  bake_gfx はエディタが定義を読み込むので、`use_game(dir)` でゲームを指す形にし、前の `APP`・`SRC`・`ART`・`OUT`
  の定数はやめた

### 道具の線引き

- rd_engine へ: 焼いた形 (RdBin の区画、絵の並び、透ける色 0x01) を決め、エンジンと組でしか意味が無いもの。
  make_maps と map_text、rdbin (engine/bin.rb の PC 側)、rgb332 (view.rb の KEY と組)、bake_gfx と preview_map、
  make_music (どのゲームでも同じ)
- rpg_demo に残したのは gen_field.rb だけ。rpg_demo のフィールドの決まった場所を守って作る、そのゲームだけの道具

### 約束 (apps/rd_engine/doc/contract.md)

1. **起動の入口**: `.app.rb` は `require "/app/usr/rd_engine/rd_engine"` と `class XxxApp < RdGameApp; end` だけ。
   require が LoadError なら入れ方を言う。.app.toml に要る鍵は app_requires・app_requires_min・app_handle_name・
   fullscreen・large_memory・task_stack_kb 32・app_files
2. **シナリオの置き場と形**: scenario/ のファイルと鍵、エンジンが名前で鳴らす曲、PC だけの src/ と art/、道具の
   呼び方。焼いた形を変えるときは古い形も読む
3. **イベントの言葉**: 正は engine/event.rb の頭の一覧と script_view.rb。効果音は RdSound::SE、フキダシは
   RdEffects::BALLOONS
4. **セーブ**: `/home/<app_handle_name>.save.json`、版 3。新しいエンジンは古い版を読む
5. **版の上げ方**: 直しは 3 つ目、足すときは 2 つ目 (使うゲームは app_requires_min を上げる)、約束を壊すときは
   1 つ目。ただし店は依存を 1 つだけ入れて全部のゲームで共有するので、壊す前にこのリポジトリのゲームを同じ変更で
   全部直す。直せないゲームがあるなら、別の app_id のエンジンとして出す

### これだけを開いたとき

- README の Dependencies と spec 3.2 を読んだ。店は依存をふつうのアプリとして入れ、一覧にも出すので、単独で
  開けるようにした
- 開くと小さな Window に、エンジンの説明と、/app/usr の中で manifest に "rd_engine" と書いたゲームの一覧を出す。
  ja/en は FmrbApp.language で切り替える
- 分類は `other` (ランチャーでは All だけに出るので、ゲームのタブに部品が並ばない)。stage は dev。本体の変更は
  要らなかった

## 2. rpg_demo の変更

- **.app.rb**: require とクラス 1 つだけ (13 行)
- **.app.toml**: `app_requires = ["rd_engine"]`、`app_requires_min = { rd_engine = "1.0.0" }` を足し、app_files から
  `engine/` を外した。app_min_os 3.5.2 と stage dev はそのまま。注記に「3.5.3 の店は app_requires_min を知らない」
  「rd_engine の行も」を足した
- **doc/plan.md**: ディレクトリの表に、エンジンが移ったことを書いた
- **registry**: rd_engine が載り、rpg_demo に `requires` と `requires_min` が出る (tsv の Q 行も)
- **遊び**: 変えていない。焼いた地図と絵は rd_engine の道具で焼き直してバイトで同じ (git の差分なし)

## 3. 開発の流れの変更

- **`fmrb_dev run`**: `Runtime#requires_of` が app_requires を依存の依存まで引き、毎回先に入れてから起動する
  (結果に `installed_with`)。「入っていない・古いときだけ」にはしなかった。ランタイムでの写しは手元の写しで安く、
  いじっているエンジンを動かしたいため。依存はゲームの隣、無ければ apps/ から探す
- **`device push`**: 依存を先に送る。もとから違うファイルだけ送るので、入っていれば一覧を取るだけで済む。店が
  入れた依存は、版が app_requires_min 以上なら残す (結果に kept)。古ければ止まって --overwrite を促す
- **`fmrb_dev validate`**: 新設の `Validate.run_app` を使う。apps/ の外のディレクトリも見られ、依存も確かめる
- **エディタの「ランタイムで試す」**: run_app を呼ぶので、そのまま rd_engine も入る
- **エディタのエンジンの引き方**: `EngineDir.of(app)` (lib/engine_dir.rb) が、.app.toml の app_requires のうち
  engine/ と tools/make_maps.rb を持つアプリを探す。そこから map_text、make_maps と bake_gfx (読み込みと焼き)、
  scratch の焼き、check_engine・balance_sim・mksave・古いセーブの確かめ、窓の大きさ・効果音・フキダシの名前、
  札の大きさを読む。scratch の焼きは scenario/ だけを写してエンジンの make_maps に渡す。checkout の根はエディタの
  場所から決めるので、apps/ の外のゲームも開ける
- **起動**: `server.rb apps/<id>` のまま。rpg_demo 決め打ちの所は無かった。画面に「開く」を足した (隣か apps/ のゲーム)

## 4. 雛形の中身

`ruby tools/rpg_editor/new_game.rb <id> "題名" [--dir 親]` と、画面の「新しいゲーム」(POST /api/new_game) で作れる。
画面からは開いているゲームの隣に作り、そのまま開ける。

```
apps/<id>/
  <id>.app.toml   app_handle_name、題名 (en/ja とも)、fullscreen・large_memory・task_stack_kb 32、0.1.0、
                  author "your name"、説明は仮の文、game、modern、426x240、requires rd_engine、
                  requires_min = rd_engine の今の版、app_min_os = rd_engine のもの、MIT、stage dev、app_files
  <id>.app.rb     require とクラス (my_quest → MyQuestApp、数字で始まる id は頭に Game)
  <id>.png        焼いた field を make_maps --preview で描いた仮の絵 (384x256、約 4.7 KB)
  scenario/
    game.json     副題は空、オープニング 1 ページ、スタッフ (出どころ)、start = home = field (11, 9)、party ["hero"]
    members.json  hero 1 人
    items.json    薬草・棍棒・布の服
    monsters.json プルゼリー・ヨルコウモリ
    spells.json   イヤシ
    src/world.tiles     Puny World だけの 8 文字
    src/maps/field.txt  24x16、place start
    src/music/ と sounds/   曲 7 本 (title field battle win level inn ending の写し)
    events/field.rb     music、encounter、話す長老、宝箱、立て札
    maps/ と gfx/       作るときに焼く
  art/            Puny World 1 枚、Characters 2 枚、monsters 2 枚と Credits.txt、CREDITS.md
```

- **素材は写す**: .tiles の art 行はゲームの art/ からの道で、エディタの「タイルと絵」も art/ と CREDITS.md に足す
  作り。共有すると別のゲームのディレクトリに依存し、足したものがどちらのものか分からなくなる。写すのは使う 5 枚
  (約 160 KB、PC だけ)。CREDITS.md はその分だけの表。rpg_demo が自分で描いた own/ の絵は使わず、CC0 だけにした
- 文字のファイルは tools/rpg_editor/template/ に置いた。絵と曲は、作るときに apps/rpg_demo から写す
- 副題が空だと題名の下に空の黒い帯が出たので、エンジンで描かないようにした (d6b7423)。rpg_demo は副題があるので
  見た目は同じ
- 途中で失敗したら作りかけを消す。悪い id、rd_engine の id、既にあるもの、題名なしは断る

## 5. 出す前の確認

ゲームの設定のタブの右に「出す前の確認」と「確かめる」のボタンを置いた (GET /api/prestore、lib/prestore.rb)。
各項目を「よい / 足りない / 注意」で並べ、足りないものの数を出す。出すこと自体はしない。

| 項目 | 見るもの |
|---|---|
| validate (このアプリだけ) | Validate.run_app。依存も確かめる |
| 絵 | 絵があるか、画面の大きさか。違えば、shot / crop と「ストアの絵」で選ぶ案内を出す |
| 版 | HEAD の registry.json と比べる。無ければ「初めて」、上がっていればよい。同じ版で sha256 が違えば足りない |
| 説明 en/ja・作者 | 無い、または雛形のままなら足りない。100 文字を超えれば注意 |
| 依存 | app_requires に rd_engine があるか。requires_min がエンジンの版以下か。app_min_os がエンジンの版以上か |
| stage | dev なら注意 |
| 素材の出どころ | art/ の絵が全部 CREDITS.md にあるか |
| 焼いたもの | 写しで焼き直し、maps/ と gfx/ がバイトで同じか |

作ったばかりのゲームでの結果 (0.4 秒): 足りない 3 件 (説明 en、説明 ja、作者)、注意 3 件 (仮の絵、初めて出す、
stage dev)、ほかはよい。rpg_demo では足りないものは 0 件。

## 6. 確認の結果

- **`rake rpg_editor`**: 208 件すべて通る (E8 の 195 件 + 13 件、43 秒)。足したもの:
  - rd_engine.rb の版と manifest の版が同じ
  - rpg_demo と一時ディレクトリのゲームが、rd_engine を先に入れて動く
  - 一時ディレクトリに雛形を作る (0.8 秒、36 ファイル)。それが validate を通る。悪い id 4 つを断る
  - エディタの API で開き、13 の読みが全部 200。地図を変えずに保存すると同じ文。焼ける
  - 出す前の確認が、上の 3 件だけを足りないとする。同じ id は 422
  - 別のゲームを開ける。rpg_demo の出す前の確認で validate と依存がよい
  - 前からの往復と焼き直し (rd_engine の道具で) も今どおり
- **`rake` (apps)**: selftest 61 件、runtime_test 6 件、validate 39 アプリ問題なし、registry は入れたものと同じ
- **device_test**: 19 件通る
- **ランタイムで rpg_demo** (3.5.3+git49、別名のコンテナ): rd_engine を入れて起動し、タイトル → 初めから →
  王の話 → 城の外 → 戦闘 1 回 (勝つ) まで。エラーなし。VM プール (タイトル、数回測った幅) は前の形が
  1394〜1409 KB、今が 1379〜1397 KB。コンパイル直後は 457,632 → 447,592 バイト。増えていない
- **ランタイムで新しいゲーム**: 一時ディレクトリに作って起動し (rd_engine が先に入る)、長老に話しかけて台詞が出た
- **rd_engine 単独**: Window を開いた。閉じるときに強制終了になったので、待ちを 1000 ms から 100 ms に直し、
  きれいに閉じることを確かめた
- **画面の写し** (`.work/rpg_editor/shots/`、git の外):
  - rpg_demo を rd_engine で: e9_rpg_demo_title / castle / field / battle
  - 新しいゲームをランタイムで: e9_new_game_title / e9_new_game_talk
  - エディタ: e9_1_new_game_opened、e9_2_prestore、e9_3_new_game_opened_after_making
- **このランタイムの店と app_requires_min**: このランタイムの版は、店が app_requires_min を扱う変更
  (fmruby-core 6676517e) より前。ただし fmrb_dev run も device push も店を通らないので関わらない。spawner は
  `app_requires_min = { ... }` の行がある .app.toml をそのまま読んで起動した
- 親の検収: `rake rpg_editor` (全部通る)・`rake` (validate 39 アプリ問題なし) を流し直し、作業木がきれいなこと、
  差分に手元の値が無いことを確かめた

## 7. 決めたこと

- 入口は `rd_engine.rb` と `RdGameApp` (Area512App と同じ形)。シナリオの場所は script_path から引く
- 道具の線引き: 焼いた形に関わるものは rd_engine へ、gen_field だけ rpg_demo に残す
- rd_engine 単独で開いたら説明の Window を出す。分類は other、stage dev、app_min_os 3.5.2
- 依存はランタイムでは毎回入れる。実機では違うファイルだけ送り、店の版が足りていれば残す
- 雛形の素材は写し、CREDITS もその分だけ書く。own/ の絵は使わない
- 副題が空のときは帯を描かない
- 版は rd_engine 1.0.0。rpg_demo は 2.0.0 のまま

## 8. 残件

- **rpg_demo の app_version**: 中身 (engine/ が無くなった) は変わったが 2.0.0 のまま。stage dev の間は、前の 2.0.0 を
  入れた端末も自分の engine/ で動き続けるので困らない。公開のときに上げる
- **公開のとき**: 次のリリースで、rd_engine と rpg_demo の app_min_os をその版にし、両方の stage を外す
- **device push の依存の扱い**: 実機では未確認 (偽の端末の試験だけ)
- **`tools/from_core.rb` の rpg_demo の表**: 2.0 で作り直す前のもので、E9 の前から今の rpg_demo と合っていない。
  流すと古いものが入る
- **rd_engine.png**: 写した Window に出ているゲームの一覧 (rpg_demo) は、端末によって変わる
- **ブラウザ版で試す**: 未着手
- (親が見つけた) イベントのタブの上の欄が、別の地図を開いても「地図 field」のまま
