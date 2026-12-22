---
name: fmrb-app
description: Write, run, check and fix a Family mruby app (apps/<id>/<id>.app.rb + <id>.app.toml) in this repository, on the released Family mruby through the fmrb-apps MCP tools (runtime_up, app_run, screenshot, input, log, validate), try it on the user's board over Wi-Fi (device_push, device_run), and make it ready for the App Store up to a pull request draft. Use for any request to make, change, try or debug an app or a game here, e.g. "make an app that ...", "add a feature to apps/foo", "why does my app crash". Japanese requests too, e.g. 「アプリを作って」「ゲームを作って」「〇〇するアプリ」「このアプリを直して」「画面で確かめて」「実機で動かして」「App Store に出したい」「PR を出して」.
---

# Making a Family mruby app

Family mruby runs Ruby apps (mruby / picoruby, a smaller Ruby than the PC's)
on small boards: Retro (ESP32-S3, 320x240) and Modern (ESP32-P4, 426x240,
some 640x360), plus a browser build and a Linux build. In this repository an
app is one directory, `apps/<id>/`, and the tools run it on the **released**
Linux build in a docker container -- the Modern desktop, headless, at 426x240
(or Retro's 320x240 / a P4-Nano's 640x360 when you ask `runtime_up` for it).
Nothing is built from source.

**Talk to the user in the language they write in** (a Japanese request gets
Japanese answers and reports), even though this guide is in English. Code,
comments and commit messages stay in English.

Read [app-guide.md](app-guide.md) before writing code: the app skeleton,
drawing, Japanese text, keys, widgets and the picoruby traps. Check every
API you use against the signatures (below) -- do not guess method names.

## The loop

1. **Start the runtime**: `runtime_up` (first time: downloads the release and
   builds the image, 1-2 minutes; later a few seconds). It also fetches the
   release's API signatures into `.work/sig/`.
2. **Pick the id**: `[a-z0-9_]`, at most 31 chars, not already in `apps/`.
   The directory, the files and `app_id` all use it.
3. **Write** `apps/<id>/<id>.app.rb` and `apps/<id>/<id>.app.toml` (shape in
   app-guide.md, "Manifest") with the Write tool, not a shell heredoc (a
   permission check may refuse a heredoc full of Ruby). Look at
   `apps/hello_store` for the smallest complete one.
4. **Run**: `app_run` with the id. It copies the directory to `/app/usr/<id>/`
   (where the App Store installs apps), starts it (stopping an older copy
   first), and returns the screen plus what the log said. Read the answer
   (next section) before anything else.
5. **Look and touch**: `screenshot`, then `input` (clicks, keys, text), then
   `screenshot` again. Look at the picture yourself every time; do not
   assume a draw call worked.
6. **Read the log** when something is off: `log` with `errors_only: true`, or
   `grep: "<your prefix>"` for your own `puts` lines.
7. **Fix and run again**: edit, `app_run` again (it reloads). Repeat 4-7.
8. **Check memory** with `app_ps` after using the app for a while (below).
9. **On the user's board** (only when they ask): `device_push`, `device_run`,
   `device_screenshot`, `device_input` (below).
10. **Make it ready for the store**: picture, `validate`, `rake` (below). Stop
   before opening a pull request unless the user asks for one; then follow
   "Pull request" below.
11. `runtime_down` when finished (the image and `.work/` stay).

Tell the user what you saw on the screen (and show the screenshot) rather
than only that it "should work".

## Larger apps: a plan and notes in the app's doc/

A session forgets what the last one knew. An app built in steps over
several sessions (a game with data files, scenes, saves), or any app whose
author asks for it, keeps two files in `apps/<id>/doc/`; a small app made in
one go needs none. Write them in the language you talk to the user in.
They are not in `app_files`, so the store does not install them.

- `doc/plan.md` -- what the app is for; how it is made (which file does
  what, the shapes of its data files, its screens); the decisions taken,
  each with its date; the steps, each with its state (planned, in progress,
  done).
- `doc/notes.md` -- step by step: what was done, what was measured (the VM
  pool peak from `app_ps`, file sizes), and the traps met and how they were
  got round, so the next session does not meet them again.

How to work with them:

1. At the start of a session, read `doc/plan.md` (and the latest part of
   `doc/notes.md`) before touching code.
2. Before a step, write what it will do into the steps of `doc/plan.md`.
3. When a choice is the user's (how the app behaves, what it shows), ask
   with the choices laid out, then write the answer and the date under the
   decisions.
4. When the step is checked on the screen, add its record to `doc/notes.md`
   and move what was settled into `doc/plan.md`: the plan says how the app
   is now, the notes say how it got there.

## Reading app_run's answer

- `running: false` -- the app ended. The reason is in `errors`.
- `errors` -- error lines and their backtraces. A Ruby exception names the
  file and line, e.g.
  `/app/usr/dice/dice.app.rb:23:in on_event: undefined method 'foo' (NoMethodError)`;
  the line number is the line in `apps/dice/dice.app.rb`. **An exception in
  any callback ends the app** (an error window appears on the screen); fix it
  rather than wrapping everything in `rescue`.
- `syntax_check` -- appears with "Compile error": the device's compiler does
  not say where, so this is the PC's `ruby -c` on the file, with the line.
  The device's parser takes current Ruby syntax (endless methods, `it`,
  `_1`, `case/in`, `{a:}` all work), so the PC's answer is nearly always
  the one to fix. If the PC finds nothing, halve the file until the device
  takes it.
