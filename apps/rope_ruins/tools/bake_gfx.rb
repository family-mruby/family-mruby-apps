#!/usr/bin/env ruby
# frozen_string_literal: true

# Rope and Ruins: makes the pictures the game reads (data/gfx/*.png) and the
# table that says what is where (lib/rr_art.rb) from the originals in art/
# (their sources: art/CREDITS.md) and the drawings in this file. Runs on the
# PC, needs chunky_png:  ruby apps/rope_ruins/tools/bake_gfx.rb
#
# Colours become the screen's (RGB332), rounded to the nearest. A see-through
# pixel stays see-through in the file; the firmware reads it as RGB332 0x01.

require "chunky_png"

APP = File.expand_path("..", __dir__)
ART = "#{APP}/art/sunny"
OUT = "#{APP}/data/gfx"
C = ChunkyPNG::Color

class ChunkyPNG::Image
  alias compose_whole! compose!
  # compose! that cuts what falls outside
  def put(i, x, y)
    sx = [0, -x].max
    sy = [0, -y].max
    w = [i.width - sx, width - x - sx].min
    h = [i.height - sy, height - y - sy].min
    compose_whole!(i.crop(sx, sy, w, h), x + sx, y + sy) if w.positive? && h.positive?
    self
  end
end

INK = { "k" => 0x332c3fff, "h" => 0xf0e0b0ff, "H" => 0xc8a878ff, "r" => 0xe03838ff, "R" => 0xa02840ff, "b" => 0x8a5038ff,
        "f" => 0xb84430ff, "y" => 0xf0b040ff, "Y" => 0xffe070ff, "g" => 0x7c7888ff, "w" => 0xf4f4f4ff,
        "o" => 0xc07818ff, "W" => 0xffe8ffff, "L" => 0xf090f0ff, "M" => 0xd050d0ff, "D" => 0x8c2c98ff, "." => 0 }.freeze

def png(f) = ChunkyPNG::Image.from_file(f)
def blank(w, h) = ChunkyPNG::Image.new(w, h, 0)

def drawing(rows)
  i = blank(rows.map(&:size).max, rows.size)
  rows.each_with_index { |r, y| r.each_char.with_index { |c, x| i[x, y] = INK.fetch(c) } }
  i
end

def save(name, image, tint = nil)
  image.pixels.map! do |c|
    next 0 if C.a(c) < 128
    r, g, b = C.r(c), C.g(c), C.b(c)
    r, g, b = tint.(r, g, b) if tint
    r = (r.clamp(0, 255) * 7 / 255.0).round
    g = (g.clamp(0, 255) * 7 / 255.0).round
    b = (b.clamp(0, 255) * 3 / 255.0).round
    b = 0 if r.zero? && g.zero? && b == 1          # 0x01 is the see-through colour
    C.rgb(r * 255 / 7, g * 255 / 7, b * 255 / 3)
  end
  image.save("#{OUT}/#{name}.png", color_mode: ChunkyPNG::COLOR_INDEXED, bit_depth: 8)
  puts "#{name}.png #{image.width}x#{image.height} #{File.size("#{OUT}/#{name}.png")} bytes"
end

# --- the fox ---------------------------------------------------------------

HAT = drawing(%w[
  ....kkkkkkk....
  ...khhhhhhhk...
  ..khhhhhhhhHk..
  ..kbbbbbbbbbk..
  .khhhhhhhhhHHk.
  ..kkkkkkkkkkk..])
SCARF = drawing(%w[
  ..krrrrrrk
  krrrRRrrk.
  krk.kkkk..])

# name, sheet, cell, the ears' left and right end and top; scarf or not
FRAMES = [
  [:idle, "idle", 0, 10, 23, 10, true], [:idle, "idle", 1, 10, 23, 11, true],
  [:idle, "idle", 2, 10, 23, 12, true], [:idle, "idle", 3, 10, 23, 11, true],
  [:run, "run", 0, 10, 23, 10, true], [:run, "run", 1, 9, 24, 9, true], [:run, "run", 2, 10, 23, 10, true],
  [:run, "run", 3, 12, 22, 10, true], [:run, "run", 4, 11, 22, 9, true], [:run, "run", 5, 11, 22, 10, true],
  [:up, "jump", 0, 11, 22, 9, true], [:down, "jump", 1, 12, 22, 7, true],
  [:swing, "jump", 1, 12, 22, 7, true], [:whip, "idle", 0, 10, 23, 10, true],
  [:hurt, "hurt", 0, 11, 21, 7, false], [:glad, "victory", 0, 10, 20, 8, false]
].freeze
CELL_W = 34
CELL_H = 32

