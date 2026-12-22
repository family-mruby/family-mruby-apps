# family-mruby-apps

Apps for [Family mruby](https://github.com/family-mruby/family-mruby), and the
list the store reads.

Write an app in Ruby, open a pull request, and once it is merged the app shows
up in the browser store and can be installed on a device.

## Writing an app with Claude Code

This repository comes with tools that let [Claude Code](https://claude.com/claude-code)
run the app it is writing on the released Family mruby, look at the screen,
click and type, and read the log. Nothing is built from source: the tools
install the release's Linux package into a Docker container.

### Requirements

- Linux on x86-64 or arm64, including WSL2 on Windows. (macOS is untested:
  the tools reach the container through Unix sockets in a mounted folder.)
- Docker, usable without sudo (your user in the `docker` group, or Docker
  Desktop). Installing Docker is the only step that needs sudo.
- Ruby 3.1 or later (with rake) and git. No gems: the tools use the standard
  library only.
- Claude Code.

On Ubuntu (24.04 or later) that is, once:

```
sudo apt install ruby git docker.io
sudo usermod -aG docker $USER     # then log out and in again
```

### Setup

```
git clone https://github.com/family-mruby/family-mruby-apps.git
cd family-mruby-apps
rake setup
```

`rake setup` downloads the release `.deb` named in `runtime/release.env` from
GitHub (about 4 MB, checked against its sha256) and builds the image
`fmrb-apps-runtime:<version>-<arch>` (about 430 MB, a minute or two). You can
skip it: the first `runtime_up` does the same.

Then start Claude Code in the checkout and allow the `fmrb-apps` MCP server
when it asks (it is registered in `.mcp.json`):

```
claude
```

### Letting the tools run without asking

Claude Code asks before each tool and command it has not been allowed. To
let file edits, the `fmrb-apps` tools, `rake`, Ruby, a few file commands and
read-only commands run without asking (handy from a phone), add this to your
own settings -- this checkout's `.claude/settings.local.json` (not
committed), or `~/.claude/settings.json` for every project. Nothing is
allowed just by cloning the repository.

```json
{
  "enabledMcpjsonServers": ["fmrb-apps"],
  "permissions": {
    "defaultMode": "acceptEdits",
    "allow": [
      "mcp__fmrb-apps__*",
      "Bash(cp *)", "Bash(mkdir *)", "Bash(sed -i *)",
      "Bash(rake:*)",
      "Bash(ruby *)",
      "Bash(ls:*)", "Bash(cat:*)", "Bash(head:*)", "Bash(tail:*)",
      "Bash(grep:*)", "Bash(sed -n:*)",
      "Bash(git status:*)", "Bash(git diff:*)", "Bash(git log:*)"
    ]
  }
}
```

`Bash(ruby *)` lets Claude run any Ruby script it writes (it checks an app's
logic that way), and `cp`, `mkdir` and `sed -i` change files anywhere your
user can. Leave those lines out if you would rather be asked; then add
`"Bash(ruby tools/fmrb_dev.rb:*)"` so the dev CLI still runs without asking.

### From your phone

Run Claude Code's Remote Control in the checkout on your PC, inside tmux (or
any terminal that stays open), and drive it from the Code tab of the Claude
mobile app or claude.ai/code:

```
tmux new -s fmrb-apps
claude remote-control --name fmrb-apps --permission-mode acceptEdits
```

Start `claude` in the checkout once first, to answer the trust question for
the folder. The first Remote Control run asks to enable it (`y`) and how to
start sessions (`1`, `same-dir`, is the simple choice); it is ready when it
says `Connected`.

- **Leave it running**: press `Ctrl+b`, then `d`. You are back in your shell
  and Remote Control keeps running inside tmux; the terminal can be closed.
- **On the phone**: open the Code tab of the Claude app (or claude.ai/code),
  pick `fmrb-apps` and start a session there. Screenshots from the tools show
  up on the phone; the runtime and your board stay on the PC's network.
- **Look at it again**: `tmux attach -t fmrb-apps`.
- **Stop it**: attach, press `Ctrl+C`, then `exit` to close tmux.
- A restart of the PC stops it: run the two commands above again.

### Your first app

