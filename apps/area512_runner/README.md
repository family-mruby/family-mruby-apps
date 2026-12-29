# AREA512 Launcher (area512_runner)

Runs apps written for [AREA512](https://github.com/engneer-hamachan/area512)
(the PicoRuby OS of the M5Stack Cardputer, by hamachang) on Family mruby, from
their own sources. Its window says what it is, lists the AREA512 apps it finds
and starts one (Enter or a click; `r` looks again).

## Where it finds AREA512 apps

An AREA512 app is a folder with a `main.manifest`, as on AREA512's card.

- `/app/usr/<id>/`: installed from the store (area512_tour). Such an entry
  has a few-line `.app.rb` that requires the layer and is started through it.
- `/home/area512/` and, on the SD card, `/sd/area512/`, down to three levels:
  copy a folder from AREA512 as it is (the games and tools in the
  [AREA512 repository](https://github.com/engneer-hamachan/area512);
  `/sd/area512/bomb/`, or
  `/home/area512/home/game/bomb/` as on AREA512's card). Its `.mrb` files may
  stay; the `.rb` next to each is read. These are started in the host app
  (`area512_host.app.rb`, not in the launcher), which is handed the folder.
  With no SD card in, `/sd/area512/` is treated as empty.

The File Manager opens a `main.manifest` in the host app too: the first time
the launcher runs it adds `manifest = "/app/usr/area512_runner/area512_host.app.rb"`
to `/home/associations.toml`, unless that table already says something for
`manifest`. The File Manager reads the table once, so if it had already
opened a file before that, the line takes effect after a restart.

## The layer

The AREA512 apps `require "/app/usr/area512_runner/area512"`; this directory
holds that layer:

- `area512.rb`: what every AREA512 app uses (Display, BandedSprite, the keys,
  reading the app's files, Area512.run_next)
- `a512_sprite.rb`, `a512_quaternary.rb`: Sprite and QuaternarySprite
- `a512_sdfat.rb`: SD, rooted at `/home/area512`
- `a512_fs.rb`: File and Dir on AREA512's paths (`/data/x` is
  `/home/area512/data/x`)
- `a512_io.rb`: IO's class methods of AREA512's io-console
- `a512_sandbox.rb`: the Sandbox methods AREA512 adds
- `a512_keys.rb`: the parts of Widget and Dot that wait for keys (the modals,
  the dot editor)

The `a512_*.rb` files are read only when an app uses them.

Widget, WidgetList, WidgetTextView and Dot themselves are in the firmware, in C
(the picoruby-fmrb-area512 gem), so an AREA512 app needs a firmware that has
that gem (Family mruby 3.3.0 or later); an older one shows a window that says
so. One AREA512 app runs at a time: the apps share `exclusive_group = "area512"`,
so a second one is refused before its window opens.

## Where it comes from

The layer is written for Family mruby by reading AREA512's Ruby API (its `sig/`)
and its C (the widget, dot and sprite code of
`components/area512/mrbgems` and `components/area512_hal`). AREA512 is MIT
licensed, Copyright (c) 2026 hamachang; see LICENSE.
