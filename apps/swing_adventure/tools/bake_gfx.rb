#!/usr/bin/env ruby
# frozen_string_literal: true

# Swing Adventure: makes the pictures the game reads (data/gfx/*.png) and the
# table that says what is where (lib/rr_art.rb) from the originals in art/
# (their sources: art/CREDITS.md) and the drawings in this file. Runs on the
# PC, needs chunky_png:  ruby apps/swing_adventure/tools/bake_gfx.rb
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
  n = [(x1 - x0).abs, (y1 - y0).abs, 1].max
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

WATER = [0xd0ffffff, 0x38b0d8ff, 0x186890ff].freeze      # foam, light, deep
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
track = blank(16, 16)
4.times { |i| line(track, i * 4 + 1, 7, i * 4 + 1, 7, 2, INK["g"]) }
add.(:TRACK, track)
add.(:TRACK_V, track.rotate_right)
wave = [2, 1, 0, 0, 1, 2, 3, 3, 2, 1, 0, 0, 1, 2, 3, 3]
top = blank(16, 16)
16.times { |x| 16.times { |y| d = y - wave[x] - 1; top[x, y] = d.negative? ? 0 : (d.zero? ? WATER[0] : (d < 3 ? WATER[1] : WATER[2])) } }
add.(:WATER_TOP, top)
body = ChunkyPNG::Image.new(16, 16, WATER[2])
[[2, 4, 7], [10, 11, 14]].each { |x0, y, x1| line(body, x0, y, x1, y, 1, WATER[1]) }
add.(:WATER, body)
cloud = drawing(%w[
  ...www....wwww..
  .wwwwwwwwwwwwww.
  wwwwwwwwwwwwwwww
  wwwwwwwwwwwwwwww
  hwwwwwwhhwwwwwwh
  hhhhwwhhhhhwwhhh
  .hhhhhhhhhhhhhh.
  ..hh...hhhh..h..])
add.(:CLOUD, blank(16, 16).put(cloud, 0, 0))
add.(:CLOUD2, blank(16, 16).put(cloud.mirror, 0, 0))
thin = blank(16, 16).put(cloud, 0, 0)
16.times { |y| 16.times { |x| thin[x, y] = 0 if (x + y).odd? } }
add.(:CLOUD_THIN, thin)
gate = ChunkyPNG::Image.new(16, 16, INK["k"])
[1, 6, 11].each { |x| line(gate, x, 0, x, 15, 3, INK["g"]); line(gate, x, 0, x, 15, 1, INK["w"]) }
line(gate, 0, 7, 15, 7, 2, INK["o"])
add.(:GATE, gate)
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
save("tiles_day", sheet)

# The cave's squares are the same with earth, stone and wood in blue; what
# must be seen (the hook, spikes, flags, the door, a sign) keeps its colours.
CAVE = lambda do |r, g, b|
  l = (r * 3 + g * 5 + b * 2) / 10
  if g > r + 20 && g > b + 20 then [l * 45 / 100, l * 95 / 100, l * 80 / 100]          # leaves: moss
  else [l * 62 / 100 + 6, l * 82 / 100 + 14, l * 105 / 100 + 34]
  end
end
def tinted(c, tint) = C.a(c) < 128 ? c : C.rgb(*tint.(C.r(c), C.g(c), C.b(c)).map { |v| v.to_i.clamp(0, 255) })
keeps = %i[SPIKES HOOK TRACK TRACK_V WATER WATER_TOP].map { |k| names[k] } +
        %w[F G i s m].flat_map { |c| f, w, h = stand[c]; (f...f + w * h).to_a } + [names[:FLAG_OFF], names[:FLAG_OFF] + 1]
keeps += %i[CLOUD CLOUD2 CLOUD_THIN GATE].map { |k| names[k] }
# The temple's: pale stone in the evening sun, leaves gone to gold.
DUSK = lambda do |r, g, b|
  l = (r * 3 + g * 5 + b * 2) / 10
  if g > r + 20 && g > b + 20 then [l * 130 / 100 + 20, l * 85 / 100 + 20, l * 30 / 100]
  else [l * 125 / 100 + 34, l * 108 / 100 + 16, l * 82 / 100 + 50]
  end