Ask for one, for example: *"Make an app `dice` that rolls a die when I click,
run it and show me the screen."* Claude will start the runtime, write
`apps/dice/dice.app.rb` and `dice.app.toml`, run it and look at the
screen. The skill `fmrb-app` (`.claude/skills/fmrb-app/`) tells it how an
app is written, tested and made ready for the store, so plain requests work:
*"Make a game where the arrow keys move a square"*, *"Add a high score to
apps/dice"*, *"Get apps/dice ready for the App Store"* (in Japanese too).
The tools it uses:

| tool | what it does |
|---|---|
| `runtime_up` / `runtime_down` | start / stop Family mruby (headless, 426x240; `screen` picks 320x240 or 640x360 from 3.3.0 on) |
| `app_run` | copy `apps/<id>/` to `/app/usr/<id>/` and start it; returns the screen, the app's log lines and its errors |
| `app_ps` / `app_kill` | list running apps with their VM pool use / stop one |
| `screenshot` | the screen as an image; with `x y w h out` it also cuts that rectangle out to a file (the store picture `apps/<id>/<id>.png`) |
| `input` | clicks, keys and text: `click 80 90 sleep 300 text "hi" key enter` |
| `log` | the runtime's log (an app's `puts` and its exceptions land here) |
| `validate` | `rake validate`'s checks for one app |
| `device_add` / `device_list` | register your board (name and address; pairs a release build) |
| `device_push` | send `apps/<id>/` to the board's `/app/usr/<id>/` (only what changed, checked on the board) |
| `device_run` | launch / ps / info / kill / remove on the board; ps gives each app's VM pool (used / peak / total) and free stack, info the board's memory, storage and versions |
| `device_screenshot` / `device_input` | the board's screen; clicks and keys on it |

The same is there for you on the command line:

```
ruby tools/fmrb_dev.rb up
ruby tools/fmrb_dev.rb up --screen 320x240   # Retro's size (640x360: a P4-Nano's); restarts at that size
ruby tools/fmrb_dev.rb run hello_store
ruby tools/fmrb_dev.rb shot            # .work/screen.png
ruby tools/fmrb_dev.rb input click 100 110
ruby tools/fmrb_dev.rb log 40
ruby tools/fmrb_dev.rb crop 50 50 200 120 apps/dice/dice.png   # a window out of .work/screen.png
ruby tools/fmrb_dev.rb down
```

`ruby tools/mcp_smoke.rb` runs the MCP server through all of its tools once.

### Your board (Wi-Fi)

A Modern board (Tab5, P4-Nano) on the same network can run the app too:
ask *"Run it on my board"*. Claude asks for the board's address (shown in
Config on the board) and registers it with `device_add`. A development
firmware answers anyone; a release firmware answers a paired PC only: open
Config > Remote control > Pair a PC on the board and give Claude the
six-digit number it shows, once. Then `device_push` and `device_run`.

```
ruby tools/fmrb_dev.rb device add myboard <address> [<pair number>]
ruby tools/fmrb_dev.rb device push hello_store
ruby tools/fmrb_dev.rb device run hello_store
ruby tools/fmrb_dev.rb device shot           # .work/device_screen.jpg
ruby tools/fmrb_dev.rb device record 30      # 30 s of video, .work/device.mp4
ruby tools/fmrb_dev.rb device ps             # each app's pool (used/peak/total KB) and free stack
ruby tools/fmrb_dev.rb device info           # memory, storage, versions, apps of the slots
ruby tools/fmrb_dev.rb device kill hello_store
```

The board's name, address and token are kept on your PC in
`~/.config/fmrb/` (`devices.json`, `remote_tokens.json`; `FMRB_CONFIG_DIR`
moves them), never in the checkout.

`device record SECONDS [OUT.mp4]` records the board's screen while you play
(Ctrl-C ends it early). It needs `ffmpeg` on the PC, has no sound, and shows
about 15 pictures a second, the most the board sends as it is set
(`fps_cap` in its `system_conf.toml`). A game slows a little meanwhile; with
`--mjpeg`, for a board that does not send H.264, it slows more.

`device ps` and `device info` read the numbers the board's serial log prints
every ten seconds, over Wi-Fi, so an app can be judged on the board without a
USB cable. A firmware from before these numbers lists pid, name and state
only; the other columns stay empty and `device info` says the board does not
have it. The family-mruby repository's
remote-control tools use the same token file, so a PC paired by either is
paired for both. `rake device_test` tests these tools against a fake board.