def line(i, x0, y0, x1, y1, thick, color)
  n = [(x1 - x0).abs, (y1 - y0).abs].max
  (0..n).each do |k|
    x = x0 + (x1 - x0) * k / n
    y = y0 + (y1 - y0) * k / n
    thick.times { |a| thick.times { |b| i[x + a, y + b] = color if i.include_xy?(x + a, y + b) } }
  end
end

def fox(kind, sheet, cell, left, right, top, scarf)
  o = blank(CELL_W, CELL_H).put(png("#{ART}/fox/#{sheet}.png").crop(cell * 33, 0, 33, 32), 0, 0)
  o.put(SCARF, left - 2, top + 10) if scarf
  o.put(HAT, (left + right) / 2 - 6, top - 3)
  case kind
  when :swing                    # an arm up, the paw round the rope
    line(o, 22, 17, 25, 4, 4, INK["k"])
    line(o, 23, 17, 26, 6, 2, INK["f"])
    o.put(drawing(%w[.kkk. kkkkk kkkkk .kkk.]), 24, 1)
  when :whip                     # an arm out ahead
    line(o, 21, 21, 28, 20, 4, INK["k"])
    line(o, 21, 22, 28, 21, 2, INK["f"])
    o.put(drawing(%w[.kkk. kkkkk kkkkk .kkk.]), 28, 19)
  end
  o
end

hero = blank(CELL_W * FRAMES.size, CELL_H * 2)       # facing right, then left
FRAMES.each_with_index do |f, i|
  p = fox(*f)
  hero.put(p, i * CELL_W, 0)
  hero.put(p.mirror, i * CELL_W, CELL_H)
end
save("hero", hero)

# --- the squares of the map -------------------------------------------------
# 0 nothing; 1-16 earth and 17-32 carved stone, by which sides are open
# (1 up, 2 right, 4 down, 8 left); then floors, spikes, the hook; then the
# things that stand about, cut into squares.

SHEET = png("#{ART}/tileset.png")
def square(x, y) = SHEET.crop(x, y, 16, 16)
def prop(name) = png("#{ART}/props/#{name}.png")

# A square for each set of open sides, from a 3x3 block whose pieces are 32
# dots apart, a quarter at a time.
def edges(x0, y0)
  Array.new(16) do |m|
    o = blank(16, 16)
    [[0, 0, 8, 1], [8, 0, 2, 1], [0, 8, 8, 4], [8, 8, 2, 4]].each do |qx, qy, side, level|
      col = m & side == 0 ? 1 : (side == 8 ? 0 : 2)
      row = m & level == 0 ? 1 : (level == 1 ? 0 : 2)
      o.put(square(x0 + col * 32, y0 + row * 32).crop(qx, qy, 8, 8), qx, qy)
    end
    o
  end
end

tiles = [blank(16, 16)] + edges(16, 16) + edges(240, 112)
names = { EARTH: 1, STONE: 17 }
add = lambda do |name, image|
  names[name] = tiles.size
  tiles << image
end
add.(:PEBBLE, square(80, 112))
add.(:PEBBLE2, square(112, 112))
long = prop("platform-long")
add.(:FLOOR, long.crop(0, 0, 16, 16))
add.(:FLOOR2, long.crop(16, 0, 16, 16))
crumble = prop("small-platform")
crumble.pixels.map! { |c| C.a(c) < 128 ? c : C.rgb([C.r(c) + 40, 255].min, [C.g(c) + 44, 255].min, [C.b(c) + 40, 255].min) }
[[4, 1, 6, 4], [11, 2, 9, 5]].each { |l| line(crumble, *l, 1, INK["k"]) }
add.(:CRUMBLE, crumble)
cracked = crumble.dup
[[3, 1, 6, 5], [6, 5, 5, 8], [10, 1, 9, 6], [9, 6, 12, 8], [1, 3, 4, 7], [13, 1, 14, 6]].each { |l| line(cracked, *l, 1, INK["k"]) }
add.(:CRACKED, cracked)
add.(:SPIKES, blank(16, 16).put(prop("spikes"), 0, 6))
add.(:HOOK, blank(16, 16).put(square(16, 320), 0, -5).put(drawing(%w[
  ..kkkk..
  .kYYyyk.
  kYykkyyk
  kyk..kyk
  kyk..kyk
  kyykkyyk
  .kyyyyk.
  ..kkkk..]), 4, 7))