end
{ "cave" => CAVE, "dusk" => DUSK }.each do |name, tint|
  other = blank(512, sheet.height)
  tiles.each_with_index do |t, i|
    t = t.dup
    t.pixels.map! { |c| tinted(c, tint) } unless keeps.include?(i)
    other.put(t, i % 32 * 16, i / 32 * 16)
  end
  save("tiles_#{name}", other)
end

# --- the scenery, once for each stage's light --------------------------------


# The cave's: a wall of old bricks that also meets itself up and down (384x240,
# slid both ways), with torches; before it roots and pillars.
def cave_far
  o = ChunkyPNG::Image.new(384, 240, 0x141c38ff)
  rng = Random.new(4)
  15.times { |y| 24.times { |x| o.put(square(304, 288), x * 16, y * 16) if rng.rand < 0.16 } }
  14.times { o.put(SHEET.crop(272, 256, 48, 16), rng.rand(21) * 16, rng.rand(15) * 16) }
  [40, 168, 296].each_with_index do |x, i|
    15.times { |y| o.put(square(176, 256), x, y * 16) }
    2.times { |k| o.put(SHEET.crop(176, 272, 16, 32), x, (k * 7 + i * 3) % 13 * 16) }
  end
  o.pixels.map! { |c| C.rgb(C.r(c) * 50 / 100, C.g(c) * 70 / 100 + 6, C.b(c) * 85 / 100 + 10) }
  [[104, 56], [232, 168], [350, 88]].each do |tx, ty|
    52.downto(1) do |d|
      next unless [52, 36, 20].include?(d)
      glow = { 52 => [8, 8, 2], 36 => [20, 12, 4], 20 => [36, 20, 4] }[d]
      (-d..d).each { |y| (-d..d).each { |x| next if x * x + y * y > d * d; px = (tx + x) % 384; py = (ty + y) % 240; c = o[px, py]; o[px, py] = C.rgb(*[C.r(c) + glow[0], C.g(c) + glow[1], C.b(c) + glow[2]].map { |v| [v, 255].min }) } }
    end
    flame = square(272, 320)
    16.times { |y| 16.times { |x| c = flame[x, y]; o[(tx - 8 + x) % 384, (ty - 8 + y) % 240] = c if C.r(c) > 110 } }
    line(o, tx - 2, ty + 7, tx + 1, ty + 7, 2, INK["g"])
  end
  o
end

def cave_mid
  o = blank(528, 240 - MID_TOP)
  h = o.height
  dark = 0x20405cff
  lit = 0x305c78ff
  [[30, 96], [142, 60], [250, 120], [318, 74], [430, 104]].each do |x, tall|       # broken pillars
    tall.times { |y| 26.times { |i| o[x + i, h - 1 - y] = i < 3 || (y % 18).zero? && i < 22 ? lit : dark } }
    [[-5, 0, 36, 6]].each { |a, b, w, k| k.times { |y| w.times { |i| o[(x + a + i) % 528, h - tall + b + y] = y.zero? || i < 3 ? lit : dark } } }
    26.times { |i| (i * 7 % 5 + (i % 6 == 0 ? 3 : 0)).times { |y| o[x + i, h - tall - 1 - y] = dark } }
  end
  528.times { |x| t = 26 + (Math.sin(x * Math::PI * 2 / 132) * 9 + Math.sin(x * Math::PI * 2 / 44) * 5).round; t.times { |y| o[x, h - 1 - y] = y > t - 3 ? lit : dark } }
  o
end

MID_TOP = 86                 # nothing but sky above: not laid over the screen
save("far_day", png("#{ART}/back.png"))               # 384 wide, meets itself
mid = blank(528, 240 - MID_TOP)                    # stands on the bottom of the screen
3.times { |i| mid.put(png("#{ART}/middle.png"), i * 176, [86, 104, 95][i] - MID_TOP) }
save("mid_day", mid)

def mix(a, b, t) = a.zip(b).map { |x, y| (x + (y - x) * t.clamp(0.0, 1.0)).round }

# The temple's: the day's sky as the sun goes down, over a sea of clouds.
DUSK_SKY = [[0, [88, 48, 140]], [50, [190, 72, 120]], [90, [250, 128, 80]], [112, [255, 200, 96]]].freeze
def dusk_far
  o = png("#{ART}/back.png")
  o.height.times do |y|
    a, b = DUSK_SKY.each_cons(2).find { |p, q| y.between?(p[0], q[0]) } || [[112, [255, 176, 96]], [200, [120, 56, 120]]]
    base = mix(a[1], b[1], (y - a[0]) / (b[0] - a[0]).to_f)
    o.width.times do |x|
      c = o[x, y]
      white = y < 113 ? (C.r(c) - 70) / 170.0 : (C.g(c) - 180) / 140.0
      # two colours by turns where the screen's few would make bands
      n = [[0, 8], [12, 4]][y & 1][x & 1] - 6
      o[x, y] = C.rgb(*mix(base, y < 113 ? [255, 220, 176] : [255, 210, 150], white * 0.85).map { |v| (v + n).clamp(0, 255) })
    end
  end
  o