`device push` does not overwrite an app the board got from the App Store:
it says so and sends nothing, unless you add `--overwrite` (MCP:
`overwrite: true`), which replaces the store's copy with your checkout's.
An app it sent itself is updated without the flag; it knows them by a
small `.fmrb_dev_push` file it leaves in `/app/usr/<id>/` (the launcher
ignores it, and the store removes it with the folder). `device remove`
follows the same rule: it keeps a store-installed copy unless you add
`--force` (MCP: `force: true`).

### Publishing

When the app is ready, ask Claude for a pull request: it commits the app on
a branch with the regenerated registry, drafts the pull request and shows it
to you, and sends it only when you say so (with `gh`, or by pushing to your
fork and opening it on GitHub).

### Where things are

- `.work/` (not in git): the downloaded `.deb`, the runtime's sockets
  (`.work/run`), its `/home`, `/etc` and `/app/usr` (`.work/user`), and the
  release's API type signatures (`.work/sig`, RBS from fmruby-core at the
  release's tag; `rake sig` fetches them again). It survives
  `runtime_down`; delete it to start from a fresh machine.
- `tools/rpg_editor/` (being made): an editor for the RPGs on the engine
  `apps/rd_engine` (`apps/rpg_demo` is one) in the browser, over a small Ruby
  server (standard library and chunky_png only):
  `ruby tools/rpg_editor/server.rb apps/<id> [--port 8750]`, then open
  `http://localhost:8750/`. It reads and writes the game's own source files;
  `rake rpg_editor` checks that saving every map unchanged leaves no diff.
  The same editor also runs in the browser on PicoRuby (fmruby-web): on this
  PC, `rake serve EDITOR_DIR=<this checkout>` in fmruby-web, then open
  `http://localhost:8791/` in Chromium and pick the game's folder (the way
  to use it now; server.rb stays as the reference the tests compare with).
  `rake rpg_editor:web` runs the editor's checks there. See
  `tools/rpg_editor/doc/browser.md`.
  `ruby tools/rpg_editor/new_game.rb <id> "Title"` (or the page's new-game
  button) makes `apps/<id>`, a small game on `rd_engine` to start from; what
  a game may count on from the engine is `apps/rd_engine/doc/contract.md`.
- `.env` (not in git), optional settings:
  `FMRB_APPS_PORT` (the debug server's port on 127.0.0.1, default 15565),
  `FMRB_APPS_CONTAINER` (default `fmrb-apps-runtime`; give a second checkout
  its own name and port), `FMRB_KEYBOARD` (`us` or `jp`), `FMRB_LANGUAGE`
  (`en` or `ja`), `FMRB_ARCH` (`amd64` or `arm64`). The keyboard and the
  language apply to a fresh `.work/user`.
- To move to a newer release, change the three lines of `runtime/release.env`
  and run `runtime_up` (it builds the new image and fetches the new
  signatures by itself).
- To try a Family mruby that is not released yet, build its `.deb` from
  source (`rake native:deb` in fmruby-core, into `native/build-deb/`) and
  put its path in `.env` as `FMRB_DEB=/path/to/family-mruby_..._amd64.deb`.
  `runtime_up` with `rebuild: true` (or `fmrb_dev.rb up --rebuild`) builds
  an image from it, tagged `local-<checksum>`; the signatures stay those of
  `runtime/release.env`. Delete the line to go back to the release.

## What an app looks like

One directory under `apps/`, named after the app's id:

```
apps/paint_pad/
├─ paint_pad.app.toml   the manifest (required -- see "Why a sidecar")
├─ paint_pad.app.rb     the app itself
└─ paint_pad.png        a picture of the app
```

The manifest is the same `.app.toml` the device reads, plus the keys the store
needs. The device looks its keys up by name, so the store's extra keys are
ignored there.

```toml
# What the device reads
app_screen_name = "Paint Pad"
app_screen_name_ja = "おえかき"
default_window_mode = "window"
default_window_width = 260
default_window_height = 170

# What the store reads
app_id = "paint_pad"                 # must match the directory name
app_version = "1.0.0"
app_author = "your name"
app_description = "Draw with the mouse"
app_description_ja = "マウスで描く"
app_category = "tool"                # the launcher tab it goes under (see "Category")
app_env = ["retro", "modern", "web"] # where you have actually run it (a note, see "Category")
app_min_width = 320                  # optional
app_min_height = 240
app_license = "MIT"                  # optional, SPDX
app_source = "https://..."           # optional
app_requires = ["area512_runner"]    # optional, apps installed with this one
app_gems = ["sinatra"]               # optional, Ruby gems installed with it (see "Ruby gems")
app_min_os = "3.3.0"                 # optional, the oldest firmware it runs on
app_files = ["data.txt", "assets/"] # optional, more files to install (see "More files")
stage = "dev"                        # optional, still being made (see "Apps still being made")
```

The app itself only defines a class. Once the file has been read, the firmware
makes the one `FmrbApp` subclass in it and starts it, so there is no
`MyApp.new.start` at the end (with two subclasses in one file, name the one
to start with `class = "MyApp"` in the manifest). Coordinates are relative to
the area inside the window's frame, and the frame is the firmware's to draw:

```ruby
class HelloApp < FmrbApp
  def on_create
    @n = 0
    draw_screen
  end

  def draw_screen
    clear_user_area                      # the theme's paper colour
    @gfx.draw_text(6, 6, "clicks: #{@n}", theme_fg)
    @gfx.present
  end

  def on_event(ev)                       # moving and closing are already done
    return unless ev[:type] == :mouse_up && ev[:button] == 1
    @n += 1
    draw_screen
  end

  def on_update
    100                                  # ms until the next call
  end
end
```

`apps/hello_store`, `apps/paint_pad` and `apps/wide_only` are complete
examples of this shape.

### More files

The store installs the manifest and the script. Anything else the app reads
-- pictures, data, more Ruby to `require` -- goes in `app_files`, and lands
beside the script in the app's directory, where the app reads it (see
"Where an app is installed" for how it finds that directory).