flag = blank(16, 32)
line(flag, 3, 1, 3, 31, 3, INK["k"])
line(flag, 4, 2, 4, 31, 1, INK["H"])
flag.put(drawing(%w[
  kkkkkkkkk.
  rrrrrrrrrk
  rrrwwrrrk.
  rrwwwrrk..
  rrrwwrrrk.
  RRRRRRRRRk
  kkkkkkkkk.]), 6, 3)
flag_off = flag.dup
flag_off.pixels.map! { |c| { INK["r"] => INK["g"], INK["R"] => INK["g"], INK["w"] => INK["g"] }.fetch(c, c) }

# character in the stage's file => picture; it stands on its square's bottom,
# growing right and up
STAND = {
  "F" => flag, "G" => prop("door"), "T" => prop("tree"), "P" => prop("palm"), "p" => prop("pine"), "b" => prop("bush"),
  "r" => prop("rock"), "s" => prop("skulls"), "m" => prop("shrooms"), "i" => prop("sign"), "K" => prop("face-block"),
  "k" => prop("block-big"), "c" => prop("crate"), "C" => prop("big-crate")
}.freeze

stand = {}
cut = lambda do |image|
  w = (image.width + 15) / 16
  h = (image.height + 15) / 16
  whole = blank(w * 16, h * 16).put(image, (w * 16 - image.width) / 2, h * 16 - image.height)
  first = tiles.size
  h.times { |y| w.times { |x| tiles << whole.crop(x * 16, y * 16, 16, 16) } }
  [first, w, h]
end
STAND.each { |c, i| stand[c] = cut.(i) }
names[:FLAG_OFF] = cut.(flag_off)[0]
abort "#{tiles.size} squares; a byte holds 255" if tiles.size > 255

sheet = blank(512, (tiles.size + 31) / 32 * 16)
tiles.each_with_index { |t, i| sheet.put(t, i % 32 * 16, i / 32 * 16) }
save("tiles", sheet)

# --- the scenery, once for each stage's light --------------------------------

MID_TOP = 86                 # nothing but sky above: not laid over the screen
LIGHT = { "day" => nil }.freeze
LIGHT.each do |name, tint|
  save("far_#{name}", png("#{ART}/back.png"), tint)                          # 384 wide, meets itself
  mid = blank(528, 240 - MID_TOP)                    # stands on the bottom of the screen
  3.times { |i| mid.put(png("#{ART}/middle.png"), i * 176, [86, 104, 95][i] - MID_TOP) }
  save("mid_#{name}", mid, tint)
end

# --- the creatures and the puff they go up in ---------------------------------
# 40x42 a picture, standing on the bottom; facing left, below facing right.

def cells(file, w, n) = Array.new(n) { |i| s = png("#{ART}/#{file}.png"); s.crop(i * w, 0, w, s.height) }
THING_W = 40
THING_H = 42
kinds = { FROG: cells("foes/frog-idle", 35, 4), FROG_HOP: cells("foes/frog-jump", 35, 3).drop(1),
          RUNNER: cells("foes/opossum", 36, 6), EAGLE: cells("foes/eagle", 40, 4), PUFF: cells("fx/puff", 40, 6) }
things = blank(THING_W * kinds.sum { |_, c| c.size }, THING_H * 2)
thing_at = {}
at = 0
kinds.each do |k, list|
  thing_at[k] = at
  list.each do |c|
    p = blank(THING_W, THING_H).put(c, (THING_W - c.width) / 2, THING_H - c.height)
    things.put(p, at * THING_W, 0)
    things.put(p.mirror, at * THING_W, THING_H)
    at += 1
  end