end

# Before it islands in the air with what is left of temples on them, and clouds.
def dusk_mid
  o = blank(528, 240 - MID_TOP)
  h = o.height
  dark = 0x603870ff
  lit = 0xa05878ff
  [[20, 70, 92, 3], [176, 44, 60, 2], [292, 92, 100, 4], [450, 58, 64, 2]].each do |x, top, w, n|
    w.times { |i| d = (Math.sqrt([1 - ((i - w / 2.0) / (w / 2.0))**2, 0].max) * w / 4 + (i * 7 % 5)).round; (0..d).each { |k| o[x + i, top + k] = k < 2 ? lit : dark if top + k < h } }
    n.times do |k|
      px = x + 10 + k * 24
      tall = [40, 26, 38, 18][(k + n) % 4]
      tall.times { |y| 9.times { |i| o[px + i, top - 1 - y] = i < 2 ? lit : dark if top - 1 - y >= 0 } }
      13.times { |i| 3.times { |y| o[px - 2 + i, top - tall - y] = y == 2 ? lit : dark if top - tall - y >= 0 } }
    end
    line(o, x + 8, top - 43, x + 8 + 34, top - 43, 4, dark) if n > 2
  end
  528.times do |x|
    a = Math::PI * 2 * x / 528
    t = 22 + ((Math.sin(a * 5).abs * 12) + Math.sin(a * 11).abs * 7).round
    t.times { |y| o[x, h - 1 - y] = y > t - 4 ? 0xffd8b0ff : (y > t - 12 ? 0xe89090ff : 0xb86890ff) }
  end
  o
end

# --- the creatures and the puff they go up in ---------------------------------
# 40x42 a picture, standing on the bottom; facing left, below facing right.

def cells(file, w, n) = Array.new(n) { |i| s = png("#{ART}/#{file}.png"); s.crop(i * w, 0, w, s.height) }
BAT_INK = { "k" => 0x241c3cff, "p" => 0x9070d8ff, "P" => 0xc8a8ffff, "d" => 0x6848a8ff, "e" => 0xffe070ff, "w" => 0xffffffff, "." => 0 }.freeze
def bat(rows, up)                                  # half a bat, the other half its mirror; up: how far off the ground
  h = rows.map { |r| r + r.reverse[1..] }
  i = blank(h[0].size, h.size + up)
  h.each_with_index { |r, y| r.each_char.with_index { |c, x| i[x, y] = BAT_INK.fetch(c) } }
  i
end
BATS = [
  bat(%w[.....k..... ....kkk.... ...kpdk.kkk ..kpddkkpPp ..kpddkpPPP .kppddkpkek .kppddkpPPw .kpppddkkpp .kpppddkkkk ..kppddk... ..kppdk.... ...kpk..... ....k......].map { |r| r[1..] }, 3),
  bat(%w[.kk........... kppkk......... kpPppkk....kk. kdpPpppkk.kppk .kdppPpppkkpPP ..kdkdppPpkekP ....k.kdppkPPw .......kkdkpPP .........kkkpp ............kk], 10),
  bat(%w[..............  ...........kk. ...kkkkk..kppk .kkpPPPpkkkpPP kppppppppPkekP kddkdppkdpkPPw .kk.kdk.kdkpPP .....k...kkkpp ............kk], 10),
  bat(%w[...........kk. ..........kppk .........kkpPP .......kkPkekP .....kkpPpkPPw ....kpPppdkpPP ...kpPpdkdkkpp ..kpPpdk.k..kk ..kppdk....... ..kdkk........ ...k..........], 8)
].freeze
THING_W = 40
THING_H = 42
kinds = { FROG: cells("foes/frog-idle", 35, 4), FROG_HOP: cells("foes/frog-jump", 35, 3).drop(1),
          RUNNER: cells("foes/opossum", 36, 6), EAGLE: cells("foes/eagle", 40, 4), PUFF: cells("fx/puff", 40, 6), BAT: BATS }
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
save("things_day", things)
# the cave's: frogs in blue-violet, runners in grey-green; eagles, puffs and bats as they are
first = { FROG: 0, RUNNER: thing_at[:RUNNER], EAGLE: thing_at[:EAGLE] }
deep = things.dup
deep.height.times do |y|
  (first[:EAGLE] * THING_W).times do |x|
    c = deep[x, y]
    next if C.a(c) < 128
    r, g, b = C.r(c), C.g(c), C.b(c)
    deep[x, y] = x < first[:RUNNER] * THING_W ? C.rgb(g * 70 / 100 + r * 30 / 100, r * 60 / 100 + g * 20 / 100, [g + 40, 255].min) : C.rgb(b * 75 / 100 + 20, b * 80 / 100 + 30, r * 60 / 100 + 40)
  end