```toml
app_files = ["data.txt", "assets/"]
app_min_os = "3.4.0"
```

A name that ends in `/` is a directory: every file under it is installed,
the directories below it too, in name order (names that start with a dot are
left out). `rake registry` writes the files out one by one, so the list the
store reads names each of them.

A file in a directory needs Family mruby 3.4.0 or later on the device: an
older store can only write files straight into the app's directory. So an
app with one says `app_min_os = "3.4.0"` (or later), and `rake validate`
stops it otherwise; a store on an older firmware then lists it, marked with
the version it needs, and does not install it.

The store writes each file as it arrives into a hidden directory beside the
app's, and puts it in place only once every file is there and the whole app
matches the list's digest, so a large app needs no more memory than its
largest file, and an install that fails leaves the app that was there as it
was. Removing an app removes its directory with everything in it.

### Where an app is installed

A store puts an app in one of two places: the SD card,
`/mnt/sd/app/usr/<app_id>/`, when a card is in, or the board's own storage,
`/app/usr/<app_id>/`. The person installing can pick the board's storage
(the "To SD" / "To int." button), an update goes where the app already is,
and the launcher lists both (an app in both places is the one in
`/app/usr`). Stores on firmware 3.6.0 and older always use `/app/usr`.

So an app does not name its directory. It asks the firmware:

```ruby
# this app's own directory (no "/" at the end)
DIR = FmrbApp.respond_to?(:app_dir) ? FmrbApp.app_dir : "/app/usr/my_game"
require "#{DIR}/stage"

# another installed app's directory, nil when it is in neither place
engine = (FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("rd_engine")) || "/app/usr/rd_engine"
require "#{engine}/rd_engine"
```

`FmrbApp.app_dir` and `FmrbApp.app_dir_of(id)` come with the firmware after
3.6.0; the `respond_to?` and the `/app/usr` after it keep the app working on
an older one, where every app is in `/app/usr`. An icon is written as before,
`icon = "app/usr/<app_id>/<file>"`: the launcher finds it where the app is.

`rake registry` marks an app `sd_ok` (in `registry.json`, and as `1` in the
last field of its `A` line in `registry.tsv`) when no `.rb` or `.toml` it
installs names `/app/usr` outside a comment, except on a line that asks
`respond_to?(:app_dir)` or `respond_to?(:app_dir_of)` first, as above. A
store installs an app without the mark in the board's own storage even when
a card is in, and says why before it does: the app would not find its own
files on the card.

The gems an app uses (see "Ruby gems an app uses") go where the app goes.

### Why a sidecar

The device does let a `.rb` carry its keys in a fenced `#---fmrb` comment at
the top, and that is fine for a script you launch yourself from the editor or
the shell. **It is not enough for an app someone installs.**

The installed `<app_id>.app.toml` is the store's record of the install: the
store on the device reads `app_version` from it to tell whether an app is
installed and whether the list has a newer one, and removing an app is
removing that directory. An app whose keys live only in a fence would install
and then look as if it never had.