end
save("things", things)

# --- what can be taken, and the marks at the top of the screen; 32x32 each -----

COINS = [
  %w[...kkkkkk... .kkYYYYYYkk. .kYYyyyyyYok kYYyyyyyyyok kYyyykkyyyok kYyyyYkyyyok kYyyyYkyyyok kYyyyYkyyyok kYYyyyyyyyok .kYyyyyyyok. .kkooooookk. ...kkkkkk...],
  %w[..kkkk.. .kYYYyk. kYYyyyok kYyyyyok kYykyyok kYykyyok kYykyyok kYykyyok kYyyyyok kYyyyyok .kyyyok. ..kkkk..],
  %w[.kk. kYok kYok kYok kYok kYok kYok kYok kYok kYok kYok .kk.]
].map { |r| drawing(r) }
JEWEL = %w[
  ...kkkkkkkkkkkkkk... ..kLLLMMWWWWMMLLLk.. .kLLLMMWWWWWWMMLLLk. kMMMMMMMMMMMMMMMMMMk kDDMMMLLLLLLLLMMMDDk
  .kDDMMLLLLLLLLMMDDk. ..kDDMMLLLLLLMMDDk.. ...kDDMLLLLLLMDDk... ....kDDMLLLLMDDk.... .....kDMLLLLMDk.....
  ......kDMLLMDk...... .......kDLLDk....... ........kDDk........ .........kk.........].freeze
HEART = %w[..kkk..kkk.. .krrrkkrrrk. krwwrrrrrrRk krwrrrrrrrRk krrrrrrrrrRk krrrrrrrrRRk .krrrrrrRRk. ..krrrrRRk.. ...krrRRk... ....kRRk.... .....kk.....].freeze
items = { COIN: [COINS[0], COINS[1], COINS[2], COINS[1].mirror], CHERRY: cells("fx/cherry", 21, 5),
          JEWEL: ["LMWD", "WLWM", "LMLD", "WMWD"].map { |t| drawing(JEWEL.map { |r| r.tr("LMWD", t) }) },
          GLINT: cells("fx/glint", 32, 4), HEART: [drawing(HEART)], NO_HEART: [drawing(HEART.map { |r| r.tr("rRw", "ggg") })],
          NO_JEWEL: [drawing(JEWEL.map { |r| r.tr("LMWD", "gggg") })] }
sheet = blank(32 * items.sum { |_, c| c.size }, 32)
item_at = {}
at = 0
items.each do |k, list|
  item_at[k] = at
  list.each do |c|
    sheet.put(c, at * 32 + (32 - c.width) / 2, (32 - c.height) / 2)
    at += 1
  end
end
save("items", sheet)

File.write("#{APP}/lib/rr_art.rb", <<~RUBY)
  # Rope and Ruins: where the pictures are in data/gfx. Made by
  # tools/bake_gfx.rb; do not edit.

  module RrArt
    # squares of tiles.png, 32 a row
  #{names.map { |n, v| "  #{n} = #{v}" }.join("\n")}
    # a character of a stage's file => first square, squares wide, squares high
    STAND = {
  #{stand.map { |c, v| "    #{c.inspect} => #{v.inspect}" }.join(",\n")}
    }
    # hero.png: #{CELL_W}x#{CELL_H} a picture, facing right, below facing left
    HERO_W = #{CELL_W}
    HERO_H = #{CELL_H}
  #{FRAMES.each_with_index.group_by { |f, _| f[0] }.map { |k, v| "  #{k.upcase} = #{v[0][1]}" }.join("\n")}
    # things.png: #{THING_W}x#{THING_H} a picture, facing left, below facing right
    THING_W = #{THING_W}
    THING_H = #{THING_H}
  #{thing_at.map { |k, v| "  #{k} = #{v}" }.join("\n")}
    # the nearer scenery begins this far down the screen
    MID_TOP = #{MID_TOP}
    # items.png: 32x32 a picture
  #{item_at.map { |k, v| "  #{k} = #{v}" }.join("\n")}
  end
RUBY