end
save("things_cave", deep)
warm = things.dup                                    # the temple's: frogs in gold, runners in red
warm.height.times do |y|
  (first[:EAGLE] * THING_W).times do |x|
    c = warm[x, y]
    next if C.a(c) < 128
    r, g, b = C.r(c), C.g(c), C.b(c)
    warm[x, y] = x < first[:RUNNER] * THING_W ? C.rgb([g + 30, 255].min, g * 70 / 100 + r * 10 / 100, b * 60 / 100) : C.rgb([b + 50, 255].min, g * 70 / 100, r * 80 / 100)
  end
end
save("things_dusk", warm)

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
ledge = prop("platform-long")
ledge.pixels.map! { |c| c == 0 ? 0 : tinted(c, ->(r, g, b) { l = (r + g + b) / 3; [l * 80 / 100 + 34, l * 88 / 100 + 34, l * 90 / 100 + 26] }) }
2.times { |i| line(ledge, 5 + i * 20, 11, 5 + i * 20, 11, 2, INK["y"]) }
items = { LEDGE: [ledge], RUNNING_HOOK: [blank(32, 32).put(tiles[names[:HOOK]], 8, 8)], COIN: [COINS[0], COINS[1], COINS[2], COINS[1].mirror], CHERRY: cells("fx/cherry", 21, 5),
          JEWEL: ["LMWD", "WLWM", "LMLD", "WMWD"].map { |t| drawing(JEWEL.map { |r| r.tr("LMWD", t) }) },
          GLINT: cells("fx/glint", 32, 4), HEART: [drawing(HEART)], NO_HEART: [drawing(HEART.map { |r| r.tr("rRw", "ggg") })],
          NO_JEWEL: [drawing(JEWEL.map { |r| r.tr("LMWD", "gggg") })] }
WISP = drawing(%w[......wwwwwwwwwwwwwwwww. wwwwwww................w .....................ww.])
rock = blank(20, 20)
[[0, 0, 9], [10, 0, 3], [0, 10, 12], [10, 10, 6]].each { |x, y, m| rock.put(tiles[names[:STONE] + m].crop(x.zero? ? 0 : 6, y.zero? ? 0 : 6, 10, 10), x, y) }
[[0, 0], [1, 0], [0, 1], [19, 0], [18, 0], [19, 1], [0, 19], [1, 19], [0, 18], [19, 19], [18, 19], [19, 18]].each { |x, y| rock[x, y] = 0 }
WAVES = [%w[......kk...... .....kYYk..... ....kYwwYk.... ..kkYwwwwYkk.. .kyYYwwwwYYyk. kyyYYYwwYYYyyk oyyyYYYYYYyyyo],
         %w[..............  .....kkkk..... ...kkYwwYkk... .kkYYwwwwYYkk. kyyYYwwwwYYyyk kyyyYYYYYYyyyk oooyyyyyyyyooo]].map { |r| blank(14, 14).put(drawing(r), 0, 7).crop(0, 0, 14, 14) }.freeze
items[:WISP] = [WISP]
items[:WISP_UP] = [WISP.rotate_left]
items[:WAVE] = WAVES
items[:ROCK] = [rock]
ORB = drawing(%w[...kkkk... .kkLWWLkk. .kLWWWMMk. kLWWMMMMDk kLWMMMMMDk kLMMMMMDDk kMMMMMDDDk .kMMMDDDk. .kkDDDDkk. ...kkkk...])      # the jewel in the guardian's back
items[:ORB] = [ORB]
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