So `<app_id>.app.toml` is required here, and `rake validate` says so. It also
complains if you leave a fence in the `.rb` as well: the sidecar wins, and two
copies of the same keys drift apart without anyone noticing.

### Picture

Commit one PNG that shows what your app is: `<app_id>.png`. A capture of your
app's window, or of the whole screen, is the obvious choice, but it does not
have to be one -- drawn artwork or a title card is just as good.

The store shows no pictures in its list. When someone selects your app and
presses Space or **Pictures**, the store fetches your picture and shows it
over its window, at its own size, or shrunk to fit when the window is
smaller. Retro's store shows no pictures at all.

Up to four pictures, shown in order and turned with the left and right keys:

```toml
app_images = ["paint_pad.png", "paint_pad_menu.png"]
```

Leave `app_images` out and the store shows `app_image` (one file name), or
`<app_id>.png` when neither is written. `app_images` wins when both are there.

Each picture is a PNG of at most **640x480 pixels and 65,536 bytes**, which
takes a capture of any Modern screen (426x240, 640x360, 480x480). `rake
validate` stops one that is larger. `app_image_full_size`, which older
manifests may still carry, is read and ignored.

### Stack

`task_stack_kb` raises the app's C stack above the default 16 KB. **Leave it
out unless something actually overflows.** That stack is internal RAM, which
is the scarcest thing on a board: with WiFi and BLE both up, a NARYA v4
refused to start a 32 KB app at all -- *largest internal block 31744 < 40960
needed* -- while the same app runs fine on the default. An app that asks for
more than it needs is an app that will not start on a busy machine.

### Memory

Leave it out unless you know you need it. An app that fits Retro's 500 KB pool
fits everywhere else, and that is nearly every app.

```toml
required_heap_kb_esp32 = 700    # Retro / Modern
required_heap_kb_linux = 1400   # the Linux simulator and the browser
```

### Dependencies and the firmware version

`app_requires` names other apps in this repository that yours needs installed
beside it -- the AREA512 games need `area512_runner`, which holds the layer
they run on. When someone installs your app, the store installs those first
if they are not there yet, and says so on the app's details beforehand.
Removing your app leaves them where they are; removing one of them asks first
when an installed app still uses it. `rake validate` checks that each id is
an app here, that the list does not go round in a loop, and that each one
runs everywhere your `app_env` says yours does.

When your app needs a newer version of a dependency than the one a board may
already have, say the oldest one it works with in `app_requires_min`, an
inline table from the dependency's id to a version:

```toml
app_requires = ["rd_engine"]
app_requires_min = { rd_engine = "1.2.0" }
```

