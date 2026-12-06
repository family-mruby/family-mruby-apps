# AREA512 runner (area512_runner)

Runs apps written for [AREA512](https://github.com/engneer-hamachan/area512)
(the PicoRuby OS of the M5Stack Cardputer, by hamachang) on Family mruby, from
their own sources. Its window says what it is, lists the AREA512 apps that are
installed and starts one.

The AREA512 apps (area512_bomb, area512_solitair, ...) are separate apps that
`require "/app/usr/area512_runner/area512"`; this directory holds that layer:

- `area512.rb`: what every AREA512 app uses (Display, BandedSprite, the keys,
  reading the app's files)
- `a512_sprite.rb`, `a512_quaternary.rb`: Sprite and QuaternarySprite
- `a512_sdfat.rb`: SD, rooted at `/home/area512`
- `a512_keys.rb`: the parts of Widget and Dot that wait for keys (the modals,
  the dot editor)

Widget, WidgetList, WidgetTextView and Dot themselves are in the firmware, in C
(the picoruby-fmrb-area512 gem), so an AREA512 app needs a firmware that has
that gem (Family mruby 3.3.0 or later); an older one shows a window that says
so. One AREA512 app runs at a time.

## Where it comes from

The layer is written for Family mruby by reading AREA512's Ruby API (its `sig/`)
and its C (the widget, dot and sprite code of
`components/area512/mrbgems` and `components/area512_hal`). AREA512 is MIT
licensed, Copyright (c) 2026 hamachang; see LICENSE.