- `log` -- the app's lines. `VM pool after compile: ... peak=N` is the memory
  the app needed while its source was compiled.
- `puts` / `p` in the app print to this log (prefix them, e.g.
  `puts "dice: rolled #{n}"`, so `log grep:` finds them).
- An error raised later (in `on_event`, `on_update`) shows up in `log`, not in
  app_run's answer: after a click that seems to do nothing, check
  `log errors_only: true`.

## Screen and input

- The screenshot is the whole screen at the size `runtime_up` started it
  at (426x240 unless you asked for another; 640x360 while a fullscreen app
  with `fullscreen_hires = true` is up, and on a 640x360 screen 426x240
  while a fullscreen app without `fullscreen_hires` / `fullscreen_any_size`
  is up). `input` coordinates are screen pixels of that picture.
- A window with a frame puts its drawing area (the "user area") at
  `(default_window_pos_x + 1, default_window_pos_y + 11)` on the screen, and
  the user area is 2 px narrower and 12 px shorter than
  `default_window_width/height`. Set the position in the manifest so you
  know where to click, and confirm on the screenshot. Fullscreen: the user
  area is the whole screen.
- `input` vocabulary: `click X Y`, `move X Y`, `down X Y`, `up X Y`,
  `key NAME` (`up down left right enter esc space tab backspace a-z 0-9
  f1-f12 ...`, `shift+NAME`, `ctrl+NAME`), `keydown` / `keyup`, `wheel N`,
  `text "ascii"`, `ime "<UTF-8 text>"`, `sleep MS`. One string, run left
  to right. There is no key repeat: `keydown right sleep 500 keyup right`
  holds the key, and the app sees one key_down and one key_up.
- `ime "..."` hands the app a committed Japanese string the way an input
  method does: **one key_down event per UTF-8 byte**, with `scancode` 0 and
  `character` the byte. FmrbUI's text field takes ASCII only; an app that
  wants Japanese text collects those bytes itself (app-guide.md, "Text
  input").
- The mouse pointer shows in screenshots; `input "move 425 239"` moves it
  out of the way.

## Testing

Two halves:

- **Logic on the PC.** Put rules and state (a board, a score, a parser) in
  a plain class that does not touch `@gfx` or the app, in the same `.app.rb`
  above the app class. Test it with the PC's Ruby from a throwaway script in
  `.work/` (not committed):

  ```ruby
  # .work/test_dice.rb -- run with: ruby .work/test_dice.rb
  class FmrbApp; end                    # enough for the file to load
  load File.expand_path("../apps/dice/dice.app.rb", __dir__)
  d = DiceRules.new(seed: 1)
  raise "roll out of range" unless (1..6).cover?(d.roll)
  puts "ok"
  ```

  Keep `FmrbConst::...` and `FmrbGfx::...` inside methods of the app class
  (or define the few constants you need in the test) so the file loads on
  the PC. A pass here proves the logic, **not** that the device's Ruby has
  every method you used: check those against the core-class signatures
  (`.work/sig/string.rbs`, `array.rbs`, `hash.rbs`, ...).
- **Everything else in the runtime**: drawing, events, timing, fonts,
  memory, and whether picoruby has a method. Drive it with `input`, look
  with `screenshot`, read `log`. For a question about picoruby itself, a
  scratch app run with `app_run app: ".work/probe"` that `puts` the answers
  is the quickest test:

  ```ruby
  # .work/probe/probe.app.rb
  class ProbeApp < FmrbApp
    def t(label)
      puts "probe: #{label} -> #{yield.inspect}"
    rescue => e
      puts "probe: #{label} -- #{e.class}: #{e.message}"
    end

    def on_create
      t("sort_by") { [3, 1].sort_by { |x| x } }
      t("format") { format("%03d", 7) }
    end
  end
  ```

  The answers are in app_run's `log` (a rescued NoMethodError also shows
  in `errors`; that is expected here).

