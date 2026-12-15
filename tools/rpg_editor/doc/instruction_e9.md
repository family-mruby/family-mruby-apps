# RPG エディタ E9 の指示書: エンジンを 1 つのアプリに、新しいゲームの雛形

> 企画: apps/rpg_demo/doc/editor.md の「先に要るエンジン側の準備」の「エンジンの置き場」と、作る順番の 0 と 7。
> 前の段: report_e1〜e8.md。版の下限: fmruby-core doc/app_requires_version/plan.md と doc/app-distribution/spec.md
> (`app_requires`・`app_requires_min`)。前例: apps/area512_tour が apps/area512_runner を使う形

ユーザの決定 (2026-12-16): エンジンの切り出しと新しいゲームの雛形を続けて 1 つの段で行う。

## 1. エンジンを 1 つのアプリに (作る順番の 0)

- `apps/rd_engine/` を作り、`apps/rpg_demo/engine/` を移す (git mv。履歴が追えるように)。ゲームは
  `.app.toml` に `app_requires = ["rd_engine"]` と `app_requires_min = { rd_engine = "<版>" }` を書き、
  端末では `/app/usr/rd_engine/...` から読む (area512_tour の形)。rpg_demo をこの形にする
- **ゲームが呼ぶ所を約束として決めて書く** (`apps/rd_engine/doc/` か engine の頭): 起動の入口 (ゲームの .app.rb が
  呼ぶもの)、シナリオの置き場とファイルの形 (scenario/ 以下)、イベントの言葉 (event.rb の一覧が正)、セーブの版。
  エンジンの版が上がっても、この約束の範囲で古いゲームが壊れないこと。版の上げ方 (互換を壊すときは major) も書く
- rd_engine 自身を開いたとき (ランチャーから) の振る舞いは、spec とストアの決まりを読んで決める
  (例: 「RPG のエンジン。ゲームから使う」と出して閉じる小さな .app.rb)。ストアに単独のアプリとして並ぶか、
  並べ方 (stage、分類) も spec に従う。本体 (fmruby-core) に足りない所が要るなら止まる
- 開発の流れが今どおり回ること:
  - `tools/fmrb_dev.rb` の put/launch・エディタの「ランタイムで試す」が、rd_engine も入れてから起動する
    (入っていない・古いときだけ送る、で足りるか読んで決める)
  - エディタ (`tools/rpg_editor`) がエンジンを rd_engine から読む: check_engine・balance_sim・イベントの言葉の
    一覧 (効果音・フキダシの名前) など。プロジェクトの `app_requires` から場所を引く形
  - make_maps.rb・bake_gfx.rb などゲームの tools のうち、エンジンの一部のもの (RdBinReader など) は
    rd_engine の側へ。ゲームごとの tools として残すものとの線引きは読んで決める
- rpg_demo の遊びは変えない。焼いた地図・絵はバイトで同じ
- registry に rd_engine が載り、rpg_demo の requires / requires_min が出る (`rake registry`、`rake` の validate)
- rpg_demo の `stage = "dev"` と app_min_os の注記はそのまま (次のリリースで上げる。app_requires_min も
  3.5.3 より後の版の機能なので、注記に足す)

## 2. 新しいゲームの雛形 (作る順番の 7)

- エディタに「新しいゲーム」: app id と題名を入れると `apps/<id>/` を作る。中身は最小:
  `.app.toml` (rd_engine の依存、stage dev、ストアの欄)、`.app.rb` (エンジンを起こすだけ)、`scenario/` の最小
  (game.json、仲間 1 人、道具・敵・呪文の少し、地図 1 枚と名前の場所、タイルセットは rpg_demo の CC0 素材を
  共有するか写すかは読んで決める。写すなら CREDITS も)、イベント 1 つ (話す人)。PC の CLI
  (`ruby tools/rpg_editor/new_game.rb <id> "題名"`) でも同じものが作れる
- 作ったゲームはそのままエディタで開け、全部のタブが動き、焼けて、ランタイムで試せる
- **App Store に出す準備**: ゲームの設定のタブに「出す前の確認」— validate (`rake` の validate を
  そのアプリだけ)、`app_images` の絵 (無ければ作り方の案内)、版、説明 ja/en、依存。足りないものを一覧で出す。
  ストアへ実際に出すこと (main への取り込み) はしない
- エディタの起動 (`server.rb apps/<id>`) で、別のゲームを開ける (今は rpg_demo 決め打ちの所があれば直す)

## 決まりごと

- `~/fmrb/wt/rpg-editor` (dev/rpg-editor) だけ。ユーザの checkout は読むだけ
- engine・scenario・tools の直しは美しい形になる場合だけ。**遊びの結果は変えない**
- 公開リポジトリ: コードのコメントは ASCII、実在の IP・ホスト名・端末名・手元のパスを書かない
- ランタイムは別の名前のコンテナ、終わったら down。共有の fmrb-apps-runtime は使わない
- エディタのサーバは 8762〜8764 以外のポート、止めるのは自分の PID だけ (パターンで kill しない)
- コミットの件名は `rpg_editor: ...` / `rpg_demo: ...` / `rd_engine: ...`。push はしない。段ごとに分けてよい
- 試しに作った新しいゲームは残さない (雛形の確認は作って消す。試験の中で作るなら一時ディレクトリ)

## 止まる条件

- 本体 (fmruby-core) の変更が要るとき (ランチャー・ストア・spawner の振る舞いなど)
- 遊びの結果や焼いた結果が変わる直し方しか無いとき
- `app_requires` の形でエンジンを読むと端末のメモリが目立って増えるとき
- 見立てと違う事実が出たとき

## 確認

- `rake rpg_editor` (足す: rd_engine から読んで全部の往復・焼き直しが今どおり、新しいゲームを一時ディレクトリに
  作って validate が通り、エディタの API で開ける)、`rake` (apps) が通る
- ランタイムで: rd_engine を入れた状態で rpg_demo を起動し、タイトル → 城 → 外 → 戦闘 1 回まで。
  新しいゲームを作って起動し、話す人に話しかける (作ったゲームは消す)
- 画面の写しを数枚 (`.work/rpg_editor/shots/e9_*`): 新しいゲーム、出す前の確認

## report

tools/rpg_editor/doc/report_e9.md: rd_engine の形 (置いたもの・約束・版)、rpg_demo の変更、開発の流れの変更、
雛形の中身、出す前の確認、確認の結果、決めたこと、残件
