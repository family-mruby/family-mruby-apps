---
name: fmrb-app
description: Write, run, check and fix a Family mruby app (apps/<id>/<id>.app.rb + <id>.app.toml) in this repository, on the released Family mruby through the fmrb-apps MCP tools (runtime_up, app_run, screenshot, input, log, validate), then make it ready for the App Store. Use for any request to make, change, try or debug an app or a game here, e.g. "make an app that ...", "add a feature to apps/foo", "why does my app crash". Japanese requests too, e.g. 「アプリを作って」「ゲームを作って」「〇〇するアプリ」「このアプリを直して」「画面で確かめて」「App Store に出したい」.
---

# Making a Family mruby app

Family mruby runs Ruby apps (mruby / picoruby, a smaller Ruby than the PC's)
on small boards: Retro (ESP32-S3, 320x240) and Modern (ESP32-P4, 426x240,
some 640x360), plus a browser build and a Linux build. In this repository an
app is one directory, `apps/<id>/`, and the tools run it on the **released**
Linux build in a docker container -- the Modern desktop, 426x240, headless.
Nothing is built from source.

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
9. **Make it ready for the store**: picture, `validate`, `rake` (below). Stop
   before opening a pull request unless the user asks for one.
10. `runtime_down` when finished (the image and `.work/` stay).

Tell the user what you saw on the screen (and show the screenshot) rather
than only that it "should work".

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

- The screenshot is the whole screen, 426x240 (640x360 while a fullscreen
  app with `fullscreen_hires = true` is up). `input` coordinates are screen
  pixels of that picture.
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

The runtime shows Modern's 426x240 only. It cannot show Retro's 320x240, nor
a board whose desktop is 640x360. Write so the app survives all of them:

- **A window**: keep `default_window_width` <= 300 and
  `default_window_height` <= 200 and it fits Retro too (its menu bar takes
  the top). A bigger window means listing only `modern` / `web` and setting
  `app_min_width` / `app_min_height`.
- **Fullscreen**: the user area is 320x240 on Retro and 426x240 on Modern.
  Lay out from `@user_area_width` / `@user_area_height` (and redraw in
  `on_resize`), or design for 320x240 and centre it. `fullscreen_hires =
  true` gives 640x360 (you can see this in the runtime); app-guide.md has the
  other keys.
- Japanese text: `set_font(:ja, 12)` exists everywhere; `:ja, 16` does not
  on Retro.
- Say in your summary which sizes you actually saw.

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
| JSON, MessagePack, random numbers, FFT | `json.rbs`, `message_pack.rbs`, `rng.rbs`, `fmrb_fft.rbs` |
| network, Asterism (other devices) | `fmrb_net.rbs`, `fmrb_asterism.rbs`, `fmrb_table_client.rbs` |
| core classes as the device has them | `string.rbs`, `array.rbs`, `hash.rbs`, `integer.rbs`, `float.rbs`, `kernel.rbs`, ... |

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
   `.work/screen.png`.) A picture exactly the size of a screen is refused
   unless the app is fullscreen. Thin lines vanish at the store's 32x24
   thumbnail; catch the app with something solid on screen.
2. **Manifest**: `app_id`, `app_version` (`1.0.0`), `app_author` (ask the
   user; when you cannot ask, use `git config user.name` and say so in your
   summary; never invent a name), `app_description` (+ `_ja`), `app_category`,
   `app_env`, `app_license` (MIT unless the user says otherwise).
   `app_env` lists where it has actually run. An app you ran and looked at
   in the runtime (426x240) **counts as checked on `modern`**: list
   `modern`. Add `retro` / `web` only when the user has run it there or asks
   for it, after the size and memory checks above.
3. `validate` with the id, until it says `ok: true`.
4. `rake registry` at the top of the checkout: validates every app and
   regenerates `registry.json`, `registry.tsv` and
   `apps/<id>/<id>.thumb.png`; those belong in the same commit as the app.
   Plain `rake` (what CI runs) also fails while any of that is uncommitted
   ("not what apps/ generates") -- expected before the commit; after
   committing, `rake` must pass.
5. Do not delete `.work/` or other apps. Commit or open a pull request only
   when the user asks.