Only the ids you write there have a lowest version; the others are installed
by name as before. When the installed copy is older, the store updates it
before it installs your app, and the details say so ("also updates RD Engine
to 1.2.0"); if the version in this repository is itself older, the store
will not install your app. `rake validate` checks that each id is also in
`app_requires`, that each version is `<n>.<n>.<n>`, and that the dependency
here is at least that version. Updating a dependency updates it for every
app that uses it, so a dependency's newer version has to keep working for
the apps written against its older ones.

`app_min_os` is the oldest Family mruby your app runs on, for an app that
needs something the firmware only gained in that version. A store on an older
firmware still lists the app, marked with the version it needs, and will not
install it.

These keys are ignored by a store older than them: it installs the app
alone, on any firmware, and a store older than `app_requires_min` leaves an
older installed dependency as it is. An app that needs a lowest version
should therefore also say `app_min_os` with the first firmware whose store
knows `app_requires_min`, so that an older store does not install it. And
an app that depends on another should say something understandable when that
other one is missing -- the AREA512 games catch the `LoadError` of their
`require` and raise a sentence naming the app to install.

### Category and where it ran

`app_category` picks the launcher tab the app goes under once installed (it
also shows under Store, with everything the store put on the board):

| app_category | launcher tab |
|---|---|
| `game` | Games |
| `tool` | Tools |
| `development` | Develop |
| `media` | Media |
| `iot` | Devices |
| `language` | Langs |
| `demo` (`education` too) | Demos |
| `presentation`, `robotics`, `other` | All only |
| `stamp` | not in the launcher (stamp packs, see below) |

These tabs come with Family mruby 3.5.3. On 3.5.2 and older the launcher
shows an installed app under Store (and All) only, whatever its category.

`app_env` says where you have actually run the app: `retro`, `modern`,
`web`. It is a note, not a gate. A store on a machine the list leaves out
still installs the app and marks its line "not checked on <machine>", so an
app you have only run in the runtime (`modern`) can be tried on a Retro
board or in the browser straight away. List only what you have run.

### Apps still being made

`stage = "dev"` keeps an app in the list but out of sight: a store shows it
only when its user has turned on "Show apps in development" (Config, System
page), and marks its line `[dev]`. Everything else is as for any app -- `rake
validate` checks it, the registry carries it, and it installs the usual way --
so an app can be tried on boards and in the browser before it is offered to
everyone. To offer it, delete the line. An app once installed shows under
"Installed" whatever the setting.

This hides the app from the list, nothing more: the repository is public. A
store on a firmware older than the key shows the app like any other.

## Stamp packs

A stamp pack is pictures for the chat app, and no program. The chat app on
Modern and in the browser offers the pictures of every installed pack as
stamps, a tab per pack. Stamps are not part of the firmware image; this is
where they come from.

```
apps/stamps_basic/
├─ stamps_basic.app.toml   the manifest, with stamp_pack = true
├─ stamps_basic.png        the picture the store shows (not a stamp)
├─ 01_smile.png            the stamps, in the order of their names
├─ 02_laugh.png
└─ ...
```

```toml
app_screen_name = "Basic"            # the tab's name in the chat
app_screen_name_ja = "きほん"
stamp_pack = true

app_id = "stamps_basic"
app_version = "1.0.0"
app_author = "your name"
app_description = "15 stamps for the chat: faces, heart, star, OK and more"
app_category = "stamp"
app_env = ["modern", "web"]          # the chat does not run on Retro
app_license = "MIT"
```

Every `*.png` in the directory but `<app_id>.png` is a stamp, and goes to the
device with the manifest. There is no script: with none, the launcher does not
list the pack as an app. `rake validate` holds each stamp to what the chat
accepts:

- **48x48 at most and 8 KB at most.** 32x32 is a good size: the chat shows a
  stamp in a 32 px square, doubling 16x16 and leaving 24 and 32 as they are.
- **A PNG the device decodes**: 8-bit RGB or RGBA, or a palette (1 to 8
  bits), not interlaced.
- **Names of `[a-z0-9_]` ending in `.png`**, which keeps them inside the
  file-name length of the board's file system. A number in front (`01_`,
  `02_`) sets the order.

**Transparency.** The screen has 256 colours (RGB332) and one of them, `0x01`
-- RGB(0, 0, 85) -- is drawn as see-through. A pixel whose alpha is below 128
reads as that colour, and so does a palette entry that `tRNS` makes
transparent. Draw with a transparent background and keep in mind that a
colour is cut to its top 3-3-2 bits on the device, so pick colours that
survive it.

The pictures of `stamps_basic` were drawn for this repository and are under
its licence (below), like everything else in `apps/`.

## Submitting

```
rake            # selftest + validate + registry, exactly what CI runs
```

`registry.json` and `registry.tsv` are generated. Run
`rake registry` and commit the result along with your app -- CI regenerates
them and fails if what you committed is not what the tools produce.

The two registries hold the same list. The store on a device reads the `.tsv`:
picoruby's JSON parser needed **7.6 seconds** for the 2.8 KB JSON on an
ESP32-P4, and splitting lines costs nothing. The `.json` is there for people
and for tools. Both come out of your `.app.toml` in the same pass, so they
cannot disagree -- and that is why a tab or a newline in a field is rejected.

## Apps that come from the firmware