head = png("#{APP}/art/pixel_adventure/spike_head.png")
blink = png("#{APP}/art/pixel_adventure/spike_head_blink.png")
# a pillar that sinks: a slab on fluted stone, broken off below
pillar = blank(32, 96)
96.times do |y|
  (4..27).each do |x|
    next if y > 84 + (x * 5 % 11)
    v = x < 6 || x > 25 ? 60 : ((x - 4) % 6 < 2 ? 110 : ((x - 4) % 6 < 4 ? 170 : 145))
    v = v * 7 / 10 if y < 12 || (y % 30) > 27
    pillar[x, y] = C.rgb(*DUSK.(v, v * 9 / 10, v * 8 / 10).map { |q| q.to_i.clamp(0, 255) })
  end
end
ledge2 = prop("platform-long")
ledge2.pixels.map! { |c| c == 0 ? 0 : tinted(c, DUSK) }
pillar.put(ledge2.crop(0, 0, 32, 10), 0, 0)
save("spikes", blank(140, 96).put(head, 0, 0).put(blink.crop(54, 0, 54, 52), 54, 0).put(pillar, 108, 0))

# --- the guardian: stone blocks, a face, a jewel in its back ------------------
# boss.png: three bodies (standing, stepping, struck) and three arms (down, up
# with a ring in the fist, struck out), facing right; below facing left.
BODY_W = 72
ARM_W = 56
BOSS_H = 96
ARM_H = 124                                          # the arms are taller: one goes up to the ring
RING = [22, 112].freeze                              # RrBoss::RING_X and RING_Y: where the rope holds
MOSSY = lambda do |r, g, b|
  l = (r * 3 + g * 5 + b * 2) / 10
  [l * 88 / 100 + 10, l * 94 / 100 + 14, l * 105 / 100 + 34]
end
def stone(w, h)                                      # a block w by h with carved edges
  o = blank(w, h)
  e = edges(240, 112)
  (0...h).step(8) { |y| (0...w).step(8) { |x|
    m = (y.zero? ? 1 : 0) | (x + 8 >= w ? 2 : 0) | (y + 8 >= h ? 4 : 0) | (x.zero? ? 8 : 0)
    o.put(e[m].crop(x + 8 >= w ? 8 : 0, y + 8 >= h ? 8 : 0, 8, 8), x, y) } }
  line(o, 0, 0, w - 1, 0, 1, INK["k"]); line(o, 0, h - 1, w - 1, h - 1, 1, INK["k"])
  line(o, 0, 0, 0, h - 1, 1, INK["k"]); line(o, w - 1, 0, w - 1, h - 1, 1, INK["k"])
  o
end
def gray(i) = i.dup.tap { |o| o.pixels.map! { |c| c == INK["k"] ? c : tinted(c, MOSSY) } }
def guardian(step)
  o = blank(BODY_W, BOSS_H)
  o.put(gray(stone(24, 24)), 12, BOSS_H - 24 - (step ? 4 : 0))
  o.put(gray(stone(24, 24)), 38, BOSS_H - 24)
  o.put(gray(stone(56, 40)), 8, BOSS_H - 58)
  o.put(gray(png("#{ART}/props/block-big.png")), 14, BOSS_H - 54)
  o.put(gray(png("#{ART}/props/face-block.png")), 32, BOSS_H - 80)
  [[41, 13], [50, 13]].each { |x, y| line(o, x, BOSS_H - 80 + y, x + 2, BOSS_H - 80 + y, 2, INK["Y"]) }
  [[10, 58, 9], [22, 59, 7], [16, 57, 4], [34, 81, 8], [46, 82, 6]].each { |x, y, n| n.times { |k| (1 + k * 3 % 4).times { |d| o[x + k, BOSS_H - y + d] = 0x58a048ff } } }
  o.put(ORB, 3, BOSS_H - 46)
end
def arm(kind)
  o = blank(ARM_W, ARM_H)                            # the shoulder's middle is 16 from the left
  case kind
  when :down
    o.put(gray(stone(16, 24)), 8, ARM_H - 52)
    o.put(gray(stone(24, 24)), 6, ARM_H - 30)
  when :up
    x = 16 + RING[0]
    y = ARM_H - RING[1]                              # the ring's middle; the fist hangs from it
    o.put(gray(stone(24, 24)), 8, ARM_H - 58)
    o.put(gray(stone(16, 32)), 24, ARM_H - 80)
    o.put(gray(stone(24, 24)), x - 12, y + 4)
    o.put(drawing(%w[..kkkkkk.. .kYYYYyyk. kYykkkkyyk kYk....kyk kYk....kyk kYk....kyk kyykkkkyyk .kyyyyyyk. ..kkkkkk..]), x - 5, y - 4)
  else
    o.put(gray(stone(24, 16)), 10, ARM_H - 44)
    o.put(gray(stone(24, 24)), 30, ARM_H - 26)
  end
  o
