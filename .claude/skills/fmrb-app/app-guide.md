# Writing a Family mruby app

What an app in `apps/<id>/` looks like and the rules it lives by. For every
method, the signature in `.work/sig/` is the authority (SKILL.md, "API
signatures"); this page is the map.

## Skeleton

```ruby
class DiceApp < FmrbApp
  def on_create                 # once, after the window exists
    @gfx.set_font(:ja, 12)      # only if you draw Japanese
    @n = 0
    draw_screen
  end

  def draw_screen
    clear_user_area             # the theme's paper colour; also redraws the frame
    @gfx.draw_text(4, 4, "count: #{@n}", theme_fg)   # (0, 0) = top left of the user area
    @gfx.present                # nothing shows until present
  end

  def on_event(ev)              # moving / closing the window is already handled
    return unless ev[:type] == :mouse_up && ev[:button] == 1
    @n += 1
    draw_screen
  end

  def on_update                 # return value = ms until the next call
    200
  end

  def on_destroy                # optional: stop sounds, unsubscribe
  end
end
```

- The file **only defines classes**. No `DiceApp.new.start` at the end and
  no top-level `begin/rescue`: once the file is read, the firmware makes the
  one `FmrbApp` subclass and starts it. With two subclasses in one file
  (e.g. a shared base), name the one to start with `class = "DiceApp"` in the
  manifest.
- Callbacks: `on_create`, `on_event(ev)`, `on_update` (returns ms),
  `on_resize(w, h)`, `on_control(msg)` (messages, Pub/Sub, files),
  `on_suspend` / `on_resume`, `on_destroy`, `on_quit_request`. All are in
  `fmrb_app.rbs`.
- **An exception in any callback ends the app** with an error window. Do
  not wrap callbacks in `rescue` to hide one; fix it.
- Never block: no `sleep`, no long loops in a callback. Spread work over
  `on_update` calls, or `set_timer(ms) { ... }` for a one-shot later call.

## Manifest (`apps/<id>/<id>.app.toml`)

```toml
# What the device reads
app_screen_name = "Dice"
app_screen_name_ja = "..."           # the name in Japanese
default_window_mode = "window"      # or "fullscreen"
default_window_width = 200          # the default is 100x100: about 15 characters a line
default_window_height = 120
default_window_pos_x = 50
default_window_pos_y = 50

# What the store reads
app_id = "dice"                     # = the directory name, [a-z0-9_]{1,31}
app_version = "1.0.0"
app_author = "..."                  # ask the user
app_description = "Roll a die with a click"
app_description_ja = "..."           # the description in Japanese
app_category = "game"               # the launcher tab: game tool development media
                                    # iot language demo (README "Category and where it ran")
app_env = ["modern"]                # where it has actually run (SKILL.md)
app_license = "MIT"
```

- No `#---fmrb` block in the `.rb`: the store needs the `.app.toml`, and
  `validate` rejects having both.
- Optional keys worth knowing: `single_instance = true` (refuse a second
  copy), `fullscreen_hires = true` (a fullscreen app that wants 640x360 on
  Modern; lay out from the size it gets), `fullscreen_any_size = true` (a
  fullscreen app that lays itself out at any size), `window_frame = "none"`
  (no frame: a mascot or avatar), `resizable = 1` with `min_window_width` /
  `_height`, `app_min_width` / `app_min_height` (the screen it needs; then
  leave out the environments it does not fit), `app_files = [...]` (extra
  files to install next to the script, e.g. pictures).
- Leave out `task_stack_kb`, `required_heap_kb_*` and `large_memory` unless
  something actually fails without them. On a board, `device_run` `ps` shows
  whether they are needed: `stack_free` (the least free stack, bytes) and the
  pool's peak against its total.
- `app_files` are installed in `/app/usr/<id>/`; read them from there. An
  entry ending in `/` (`"assets/"`) installs every file under that directory;
  an app with files in directories needs `app_min_os = "3.4.0"` or later.

## The C stack (an overflow reboots the board)

An app's task has 16 KB of C stack and a plain app already uses about 9.
What is left holds **two** nested calls from C back into Ruby (about 3.4 KB
each). An overflow is not an exception: the board restarts, and `rescue` does
not help. The runtime and the browser build have a larger stack and do not
show it.

- Free, however deep: method calls and recursion, `each`, `times`, `map`,
  `sort_by`, `new`, `send`, `instance_eval`, string interpolation.
- About 3.4 KB per level: the block of `sort { }`, the block of
  `Hash.new { }`, your own `inspect` or `==` called through an Array or Hash.
  Keep these short and do not nest them. Write `sort_by { |a| a.x }` instead
  of `sort { |a, b| a.x <=> b.x }`; walk trees with your own methods.
- A library sets itself up where its name is first used (JSON, Net, Regexp,
  Asterism, MIDI, Fmrb::Fft): use it first somewhere shallow, such as the top
  of `on_create`, not inside one of the blocks above.
- After exercising the app on a board, read `stack_free` in `device_run`
  `ps`. Under 2,000 bytes: restructure. Raise `task_stack_kb` only when the
  design is deep by nature; it takes internal RAM, and a busy board then
  refuses to start the app.

## Coordinates and the window

- `@gfx` and mouse events (`ev[:x]`, `ev[:y]`) both measure from the top
  left of the **user area**: inside the frame for a window, the whole screen
  for fullscreen. Never add the window's position yourself.
- Its size: `@user_area_width`, `@user_area_height` (also `user_area_width`).
  It changes on fullscreen and resize; `on_resize(w, h)` is called, redraw
  there.
- Clear with `clear_user_area` (or `clear_user_area(FmrbGfx::BLACK)`). Do not
  `@gfx.clear` or fill the whole window: that erases the frame. Do not call
  `draw_window_frame` yourself.
- `@window_gfx` draws on the frame (origin = the window's top left);
  `ev[:wx]`, `ev[:wy]` are mouse positions in that space.

## Drawing

- Colours are RGB332 integers (0-255): `FmrbGfx::WHITE`, `BLACK`, `RED`, ...,
  or a number (`0xE0` red, `0x1C` green, `0x03` blue). A colour is cut to
  3-3-2 bits.
- **Use the theme for ordinary screens**: `clear_user_area` (paper colour),
  text in `theme_fg`, faint text and lines `theme_border`, emphasis
  `theme_accent`, text on a dark fill `theme_fg_light`. The desktop is light;
  white text on it disappears. Yellow, cyan and bright green are unreadable
  on white: use darker values (orange `0xE8`, dark green `0x14`, blue `0x03`).
- A game or a picture may choose its own colours; say so with an explicit
  `clear_user_area(FmrbGfx::BLACK)`.
- `0x01` is the see-through colour; do not draw with it.
- Call `@gfx.present` once after a batch of drawing. Draw only what changed:
  every draw call travels to the graphics side one at a time.
- Shapes: `fill_rect`, `draw_rect`, `fill_round_rect`, `draw_line`,
  `fill_circle`, `draw_circle`, `fill_triangle`, ...; images: `load_image` /
  `draw_image` (PNG); sprites in `fmrb_sprite.rbs`; `draw_button(x, y, w, h,
  label, fill, fg)` draws a rounded button (picture only).

## Text and Japanese

- `@gfx.set_font(:ja, 12)` for Japanese (12 px high, ASCII 6 px wide,
  full-width 12 px). `:ja, 8` is smaller; `:ja, 16` does not exist on Retro;
  `:default` is the 6x8 ASCII font. Plain `draw_text` draws mixed Japanese
  and ASCII correctly; do not pass `mixed: true` (it forces 8 px kanji).
- `@gfx.text_width(str)` measures with the font and size selected **now**:
  select the font first. `@gfx.font_height` is the line height.
- Long text: `@gfx.fit_text(str, width_px, "..")`, `wrap_text`,
  `draw_text_lines`. Do not cut strings by character count.
- `String#length` counts UTF-8 characters; use `bytesize` / `getbyte` for
  bytes.
- Language of the machine: `FmrbApp.language` (`"ja"` / `"en"`); the runtime
  starts in `en` unless `.env` says `FMRB_LANGUAGE=ja`. `FmrbI18n` keeps
  translated strings.

## Keys and mouse

```ruby
def on_event(ev)
  case ev[:type]
  when :key_down
    case ev[:scancode]                # HID usage id: the same on every machine
    when FmrbConst::KEY_LEFT  then move(-1, 0)
    when FmrbConst::KEY_RIGHT then move(1, 0)
    when FmrbConst::KEY_UP    then move(0, -1)
    when FmrbConst::KEY_DOWN  then move(0, 1)
    when FmrbConst::KEY_SPACE then fire
    end
  when :mouse_down, :mouse_up, :mouse_move
    # ev[:x], ev[:y] in the user area; ev[:button] 1 = left, 3 = right
  when :mouse_wheel
    # wheel_notches(ev)
  end
end
```

- Match keys on `ev[:scancode]` with `FmrbConst::KEY_*`, not on
  `ev[:keycode]` (differs by platform). `ev[:character]` is the typed
  character code. Modifiers: `ev_ctrl?(ev)`, `ev_shift?(ev)`.
- There is no key repeat event; for "while held", note key_down / key_up in
  a flag and move in `on_update`.
- Do not depend on Alt: the tools cannot send it, so it cannot be checked.

## Text input

- `FmrbUI#text_field` gives a one-line field: click to focus, Enter makes
  `handle` return its id, `field_text(id)` reads it. **It takes ASCII only.**
- Japanese arrives from an input method (or the runtime's `input ime "..."`)
  as one `key_down` per UTF-8 byte, `scancode` 0 and `character` the byte.
  Collect them yourself:

  ```ruby
  # in on_create: @text = String.new; @pend = String.new; @need = 0
  def take_byte(b)                    # call for key_down with scancode 0, character >= 0x80
    if @need == 0
      @need = b >= 0xF0 ? 3 : (b >= 0xE0 ? 2 : (b >= 0xC0 ? 1 : 0))
      @pend = String.new
    else
      @need -= 1
    end
    @pend << b.chr
    @text << @pend if @need == 0      # a whole character arrived
  end
  ```

  ASCII keys come as ordinary key_downs with `character` 32-126; Backspace
  is `FmrbConst::KEY_BACKSPACE`.

## Widgets (FmrbUI)

For screens with buttons, toggles and fields, do not write hit tests and
pressed looks yourself:

```ruby
def on_create
  @ui = FmrbUI.new(self)
  @ui.button(:roll, 4, 4, 60, 16, "Roll")
  @ui.toggle(:big, 70, 4, 50, 16, "Big", on: false)
  @st = @ui.stepper(:count, 4, 24, 108, 14, 1, 1, 5)   # value, min, max
  clear_user_area
  @ui.flush
end

def on_event(ev)
  case @ui.handle(ev)                 # returns the id of what was used, or nil
  when :roll  then roll
  when :count then @count = @st.value
  when nil    then return @ui.flush   # only the pressed look changed
  end
  draw_picture                        # your own drawing
  @ui.flush                           # draws dirty widgets and presents
end
```

- Widgets: `label`, `button`, `toggle` (`group:` makes radio buttons),
  `stepper`, `enum`, `scrollbar`, `text_field`. Build them once in
  `on_create`; `flush` draws only what changed. Do not draw them every
  frame, and do not pass blocks: `handle` returns an id to `case` on.
- Text too long for a widget is shortened with `..` by the widget.
- Tabs (Family mruby 3.7.0, `app_min_os = "3.7.0"`):
  `@ui.tabs(:tabs, x, y, w, h, ["Find", "Installed"], selected: 0)`;
  `handle` returns `:tabs` only when the choice changes, `@ui.value(:tabs)`
  is the index, `@ui.set_value` moves it. `@ui.focus(:tabs)` lets left/right
  switch tabs from the start. Space right of the last tab is the app's.
- A screen redrawn whole every time (a game table): draw buttons with
  `@gfx.draw_button` and register the clickable rectangles in
  `FmrbUI::HitAreas` (`clear`, `add(id, x, y, w, h)`, `id_at(x, y)`).

## Web apps and Ruby gems (3.7.0)

- A folder with `config.ru` and an `.app.toml` with `rack = "config.ru"` and
  `rack_port = 8080` is a Web app: the device serves it on the network, and
  the same folder runs with CRuby's `rackup`. Add `app_gems = ["sinatra"]`
  for gems the store installs with the app (rack, Sinatra, mqtt and the
  others in the store's gems list are pure Ruby from rubygems.org).
- Sinatra's calls are deep: give such an app `task_stack_kb = 40`, and
  `large_memory = 1`. Needs `app_min_os = "3.7.0"`.
- CRuby threads (`Thread`, `Queue`, `Mutex`, `Monitor`) work on the boards,
  the simulation and the Linux build (a reader thread that blocks on a
  socket lets the app keep drawing); in the browser build there is one
  thread only.

## Time

- `on_update`'s return value is the delay to the next call in ms (16-33 for
  animation, 100-1000 for a clock or a slow screen).
- Measure real time with `Machine.board_millis`; do not count frames.
- `set_timer(ms) { ... }` runs a block once, later; `clear_timer(id)`.
  Inside such a block use instance variables, not outer locals.
- Never `sleep` in a callback; it freezes the app.

## Saving, messages, files

- Settings that survive a restart: `app_settings` (a Hash) and
  `save_app_settings(hash)`; larger state: `app_state` / `save_app_state`.
- Pub/Sub between apps: `subscribe("topic")` in `on_create`,
  `publish("topic", {"k" => 1})`; the data arrives in
  `on_control(msg)` with `msg["cmd"] == "topic_data"`, `msg["topic"]`,
  `msg["data"]` (String keys). The publisher does not receive its own
  message, and nothing is retained for later subscribers.
- Opened with a file: when the user opens a file with your app (an
  association) or a file dialog (`request_file_select`) returns,
  `on_control(msg)` gets `msg["cmd"] == "file_selected"` and `msg["path"]`.
- Files: `File.open(path, "r")` / `"w"` with `read` / `write`; check paths
  with `File.exist?`. The user's files are under `/home`.

## Sprites and tiles traps

Limits of Family mruby 3.5.3, the runtime's release. The release after
3.5.3 fixes each one; an app that relies on a fix needs `app_min_os` set to
that release. Each item names its entry in fmruby-core
`doc/game_tiles_sprites/plan.md`.

The runtime is the Linux build of the Modern machine: it draws like the
ESP32-P4, even when started at Retro's 320x240. What works in the runtime
can still fail on a Retro board.

- A sprite only lets colour 0 through on the ESP32-P4 and in the runtime
  (S1). `SpriteImage` with `transparent_color: 0x01` (what a PNG's
  see-through pixels load as) shows those pixels dark blue and lets black
  through instead. Bake the picture so that the see-through pixels are pure
  black and the pixels that really are black are a near-black such as
  (36,0,0), and use `transparent_color: 0`. Fixed after 3.5.3.
- Sprite images are shared by every app and the desktop (S2): 160 on the
  ESP32-P4 and in the runtime, 64 on Retro. A sprite instance takes at most
  8 frames; a 9th gives only `argument out of range`. After 3.5.3: 256
  images and 16 frames on Modern (Retro stays at 64 and 8), errors that
  give the limit, and `SpriteInstance#source_rect=` to show one cell of a
  character sheet held in one image.
- `TileSheet` always keys colour 0 (T2). After 3.5.3:
  `TileSheet.new(..., transparent_color:)`.
- `TileRing` stamps the cells that come into view without clearing them
  first, and has no way to redraw a cell whose tile changed (T3). Make sure
  every visible cell has an opaque tile (pad the map's edge), and do not
  count on changing the map in place. After 3.5.3 it clears each cell first
  (`clear_color:`, 0 by default), and `TileMap#set_tile` with
  `TileRing#invalidate` redraws a changed cell; `TileMap.from_bytes` makes
  a map from a String (T1).
- `TileMap#walkable?` is fast only for tile numbers below 30 (T4); with
  larger numbers keep your own table. Fixed after 3.5.3.
- `set_viewport` works on the ESP32-P4, in the runtime and in the browser
  build; Retro ignores it. Do not gate it on `CHIP_MODEL == "ESP32-P4"`
  (the runtime would be left out): use
  `FmrbConst::HW_FAMILY == "modern"` (D1).

## picoruby traps

The device's Ruby is small. The PC's Ruby will run things it will not.

- **Block calls are slow** (about 0.4 ms each on a board). For loops over
  more than a few dozen items use `while` with an index, not `each` /
  `times` / `map`. `Array#include?` is slow too: use `index` or plain
  comparisons in hot paths.
- From Family mruby 3.5.0 the device has mruby's own extension gems:
  `Array`/`Enumerable` `sort_by`, `min_by`, `max_by`, `sum`, `each_slice`,
  `each_cons`, `zip`, `tally`, `group_by`, `count { }`; `shuffle`, `sample`
  and `Random`; `Hash#fetch`, `dig`, `slice`, `transform_values`;
  `Integer#even?`, `odd?`, `digits`; `clamp`; `tap`, `then`,
  `instance_exec`; `Struct`, `Data.define`; `catch` / `throw`; `Fiber`,
  `Enumerator` (`each` without a block, `next`) and `lazy`. `eval` and
  `instance_eval` take a string, and an error in it names the file and line
  you pass. An app that uses any of these needs `app_min_os = "3.5.0"`;
  before 3.5.0 they raise NoMethodError / NameError.
- `rand` with no argument returns a Float in 0...1, as in CRuby; `rand(n)`
  returns an Integer. `Hash#merge!` needs at least one argument.
- `Regexp` (`/.../`, `=~`, `match`, `scan`, a pattern in `gsub` / `sub` /
  `split`) is there from 3.7.0 on Modern and from 3.9.0 on Retro: an app that
  uses it needs `app_min_os = "3.7.0"`, or `"3.9.0"` when it also runs on
  Retro. `\w` and `\d` are ASCII only, and there is no `\p{...}`. `scan`,
  `match`, `match?` and `=~` join `String` when the app first uses a `Regexp`;
  called with a String before that, they raise NoMethodError.
- `File.binread` and `defined?` were missing in 3.2.0; check them in a scratch
  app before use.
- There, though easy to doubt: `Array#pack`, `String#unpack`, `gsub` /
  `sub` with a String pattern, `format`, `inject` / `reduce`, `sort { }`,
  `find`, `any?`, `flatten`, `rjust`, `divmod`, `Array.new(n) { }`.
- Inside a class body, a bare constant such as `JSON` or `File` is looked up
  as `DiceApp::JSON` and fails: write `::JSON`, `::File`.
- Multiple assignment into array elements (`a[i], a[j] = a[j], a[i]`) is
  broken: swap through a temporary.
- Constant tables in the class body: use number literals or
  `FmrbConst::...`; `FmrbGfx::WHITE` and friends are safe inside methods.
- Start a string you will append to with `String.new` or `"...".dup`, not a
  literal.
- The core-class signatures (`string.rbs`, `array.rbs`, `hash.rbs`, ...)
  list what is promised, not everything there is. Before relying on a
  method that is not listed, try it in a scratch app (SKILL.md, "Testing").
