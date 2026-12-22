# 本体への連絡: `FmrbAudio#pause` で FMSQ の曲が止まらない

2026-12-22、Vector Wing に一時停止を付けた時に見つけた。急がない（アプリ側で避けてある）。

## 起きること

`load_fmsq_file` と `play_slot_raw(slot, FmrbAudio::MAIN)` で鳴らしている曲は、`@audio.pause` を呼んでも鳴り続ける。
エラーは出ない。

説明（fmrb_audio.rbs）では `pause` は「曲をいったん止める」、`resume` は「止めた曲の続きを鳴らす」で、
NSF だけとは書かれていない。

## 測ったこと

実行環境（Linux、3D 命令の入った develop の .deb）の音をファイルに録り、区間ごとの大きさ（RMS）を出した:

| 区間 | `pause` / `resume` | 今の避け方（`main_volume = 0` / `100`） |
|---|---|---|
| 曲が鳴っている | 632 | 603 |
| 一時停止の間（約 3 秒） | **625** | 0 |
| 再開の後 | 627 | 631 |

`pause` の命令は音の側に届いている（ログ）:

```
spx: Audio command 'pause' from pid=4
host: Audio command: cmd_type=0x04, size=1
```

## 再現

```ruby
@audio = FmrbAudio.new(self)
@audio.load_fmsq_file(10, path)              # 繰り返す FMSQ の曲（/cache に sync_file したもの）
@audio.play_slot_raw(10, FmrbAudio::MAIN)
# 数秒後
@audio.pause                                 # 鳴り続ける
```

Vector Wing では `lib/vw_sound.rb` の `pause` / `resume` がその場所（今は `main_volume` を使う）。

## 確かめていないこと

- 端末（P4-Nano・Tab5）でも同じか。測ったのは実行環境だけ
- NSF の曲（`play`）では止まるか、SUB で鳴らす FMSQ ではどうか
- 原因。本体の中のことなので調べていない

## 望むこと

- `pause` で FMSQ の曲もその場で止まり、`resume` で続きから鳴ること
- 止めないのが決まりなら、`pause` の説明に対象（NSF だけ、など）を書くこと

## 今の避け方と、その困りごと

一時停止の間は `main_volume = 0` にしている。音は消えるが曲は裏で先へ進むので、再開すると止めた所の続きにならない。
直ったら、アプリは `pause` / `resume` に戻す。