end
struck = guardian(false)
struck.pixels.map! { |c| C.a(c) < 128 || c == INK["k"] ? c : C.rgb(255, [C.g(c) + 90, 255].min, [C.b(c) + 60, 255].min) }
boss = blank(BODY_W * 3 + ARM_W * 3, ARM_H * 2)
x = 0
[guardian(false), guardian(true), struck, arm(:down), arm(:up), arm(:out)].each do |i|
  boss.put(i, x, 0)
  boss.put(i.mirror, x, ARM_H)
  x += i.width
end
save("boss", boss)

save("far_dusk", dusk_far)
save("mid_dusk", dusk_mid)

# --- the last picture: the fox on the temple's edge; with every jewel, those too
def ending(fox, all)
  o = blank(426, 240)
  far = dusk_far
  2.times { |i| o.put(far, i * 384 - 60, 0) }
  sx, sy = 292, 104
  (-30..30).each { |y| (-30..30).each { |x| o[sx + x, sy + y] = y > 8 && (y % 5) < 2 ? o[sx + x, sy + y] : 0xffeca0ff if x * x + y * y <= 900 && sy + y < 134 } }
  clouds = dusk_mid
  o.put(clouds, -40, 240 - clouds.height + 26)
  ground = blank(176, 80)
  e = edges(240, 112)
  5.times { |y| 11.times { |x| ground.put(e[(y.zero? ? 1 : 0) | (x == 10 ? 2 : 0)], x * 16, y * 16) } }
  ground.pixels.map! { |c| tinted(c, DUSK) }
  o.put(ground, 0, 178)
  [[18, 96], [62, 60]].each { |x, h| b = blank(32, 96).put(PILLAR, 0, 0); o.put(b.crop(0, 0, 32, [h, 84].min), x, 178 - [h, 84].min) }
  big = fox.resample_nearest_neighbor(fox.width * 2, fox.height * 2)
  o.put(big, 104, 178 - big.height)
  if all
    list = %w[LMWD WLWM LMLD].map { |t| drawing(JEWEL.map { |r| r.tr("LMWD", t) }) }
    9.times do |i|
      a = Math::PI * (1.12 + i * 0.095)
      o.put(list[i % 3], (138 + Math.cos(a) * 98).round - 10, (158 + Math.sin(a) * 92).round - 7)
    end
  end
  o
end
PILLAR = pillar
save("ending", ending(fox(*FRAMES[0]), false))
save("ending_all", ending(fox(*FRAMES[15]), true))

save("far_cave", cave_far)
save("mid_cave", cave_mid)
# The water that rises: a strip that meets itself sideways, as high as the screen.
rise = ChunkyPNG::Image.new(512, 240, WATER[2])
512.times do |x|
  w = 3 + (Math.sin(x * Math::PI * 2 / 64) * 2 + Math.sin(x * Math::PI * 2 / 512 * 21) * 1.2).round
  240.times { |y| d = y - w; rise[x, y] = d.negative? ? 0 : (d < 2 ? WATER[0] : (d < 6 ? WATER[1] : WATER[2])) }
end
rng = Random.new(2)
90.times { x = rng.rand(500); y = 12 + rng.rand(225); line(rise, x, y, [x + 4 + rng.rand(12), 511].min, y, 1, WATER[1]) }
save("water", rise)