Some apps here used to be in the firmware's image and still are in the
browser build and the simulator: the firmware repository
([fmruby-core](https://github.com/family-mruby/fmruby-core), `flash/app`)
keeps their original. **Fix them there**, then copy them over:

```
FMRB_CORE=/path/to/fmruby-core rake from_core:check   # what differs; changes nothing
FMRB_CORE=/path/to/fmruby-core rake from_core         # rewrite apps/<id>/
rake registry                                          # the lists
```

(`ruby tools/from_core.rb [--check] [--core DIR] [id ...]` does the same for
some apps only.) The table at the top of `tools/from_core.rb` lists them and
says, for each, where it lives in the firmware's tree and which shared files
(MIDI songs, sprites, voices) it takes along. The copy renames the main script
and its `.app.toml` to the app's id, turns every firmware path of these apps
into `/app/usr/<id>/`, renames a launcher icon to `<id>_icon.icon` (the store
uses `<id>.png` for its picture) and moves a `#---fmrb` block of a script into
its `.app.toml`.

What only the store has stays as it is: the `.app.toml` from the line
`# Keys the store reads.` on (bump `app_version` there), the picture, and the
files the table keeps (a README, the CREDITS of the MIDI songs). A comment
that is not ASCII stops the copy before it writes anything: fix the comment in
the firmware's tree, as this repository keeps its comments in English.

When the firmware is released, run `rake from_core:check` against the
release's tag, and copy and bump `app_version` for each app that changed.

## Ruby gems

`gems/` holds Ruby gems a Modern board (and the Linux build) installs from
this list with the shell's `gem install NAME` or the store: the real rack,
Sinatra and what they need, at the versions fmruby-web pins (its
`web/gems.json`, each `.gem` checked by its sha256 and its licence read).
One directory a gem, `gems/NAME-VERSION/`:

- `gem.json`: name, version, the `.gem`'s sha256, licences and their files,
  the gems it needs, the `.rb` files under `lib/` (`lib_files`), and
  `mrb_root`, the directory on the board the `.mrb` were compiled for
  (`/mnt/sd/lib/ruby/gems`, the SD card).
- `lib/`: the gem's `lib/` as it is; the licence files beside it.
- `mrb/RRRR/lib/`: the same files compiled to bytecode, one set for each
  bytecode version (`RRRR`, the four digits after `RITE` at the head of a
  `.mrb`, `0400` now). A board takes the set of its own version into `lib/`
  (require loads it instead of compiling the `.rb`); a board with no set of
  its version, or installing to its own storage, gets the `.rb` only.

`rake registry` lists them in `registry.json` (`"gems"`) and as G and H
lines after the apps in `registry.tsv` (every file with its sha256; a store
from before gems skips those lines). `rake validate` checks their shape: a
`gem.json` naming the directory, the licence files there, every `.rb` of
`lib/` in `lib_files`, and each `.mrb` under the set of the version it says.

To make them again (a new version pinned in fmruby-web, or a firmware with a
new bytecode version), from an fmruby-core checkout with fmruby-web beside
it and its simulation or firmware built (that makes the `mrbc`; docker
compiles each file under the path the board sees):

```
ruby tools/fmrb_sd_gems.rb catalog /path/to/family-mruby-apps --mrb --no-tsv
rake registry      # here, then commit gems/ and the two lists
```

A gem whose `.gem` is unchanged keeps its directory, and a new bytecode
version adds its set beside the others. Remove a gem's directory first to
make it from nothing.

### Ruby gems an app uses

An app that requires gems from `gems/` (a Web app on Sinatra) names them in
its `.app.toml`:

```toml
app_gems = ["sinatra"]
```

Name only the gems the app itself requires: what they need comes from the
gems' own `gem.json` (`sinatra` brings rack, mustermann and the rest). When
someone installs or updates the app, the store first installs the gems that
are missing, and what they need, to the SD card when one is in (else to the
board's own storage when it has room). It asks before it does, naming the
gems and their sizes, and a gem that is already there is not fetched again.
The gems go where the app goes: an app put in the board's own storage gets
its gems there too (a copy only on the SD card does not count for it), and
when that storage has no room for them the store says so and installs
nothing.
When a gem cannot go in (no room, the network), the app is not installed
either, and the store says why. Removing the app leaves the gems: other apps
may use them (the store's Installed face and the shell's `gem remove` take
them out). `rake validate` checks that each name is a gem in `gems/`.

Gems load on Modern boards and the Linux build only, so such an app says
`app_env = ["modern"]`; a store on another machine will not install it. A
store older than `app_gems` installs the app alone: the Web app then says,
when its require fails, which gem to install (`gem install NAME` in the
shell). An app whose gems are on an SD card that is not in says so when it
starts.

## Licence

MIT, for this repository and everything in `apps/`. The gems in `gems/` are
other people's, each under its own licence: `gem.json` names it and its
text is in the gem's directory. **Opening a pull request
here means publishing your app under the MIT licence.** If you would rather
use a different one, say so in the pull request -- put the SPDX identifier in
`app_license` and the full text next to your app.

The firmware is GPL-3.0, and that does not extend to apps: they are scripts it
reads and interprets at run time, not part of it.
