# ブラウザ版のエディタ (手元で使う・中身の書き方)

エディタの中身 (lib/ と web/*.rb) は、PicoRuby の VM (picoruby.wasm、VM は mruby) でブラウザの中で動く。画面 (public/) は
CRuby のサーバの版と同じ JS。インターネットに置いた版も、手元で使う版も同じ物で、手元では PC の外の物が要る処理
(ランタイム (docker) で試す・git の一覧で版を比べる・`.work/rpg_editor/` の控え) を手伝い役が受け持つ。
環境 (VM・Service Worker・手伝い役) は fmruby-web (family-mruby の別のリポジトリ) にある。

## 始め方 (手元の PC)

fmruby-web の checkout で 1 つ:

```
rake serve EDITOR_DIR=<このリポジトリの checkout>
```

Chromium (デスクトップ版) で http://localhost:8791/ を開き (PORT= で変えられる)、「フォルダを選ぶ」でゲームのフォルダ
(`apps/<id>`) か、ゲームを含むフォルダ (`apps/`) を選ぶ。ファイルはそのフォルダに置いたまま読み書きする。

- 初めて: fmruby-web で `rake setup`、`source <emsdk>/emsdk_env.sh` して `rake build` (`rake serve` はサイトを作り直すだけ)
- ランタイムで試す: 今までどおり `ruby tools/fmrb_dev.rb up` で起こしておく。手伝い役はこの checkout の
  `tools/fmrb_dev` と `.env` (FMRB_APPS_CONTAINER・FMRB_APPS_PORT・FMRB_DEB) をそのまま使う。送ったゲームは
  `.work/rpg_editor/stage/<id>/` に置かれ、2 回目からは変わったファイルだけ送る
- ブラウザで試す: Family mruby のブラウザ版 (studio) を同じサーバの /studio/ に置く。`STUDIO_DIST=<wasm:dist の出力>`、
  無ければ fmruby-web の隣の fmruby-core の `wasm/build/dist`。ゲームを受け取る口 (`?receive=`) のある版が要る
- 新しいゲーム: ゲームを含むフォルダ (`apps/` など) を選んだときだけ作れる (ゲームのフォルダを直に選ぶと、隣は
  選んだフォルダの外なので作らずに断る)。ほかのゲームを開く・ほかのゲームの曲を写すも、選んだフォルダの中だけ
- 書き換えの前の控え・ブラウザで試すときに退けたセーブは、この checkout の `.work/rpg_editor/` (server.rb と同じ所)
- `HELPER=0` で手伝い役なし (インターネットの版と同じ答え) で開ける

手伝い役は 127.0.0.1 だけで待ち、`rake serve` を起こすたびに変わる合言葉を、自分が配るページにだけ渡す。別の Origin・
別の Host・合言葉の無い要求は断り、できることは `web/helper_ops.rb` の op (registry・keep・runtime・stage・put・try) だけ
(任意のコマンドやパスは受けない)。

## 古い形: CRuby のサーバ (試験の基準)

```
ruby tools/rpg_editor/server.rb apps/<id> [--port 8750]
```

CRuby で同じ中身を動かす。ブラウザ版の試験はこれと同じ要求を投げて、書いたファイルのバイトを比べる。消さない。

## 試験

- `rake rpg_editor`: 中身の試験を CRuby で
- `rake rpg_editor:web`: 同じ試験を mruby の VM で、ブラウザ版を headless の Chromium で (CRuby の server.rb と同じバイトか、
  手伝い役)。fmruby-web の checkout (隣、または FMRB_WEB_DIR=) と CHROME= (Chromium の実行ファイル) が要る。この
  checkout の HEAD を試すので、先にコミットする

## 中身の書き方の決まり

- 中身 (lib/ と、VM で動く web/*.rb) は **CRuby と PicoRuby (mruby の VM) の両方で動く書き方**にする。VM を見分ける if は
  書かない。ブラウザ版で違う所は web/ の差し替え (`prepend` など) に置き、lib/ には継ぎ目 (引数で渡す runner など) だけ
- 使ってよい標準ライブラリ: json・digest・base64・fileutils・tmpdir・stringio・strscan・set・securerandom・time (strftime)・
  zlib・uri・cgi・rbconfig (RbConfig.ruby)・open3 (下)、Struct、Regexp (mruby-regexp)、gem は chunky_png と prism
  (VM では同じ名前の構文木)。足すときは fmruby-web の gem の組み合わせに足せるかを先に見る
- **別のプロセスとスレッドを中身で使わない**。`Open3.capture2` などで `ruby FILE` を呼ぶのは VM の中では同じ VM で load
  するので動く (exit はそのプログラムだけを終える) が、そのプログラムの定義は VM に残る。`ruby` 以外のコマンド
  (git・docker)・popen2/popen3・system・`` ` ``・Thread・socket・net/http は使わない
- PC の外の物 (docker・git・選んだフォルダの外のファイル) が要る処理は、手伝い役の op として `web/helper_ops.rb` に足し、
  中身は lib/ の関数を呼ぶ (写しを作らない)。手伝い役の無い版 (インターネット) では「使えません」と答えるか、ブラウザの
  形 (web/ の差し替え) を持つ