Do not build a test framework; a few asserts in one script are enough.

## Memory (VM pool)

`app_ps` lists each app's `mem_used` / `mem_total` (bytes). This runtime is
64-bit and gives an app a 1.5 MB pool; the boards are 32-bit, where the same
app uses about half, and Retro's pool is 500 KB -- Retro is the limit.

- An empty app already uses about 420 KB here. Use the app for a while
  (start a game, play a round), then read `mem_used`, and look at the
  `peak=` of app_run's log.
- Keep both under about **700 KB** here (70 % of Retro's pool on a board).
  Above 70 % of a pool the garbage collector runs constantly and the app
  slows or dies without a message.
- Over about 1000 KB here it will not fit Retro: shrink it (fewer objects
  kept, smaller tables, no big strings built up), or leave `retro` out of
  `app_env`.

## Screen sizes

`runtime_up` takes `screen`: `426x240` (Modern, the default), `320x240`
(Retro's size) or `640x360` (a P4-Nano's desktop). A runtime already up at
another size is restarted at the one asked for (`restarted` in the answer
says so; apps you started are gone, `app_run` again); without `screen` it
keeps the size it has, and the answer's `screen` says which. Sizes other than
426x240 need Family mruby 3.3.0 or later in `runtime/release.env`; an older
release refuses them with a message saying so -- then say in your summary
that those sizes were not seen.

Write so the app survives all of them, and **look at it on each**:

- **Retro**: `runtime_up screen: "320x240"`, `app_run`, `screenshot`. Only
  the screen is Retro's -- the memory and speed are still the PC's, so the
  memory check above still decides whether it fits Retro.
- **P4-Nano**: `runtime_up screen: "640x360"`. A window sits on the bigger
  desktop; a fullscreen app without `fullscreen_hires` /
  `fullscreen_any_size` runs at 426x240 there, as on the board, and one
  with `fullscreen_hires = true` at 640x360.
- Go back with `runtime_up screen: "426x240"` before the store picture, so it
  is taken at Modern's size.

- **A window**: keep `default_window_width` <= 300 and
  `default_window_height` <= 200 and it fits Retro too (its menu bar takes
  the top). A bigger window means listing only `modern` / `web` and setting
  `app_min_width` / `app_min_height`.
- **Fullscreen**: the user area is 320x240 on Retro and 426x240 on Modern.
  Lay out from `@user_area_width` / `@user_area_height` (and redraw in
  `on_resize`), or design for 320x240 and centre it. `fullscreen_hires =
  true` gives 640x360 (you can see this in the runtime at any size);
  app-guide.md has the other keys.
- Japanese text: `set_font(:ja, 12)` exists everywhere; `:ja, 16` does not
  on Retro.
- Say in your summary which sizes you actually saw (the runtime's three, a
  board's).

## API signatures (.work/sig)

`runtime_up` (or `rake sig`) puts the RBS signatures of the release the
runtime runs in `.work/sig/` -- what the device has, with real arguments.
`.work/` is gitignored, so search it by naming the path (Grep with path
`.work/sig`). Each method's comment is its help, `Japanese <<en>> English`.
The `fmrb_*` files are the whole Family mruby API: **a method that is not
there does not exist on the device**. The core-class files (`string.rbs`,
`array.rbs`, ...) list what is promised; a few more methods exist, and many
the PC's Ruby has do not (app-guide.md, "picoruby traps").

| for | file |
|---|---|
| app base class: callbacks, event hash, window, theme colours, timers, settings, Pub/Sub, file dialog | `fmrb_app.rbs` |
| drawing, text, fonts, images; sprites | `fmrb_gfx.rbs`, `fmrb_sprite.rbs` |
| buttons, toggles, steppers, enums, text fields, scrollbars, HitAreas | `fmrb_ui.rbs` |
| `KEY_*` (HID usage ids), `PLATFORM`, theme constants | `fmrb_const.rbs` |
| sound (notes, WAV, NSF), MIDI and MML | `fmrb_audio.rbs`, `fmrb_midi.rbs` |
| files | `fmrb_file.rbs`, `dir.rbs`, `io.rbs` |
| time, delays | `machine.rbs`, `time.rbs` |
| translations, logging, TOML, colour names | `fmrb_misc.rbs` |
| tiles, pictures, raycasting, p5-style drawing | `fmrb_tile.rbs`, `fmrb_picture.rbs`, `fmrb_raycast.rbs`, `fmrb_p5.rbs` |
| JSON, MessagePack, random numbers, FFT | `json.rbs`, `message_pack.rbs`, `rng.rbs`, `random.rbs`, `fmrb_fft.rbs` |
| network, Asterism (other devices) | `fmrb_net.rbs`, `fmrb_asterism.rbs`, `fmrb_table_client.rbs` |
| core classes as the device has them | `string.rbs`, `array.rbs`, `hash.rbs`, `integer.rbs`, `float.rbs`, `kernel.rbs`, ... |
| Struct, Data, Fiber, Enumerator, Comparable, Random (3.5.0 and later) | `struct.rbs`, `data.rbs`, `fiber.rbs`, `enumerator.rbs`, `comparable.rbs`, `random.rbs` |

`fmrb_system.rbs` (Wi-Fi, power, volume) is for the desktop and the
settings app; an ordinary app does not change the machine's settings. Pins
and buses (`gpio.rbs`, `i2c.rbs`, `uart.rbs`) do nothing in the runtime.

## Ready for the store

1. **Picture** `apps/<id>/<id>.png`: move the pointer away, then
   `screenshot` with the window's rectangle and `out`:
   `x`, `y` = the window's position, `w`, `h` = its size (frame included),
   `out: "apps/<id>/<id>.png"`. The answer shows the cut-out; if it is off,
   take it again with the corrected rectangle. (Outside MCP:
   `ruby tools/fmrb_dev.rb crop X Y W H apps/<id>/<id>.png` cuts the last
   `.work/screen.png`.) The store shows it at its size when asked (Space or
   Pictures), shrunk to fit its window; a capture of the whole screen is
   fine. At most 640x480 and 65,536 bytes; up to four pictures with
   `app_images = ["<id>.png", ...]`.
2. **Manifest**: `app_id`, `app_version` (`1.0.0`), `app_author` (ask the
   user; when you cannot ask, use `git config user.name` and say so in your
   summary; never invent a name), `app_description` (+ `_ja`), `app_category`,
   `app_env`, `app_license` (MIT unless the user says otherwise).
   `app_env` lists where it has actually run. An app you ran and looked at
   in the runtime (426x240) **counts as checked on `modern`**: list
   `modern`. Add `retro` / `web` only when the user has run it there or asks
   for it, after the size and memory checks above (seeing it at 320x240 in
   the runtime is the size check, not the run on Retro). `app_env` is a note,
   not a gate: a store elsewhere still installs the app and marks it "not
   checked", so never add a machine just to make it installable there.
   `app_category` picks the launcher tab (game, tool, development, media,
   iot, language, demo); take the one a user would look under, from the
   table in the README's "Category and where it ran".
3. `validate` with the id, until it says `ok: true`.
4. `rake registry` at the top of the checkout: validates every app and
   regenerates `registry.json` and `registry.tsv`; those belong in the same
   commit as the app.
   Plain `rake` (what CI runs) also fails while any of that is uncommitted
   ("not what apps/ generates") -- expected before the commit; after
   committing, `rake` must pass.
5. Do not delete `.work/` or other apps. Commit or open a pull request only
   when the user asks.

## On a device (Wi-Fi)

A Modern board (Tab5, P4-Nano) runs the app the same way, sent over Wi-Fi.
Do this when the user asks to try it on their board, after it works in the
runtime.

1. `device_list`. If their board is not there, ask for its address (Config
   on the board shows it) and a short name, then `device_add`.
   - The answer's `build` says `development` (open to anyone: done) or
     `release`. A release build needs pairing once: ask the user to open
     Config > Remote control on the board, step to "Pair a PC" and read you
     the six-digit number; `device_add` again with `pair_code` while it is
     still shown.
   - The address and the token stay on this PC (`~/.config/fmrb/`). Never
     write an address, a board name or a token into a file of the
     repository, an app or a commit.
2. `device_push` with the id: sends what the store would install (manifest,
   script, `app_files`), only what changed, and checks it on the board.
   - It refuses an app the board already has from the App Store (or from
     anywhere but `device_push`), saying so, and sends nothing. Tell the
     user that sending would replace their store copy with this checkout's,
     and pass `overwrite: true` only when they agree. An app `device_push`
     sent before is updated without asking (it leaves a `.fmrb_dev_push`
     mark in the folder; leave that file alone).
3. `device_run` `action: "launch"`, then `device_screenshot` and
   `device_input` (same words as `input`; `ime` is not there, `alt+` is).
   The board's screen may be 640x360; the screenshot says its size.
4. The board's log does not come over Wi-Fi. An exception shows as an error
   window on its screen: read it from the screenshot, then reproduce it in
   the runtime (`app_run`, `log errors_only: true`) to find the line.
5. **Memory on the board**: use the app for a while, then `device_run`
   `action: "ps"`. Each app's `mem_used` / `mem_peak` / `mem_total` is its VM
   pool (32-bit here, so about half the runtime's figures); keep the peak
   under 70 % of the total. `stack_free` is the least the app's task stack
   has had free (bytes); the nearer it comes to 0, the nearer the app is to
   a stack overflow (then `task_stack_kb` in the manifest). `action: "info"` gives the board as a whole (internal RAM and
   PSRAM free and lowest free, storage free, apps of the slots). No serial
   cable or log is needed for either. An older firmware leaves these out
   (`info` is null): say so and judge from the runtime's `app_ps`.
6. **A video** (when the user asks for one): `ruby tools/fmrb_dev.rb device
   record SECONDS [OUT.mp4]` in the background, with `device_input` playing
   meanwhile. It has no sound and about 15 pictures a second, and needs
   ffmpeg on the PC. Look at a few of its pictures before saying it is good.
7. `device_run` `action: "kill"` when done. `action: "remove"` deletes
   `/app/usr/<id>/` from the board -- only for a copy the user does not want
   to keep; it refuses when that directory holds files the app did not send,
   and refuses a copy installed from the App Store (no `.fmrb_dev_push`
   mark) unless `force: true`, which you pass only when the user agrees.
   Never delete anything else on the board.

A device that does not answer: the board is off, asleep or on another
network, or its address changed (`device_add` again with the new one). Ask
the user; do not guess addresses.

## Pull request

Only when the user asks for a pull request (or asks to "publish" the app,
in any language, and agrees to one). Never push or open it on your own.

1. "Ready for the store" above is done: `validate` says ok, `rake registry`
   ran.
2. A branch: `git switch -c app/<id>` (from an up-to-date `main`).
3. Commit the app with what `rake registry` regenerated:
   `git add apps/<id> registry.json registry.tsv`, a message like
   `Add <id>: <one line of what it does>`. Then `rake` must pass (it is
   what CI runs).
4. Draft the pull request and show it to the user before sending:
   title `Add <id>: ...`; body: what the app does, how to use it (keys,
   clicks), where it ran (`app_env`, the runtime and/or their board), the
   VM pool use you saw, the picture. Do not put addresses or board names
   in it.
5. When the user says to send it: `git push -u origin app/<id>` (their fork
   if they cannot push here), then
   `gh pr create --repo family-mruby/family-mruby-apps --base main --title "..." --body-file <draft>`.
   Without `gh`: fork family-mruby-apps on GitHub, `git remote add fork
   <your fork's URL>`, `git push -u fork app/<id>`, and open the pull request
   from the "Compare & pull request" button on GitHub.

CI runs `rake` (selftest, validate, registry) on the pull request; once it
is merged the app appears in the store.