# --- the title, in Japanese and in English; the letters are our own ------------
KANA = {
  "su" => %w[######### .......## ......##. .....##.. ....###.. ...##.##. .###...## ##......# .........],
  "i" => %w[.......## ......##. .....##.. ...###... #####.... ....#.... ....#.... ....#.... .........],
  "n" => %w[##......# .##....## .......## ......##. .....##.. ...###... ####..... ......... .........],
  "gu" => %w[..##..#.# ..#####.# ..#...#.. .##..##.. ##...#... ....##... ...##.... .##...... .........],
  "a" => %w[######### .......## ...##.##. ...####.. ...##.... ..##..... .##...... ##....... .........],
  "do" => %w[..##..#.# ..##..#.# ..###.... ..####... ..##.##.. ..##..##. ..##..... ..##..... .........],
  "be" => %w[......#.# .###..#.# .####.... ##.##.... #...##... .....##.. ......##. .......## .........],
  "chi" => %w[.....###. .#####... ....##... ######### ....##... ....##... ...##.... .##...... .........],
  "ya" => %w[......... ......... ..##..... ..##.###. .#######. ..###.##. ...##.... ...##.... .........],
  "-" => %w[......... ......... ......... ######### ######### ......... ......... ......... .........]
}.freeze
LATIN = {
  "S" => %w[.#### ##... ##... .###. ...## ...## ####.], "W" => %w[#...# #...# #...# #.#.# ##### ##.## #...#],
  "I" => %w[##### ..#.. ..#.. ..#.. ..#.. ..#.. #####], "N" => %w[#...# ##..# ###.# ##### #.### #..## #...#],
  "G" => %w[.#### ##... ##... ##.## ##..# ##..# .####], "A" => %w[.###. ##.## ##.## ##### ##.## ##.## ##.##],
  "D" => %w[####. ##.## ##.## ##.## ##.## ##.## ####.], "V" => %w[##.## ##.## ##.## ##.## ##.## .###. ..#..],
  "E" => %w[##### ##... ##... ####. ##... ##... #####], "T" => %w[##### ..#.. ..#.. ..#.. ..#.. ..#.. ..#..],
  "U" => %w[##.## ##.## ##.## ##.## ##.## ##.## .###.], "R" => %w[####. ##.## ##.## ####. ###.. ##.#. ##.##], " " => %w[..... ..... ..... ..... ..... ..... .....]
}.freeze

# Letters scale times their size, gold with a dark rim and a shadow.
def logo(glyphs, scale, gap)
  w = glyphs.sum { |g| g[0].size * scale + gap } + 6
  h = glyphs[0].size * scale + 8
  face = blank(w, h)
  x = 3
  glyphs.each do |g|
    g.each_with_index { |r, gy| r.each_char.with_index { |c, gx| next if c != "#"; scale.times { |a| scale.times { |b| face[x + gx * scale + a, 3 + gy * scale + b] = 1 } } } }
    x += g[0].size * scale + gap
  end
  o = blank(w, h)
  h.times { |y| w.times { |x2| next if face[x2, y] == 0
    (-2..2).each { |a| (-2..4).each { |b| o[x2 + a, y + b] = INK["k"] if o.include_xy?(x2 + a, y + b) } } } }
  h.times { |y| w.times { |x2| o[x2, y] = [0xfff4a0ff, 0xffe070ff, 0xffc040ff, 0xf09030ff][(y - 3) * 4 / (h - 8)] || 0xf09030ff if face[x2, y] == 1 } }
  o
end

def title(words)
  o = blank(426, 240)
  2.times { |i| o.put(png("#{ART}/back.png"), i * 384, 0) }
  [[-30, 100], [140, 118], [310, 96]].each { |x, y| o.put(png("#{ART}/middle.png"), x, y) }
  27.times { |x| o.put(edges(16, 16)[1], x * 16, 224) }
  # what the fox swings from: a beam on carved stone
  4.times { |i| o.put(prop("block-big"), 392, 192 - i * 32) }
  3.times { |i| o.put(prop("platform-long"), 332 + i * 32, 80) }
  y = 14
  words.each { |l| o.put(l, (426 - l.width) / 2, y); y += l.height + 2 }
  o
end
latin = ->(t) { t.chars.map { |c| LATIN.fetch(c) } }
save("title_ja", title([logo(%w[su i n gu a do be n chi ya -].map { |k| KANA[k] }, 3, 3), logo(latin.("SWING ADVENTURE"), 1, 2)]))
save("title_en", title([logo(latin.("SWING ADVENTURE"), 4, 4)]))

File.write("#{APP}/lib/rr_art.rb", <<~RUBY)
  # Swing Adventure: where the pictures are in data/gfx. Made by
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
    # boss.png: bodies, then arms; facing right, below facing left
    BODY_W = #{BODY_W}
    ARM_W = #{ARM_W}
    BOSS_H = #{BOSS_H}
    ARM_H = #{ARM_H}
  end
RUBY
