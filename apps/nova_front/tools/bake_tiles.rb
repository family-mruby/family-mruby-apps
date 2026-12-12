# Bakes gfx/tiles.png, every picture of Nova Front, on the PC.
#
#   ruby apps/nova_front/tools/bake_tiles.rb
#
# Everything is drawn here by code or as character art (no outside picture),
# 16x16, the colours rounded to the screen's RGB332. The world: the surface
# of an alien moon -- mauve regolith, craters, crystal groves, basalt peaks,
# lit metal roadways, lava flows, glass-domed cities.
#
# The sheet is 16 tiles wide (tile number = row * 16 + column):
#
#   row 0: regolith, craters, crystal grove, basalt peak, city x3 (neutral,
#          red, blue), factory x3, HQ red, HQ blue, cursor, move mark,
#          attack mark, hit flash
#   row 1: roadway, one tile per neighbour mask (1 up, 2 right, 4 down, 8 left)
#   row 2: lava flow, the same 16 masks
#   row 3: units, red (facing right), one column per sprite (up to 16)
#   row 4: the same units, blue (facing left)
#   row 5: row 3 dimmed: they have acted this turn
#   row 6: row 4 dimmed
#   row 7: ones digits 0-9 (columns 0-9); columns 10-13, lava corner fills
#   (top-right, bottom-right, bottom-left, top-left); column 14, the fog; column 15, the
#          box for one digit
#   row 8: tens digits 0-9 (columns 0-9); column 15, the box for two digits
#
# data/terrain.json and data/units.json name these numbers.
require "chunky_png"
require_relative "../../dungeon_tale/tools/rgb332"

T = 16
OUT = File.expand_path("../gfx/tiles.png", __dir__)

C = ChunkyPNG::Color
def rgb(hex) = C.from_hex(hex)

# ground
REG    = rgb("#6d4955"); REG_L = rgb("#926d55"); REG_D = rgb("#492455"); REG_H = rgb("#b69255")
DEEP   = rgb("#240024")
# road
PLATE  = rgb("#242455"); SEAM  = rgb("#494955"); RIM   = rgb("#6d6daa"); LAMP  = rgb("#00dbff")
# lava
LAVA   = rgb("#ff6d00"); LAVA_B = rgb("#ffb600"); LAVA_W = rgb("#ffff55"); CRUST = rgb("#922400"); SCORCH = rgb("#240000")
# owners: neutral, red, blue
OWN    = [rgb("#b6b6aa"), rgb("#ff4949"), rgb("#4992ff")]
OWN_D  = [rgb("#6d6d55"), rgb("#922424"), rgb("#2449aa")]
OWN_L  = [rgb("#dbdbff"), rgb("#ffb6aa"), rgb("#b6dbff")]
CURSOR = rgb("#ffff00"); CURSOR_D = rgb("#000000")

# Letters of the character art. "." is see-through (or the ground under a
# building); O / o / L are the owner's colours, filled in per owner.
ART = {
  "k" => rgb("#000024"), "w" => rgb("#ffffff"),
  "c" => rgb("#6ddbff"), "b" => rgb("#2492db"), "C" => rgb("#b6ffff"),
  "P" => rgb("#ff92ff"), "p" => rgb("#b649db"),
  "m" => rgb("#9292aa"), "M" => rgb("#494970"), "y" => rgb("#ffdb49"),
  "g" => rgb("#b6b6aa"), "G" => rgb("#494955"),
  "f" => rgb("#ff9200"), "F" => rgb("#ffff55"),
  "H" => rgb("#dbdbff"), "N" => rgb("#6d6daa"), "D" => rgb("#494955"),
  "s" => REG_D, "e" => rgb("#00ffff")
}

class Tile
  attr_reader :px
  def initialize(fill = nil) = @px = Array.new(T * T, fill)
  def get(x, y) = @px[y * T + x]
  def set(x, y, c) = (x.between?(0, T - 1) && y.between?(0, T - 1) && @px[y * T + x] = c)
  def rect(x, y, w, h, c) = h.times { |j| w.times { |i| set(x + i, y + j, c) } }
  def specks(colour, n, seed)
    r = Random.new(seed)
    n.times { set(r.rand(T), r.rand(T), colour) }
  end
  # A filled ellipse centred on (cx, cy).
  def oval(cx, cy, rx, ry, c)
    (-ry..ry).each do |j|
      (-rx..rx).each do |i|
        set(cx + i, cy + j, c) if (i * i).fdiv(rx * rx) + (j * j).fdiv(ry * ry) <= 1.0
      end
    end
  end
  # Character art over this tile: 16 rows of 16 letters, "." leaves it be.
  def art(rows, colours)
    raise "art needs 16 rows, not #{rows.size}" unless rows.size == T
    rows.each_with_index do |row, y|
      raise "art row #{y} is #{row.size} wide: #{row}" unless row.size == T
      row.each_char.with_index do |ch, x|
        next if ch == "."
        set(x, y, colours.fetch(ch) { raise "no colour for '#{ch}'" })
      end
    end
    self
  end
  def mirror
    t = Tile.new
    T.times { |y| T.times { |x| t.set(T - 1 - x, y, get(x, y)) } }
    t
  end
end

def owner_colours(o) = ART.merge("O" => OWN[o], "o" => OWN_D[o], "L" => OWN_L[o])

# ---- ground ---------------------------------------------------------------

def regolith(seed = 1)
  t = Tile.new(REG)
  t.specks(REG_L, 16, seed)
  t.specks(REG_D, 12, seed + 1)
  t.specks(REG_H, 3, seed + 2)
  t
end

def crater(t, cx, cy, r)
  t.oval(cx, cy, r + 1, r + 1, REG_H)          # the raised, lit rim
  t.oval(cx, cy, r, r, REG_L)                  # the far wall catches the light
  t.oval(cx - 1, cy - 1, r - 1, r - 1, DEEP)   # the shadow inside
end

def craters
  t = regolith(7)
  crater(t, 5, 5, 4)
  crater(t, 12, 11, 3)
  crater(t, 13, 2, 1)
  crater(t, 2, 13, 1)
  t
end

def grove
  t = Tile.new(REG_D)
  t.specks(REG, 14, 11)
  t.specks(ART["e"], 3, 12)
  t.art([
    "..........k.....",
    ".........kCk....",
    "...k.....kcbk...",
    "..kwk...kCcbbk..",
    "..kPpk..kCcbbk..",
    ".kPPppk.kCcbbk..",
    ".kPPppk.kCcbbk..",
    ".kPPppk.kCcbbk..",
    ".kPPppkkCCcbbk..",
    ".kPPppk.kCcbbk..",
    "..kkkk..kkkkk...",
    "....kwk.........",
    "...kCbk....kwk..",
    "...kcbk...kPpk..",
    "....kk.....kk...",
    "................"
  ], ART)
end

def peak
  regolith(21).art([
    "................",
    "......kk........",
    ".....kwHk.......",
    ".....kwHHk......",
    "....kHHNNk......",
    "....kHNNNDk.....",
    "...kHHNNDDk.kk..",
    "...kHNNNDDDkHNk.",
    "..kHHNNNDDDkHNDk",
    "..kHNNNNDDDDkNDk",
    ".kHHNNNNDDDDDkDk",
    ".kHNNNNNDDDDDDDk",
    "kHHNNNNNDDDDDDDk",
    ".ssssssssssssss.",
    "................",
    "................"
  ], ART)
end

# ---- bases ------------------------------------------------------------------

def city(o)
  regolith(31).art([
    "................",
    "..........kk....",
    "..........kOk...",
    "......kkk.kmk...",
    "....kkwwcbkmk...",
    "...kwwcccbbkmk..",
    "..kwcccccbbbkmk.",
    "..kccccccbbbbkmk",
    ".kccccccbbbbbkmk",
    ".kbbbbbbbbbbbkmk",
    "kmmmmmmmmmmmmmmk",
    "kMyMMyMMyMMyMMMk",
    "kOOOOOOOOOOOOOOk",
    "kooooooooooooook",
    ".kkkkkkkkkkkkkk.",
    "................"
  ], owner_colours(o))
end

def factory(o)
  regolith(41).art([
    "..fF............",
    "..Ff............",
    ".kmMk...........",
    ".kmMk..kkkkkkkk.",
    ".kmMk.kmMmMmMmk.",
    "kkkkkkmMmMmMmMmk",
    "kmmmmmmmmmmmmmmk",
    "kMMMMMMMMMMMMMMk",
    "kMyMMkkkkkkkMyMk",
    "kMMMkOoOoOoOkMMk",
    "kMyMkoOoOoOokMyk",
    "kMMMkOoOoOoOkMMk",
    "kMMMkoOoOoOokMMk",
    "kOOOOOOOOOOOOOOk",
    ".kkkkkkkkkkkkkk.",
    "................"
  ], owner_colours(o))
end

def hq(o)
  regolith(51).art([
    ".......k........",
    "......kLk.......",
    "......kOk.......",
    ".......k........",
    "......kmk.......",
    ".....kmMMk......",
    ".....kyMyk......",
    "....kmMMMMk.....",
    "....kyMyMyk.....",
    "...kmMMMMMMk....",
    "..kkmyMyMyMMkk..",
    ".kmmmMMMMMMMMmk.",
    "kOOOOOOOOOOOOOOk",
    "kooooooooooooook",
    ".kkkkkkkkkkkkkk.",
    "................"
  ], owner_colours(o))
end

# ---- marks ------------------------------------------------------------------

def cursor
  t = Tile.new
  [[0, 0, 1, 1], [T - 1, 0, -1, 1], [0, T - 1, 1, -1], [T - 1, T - 1, -1, -1]].each do |x, y, dx, dy|
    4.times do |k|
      t.set(x + dx * k, y, CURSOR); t.set(x, y + dy * k, CURSOR)
      t.set(x + dx * k, y + dy, CURSOR_D) if k > 0
      t.set(x + dx, y + dy * k, CURSOR_D) if k > 0
    end
  end
  t
end

# A light grid of dots and a thin frame: the ground shows through the rest.
def mark(colour)
  t = Tile.new
  T.times do |y|
    T.times do |x|
      frame = x == 0 || y == 0 || x == T - 1 || y == T - 1
      t.set(x, y, colour) if (frame && (x + y).even?) || (x.odd? && y.odd? && (x + y) % 4 == 2)
    end
  end
  t
end

# ---- roads and lava -----------------------------------------------------------

# The arms of a strip from the centre toward each neighbour in mask (1 up,
# 2 right, 4 down, 8 left); a lone piece (mask 0) runs left-right.
def arms(mask) = mask == 0 ? 10 : mask

def strip(t, mask, w, c)
  lo = (T - w) / 2
  hi = lo + w
  a = arms(mask)
  t.rect(lo, lo, w, w, c)
  t.rect(lo, 0, w, hi, c) if a & 1 != 0
  t.rect(lo, lo, T - lo, w, c) if a & 2 != 0
  t.rect(lo, lo, w, T - lo, c) if a & 4 != 0
  t.rect(0, lo, hi, w, c) if a & 8 != 0
  t
end

# Is (x, y) on the strip of width w?
def on_strip?(mask, w, x, y)
  lo = (T - w) / 2
  hi = lo + w
  a = arms(mask)
  return true if x.between?(lo, hi - 1) && y.between?(lo, hi - 1)
  return true if a & 1 != 0 && x.between?(lo, hi - 1) && y < lo
  return true if a & 4 != 0 && x.between?(lo, hi - 1) && y >= hi
  return true if a & 2 != 0 && y.between?(lo, hi - 1) && x >= hi
  return true if a & 8 != 0 && y.between?(lo, hi - 1) && x < lo
  false
end

def road(mask)
  t = regolith(61 + mask)
  w = 8
  strip(t, mask, w + 2, SEAM)                       # the kerb
  strip(t, mask, w, PLATE)
  T.times do |y|
    T.times do |x|
      next unless on_strip?(mask, w, x, y)
      t.set(x, y, SEAM) if x % 8 == 0 || y % 8 == 0  # plate seams
      # lamps on the kerb, every 4 pixels
      edge = !on_strip?(mask, w, x - 1, y) || !on_strip?(mask, w, x + 1, y) ||
             !on_strip?(mask, w, x, y - 1) || !on_strip?(mask, w, x, y + 1)
      t.set(x, y, (x + y) % 4 == 0 ? LAMP : RIM) if edge
    end
  end
  t
end

def lava(mask)
  t = regolith(81 + mask)
  w = 10
  strip(t, mask, w + 2, SCORCH)
  strip(t, mask, w, LAVA)
  r = Random.new(91 + mask)
  T.times do |y|
    T.times do |x|
      next unless on_strip?(mask, w, x, y)
      # bright veins that run diagonally, a few dark crusts, white-hot specks
      v = (x * 2 + y * 3 + r.rand(2)) % 9
      t.set(x, y, LAVA_B) if v < 2
      t.set(x, y, LAVA_W) if v == 0 && r.rand(6) == 0
      if r.rand(30) == 0 && on_strip?(mask, w, x + 1, y)
        t.set(x, y, CRUST)
        t.set(x + 1, y, CRUST)
      end
    end
  end
  t
end

# A lava tile's corner, filled where the two arms and the diagonal are all
# lava: the square outside the strip (with its scorched rim), drawn over
# the joined tile. corner: 0 top-right, 1 bottom-right, 2 bottom-left,
# 3 top-left.
def lava_corner(corner)
  t = Tile.new
  w = 10
  lo = (T - w) / 2 - 1          # the rim's edge: the scorch goes too
  hi = lo + w + 2
  xs = corner < 2 ? (hi - 1...T) : (0..lo)
  ys = corner == 1 || corner == 2 ? (hi - 1...T) : (0..lo)
  r = Random.new(131 + corner)
  ys.each do |y|
    xs.each do |x|
      v = (x * 2 + y * 3 + r.rand(2)) % 9
      t.set(x, y, v < 2 ? LAVA_B : LAVA)
    end
  end
  t
end

# ---- units ------------------------------------------------------------------

UNITS = {
  infantry: [
    "................",
    "......kkkk......",
    ".....kLOOOk.....",
    ".....kOOcccc....",
    ".....kOOOOk.....",
    "......kkkk......",
    ".....koLOOk.....",
    "....kooOOOkkkkk.",
    "....koOOOkgggggk",
    "....kooOOOkkkkk.",
    ".....koOOOk.....",
    ".....kOk.kOk....",
    ".....kOk.kOk....",
    "....kkkk.kkkk...",
    "................",
    "................"
  ],
  exo: [
    "................",
    ".....kkkkk......",
    "....kLOOOOk.....",
    "....kOOcccck....",
    "..kkkOOOOOkkk...",
    ".kLOOkoookOOOk..",
    ".kOOOoOOOoOOOkkk",
    ".koOOkoookOgggk.",
    ".kook.kOOOk.kkk.",
    ".kkk..kOOOk.....",
    ".....koOOOok....",
    "....kOOk.kOOk...",
    "....kook.kook...",
    "...kkkkk.kkkkk..",
    "................",
    "................"
  ],
  scout: [
    "................",
    "................",
    "................",
    "................",
    ".......kkk......",
    "......kwccLk....",
    "..kkkkkOOOOOkk..",
    ".kLOOOOOOOOOOOk.",
    "koOOOOOOOOOOOOok",
    ".kooooooooooook.",
    "..kkkkkkkkkkkk..",
    "...e.e.e.e.e....",
    "..eeeeeeeeeeee..",
    "................",
    "................",
    "................"
  ],
  tank: [
    "................",
    "................",
    "................",
    "......kkkkk.....",
    ".....kLOOOOkkkkk",
    ".....kOOOOOkgggg",
    ".....koOOOOkkkkk",
    "..kkkkkkkkkkkk..",
    ".kLOOOOOOOOOOOk.",
    "kOOOOOOOOOOOOOok",
    "kooooooooooooook",
    ".kkkkkkkkkkkkkk.",
    "..e.e.e.e.e.e...",
    ".eeeeeeeeeeeeee.",
    "................",
    "................"
  ],
  railgun: [
    "................",
    "................",
    "................",
    "................",
    "................",
    "......kkkk......",
    ".....kLOOOkkkkkk",
    ".....kOOOOkeeeee",
    ".....koOOOkkkkkk",
    "...kkkkkkkkkk...",
    "..kLOOOOOOOOOk..",
    "..koooooooooook.",
    ".kGgGgGgGgGgGgk.",
    ".kgGgGgGgGgGgGk.",
    "..kkkkkkkkkkkk..",
    "................"
  ],
  carrier: [
    "................",
    "................",
    "................",
    "................",
    ".kkkkkkkkkk.....",
    ".kLOOOOOOOk.....",
    ".kOOwOOwOOkkkk..",
    ".kOOOOOOOOkcwk..",
    ".koOOOOOOOkOOOk.",
    ".koooooooooooook",
    "..kkkkkkkkkkkk..",
    ".kGgGgGgGgGgGgk.",
    ".kgGgGgGgGgGgGk.",
    "..kkkkkkkkkkkk..",
    "................",
    "................"
  ],
  drone: [
    "................",
    "..gggg....gggg..",
    "....k......k....",
    "....kkkkkkkk....",
    "...kLOOOOOOOk...",
    "..kOOOOOOwccOk..",
    ".kooOOOOOOOOOOk.",
    "..kkooooooookk..",
    "....kGk..kGk....",
    "....kk....kk....",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................"
  ],
  interceptor: [
    "................",
    "..........k.k...",
    ".........kFkFk..",
    "........kOkOk...",
    ".......kOkOk....",
    "......kLOOk.....",
    ".....kOOOOk.....",
    "...kkkkkkkkkkk..",
    "..kLOOOOOOOOOOk.",
    "..kOOOOOOOOOOok.",
    "..kooooooooooook",
    "...kkkkkkkkkkkk.",
    "..kGgGgGgGgGgGk.",
    "..kgGgGgGgGgGgk.",
    "...kkkkkkkkkkk..",
    "................"
  ],
  heavy: [
    "................",
    "................",
    "....kkkkkkk.....",
    "...kLOOOOOOkkkkk",
    "...kOOOOOOOkgggg",
    "...kOOOOOOOkkkkk",
    "...koOOOOOOkgggg",
    "...koooooookkkkk",
    ".kkkkkkkkkkkkkk.",
    "kLOOOOOOOOOOOOOk",
    "kOOOOOOOOOOOOOok",
    "kooooooooooooook",
    "kkkkkkkkkkkkkkkk",
    "kGgGgGgGgGgGgGgk",
    "kgGgGgGgGgGgGgGk",
    ".kkkkkkkkkkkkkk."
  ],
  stealth: [
    "................",
    "................",
    "................",
    "kk..............",
    "kOkk............",
    ".kOOkkk.........",
    ".kLOOOOkkkk.....",
    "..kOOOOOOwckkk..",
    "..koOOOOOOOOOOk.",
    ".kooooooooookk..",
    ".kook...........",
    "kok.............",
    "kk..............",
    "................",
    "................",
    "................"
  ]
}

# A colour pulled toward dark grey: the unit has acted.
def dim(c)
  return nil if c.nil?
  g = (C.r(c) + C.g(c) + C.b(c)) / 3
  mix = ->(v) { ((v + g * 2) / 3 * 0.8).round }
  C.rgb(mix.(C.r(c)), mix.(C.g(c)), mix.(C.b(c)))
end

def unit(art, o, dimmed)
  t = Tile.new.art(art, owner_colours(o))
  t = t.mirror if o == 2
  t.px.map! { |c| dim(c) } if dimmed
  t
end

# ---- health digits and the hit flash --------------------------------------------

DIGITS = {
  0 => %w[### #.# #.# #.# ###], 1 => %w[.#. ##. .#. .#. ###], 2 => %w[##. ..# .#. #.. ###], 3 => %w[##. ..# .#. ..# ##.],
  4 => %w[#.# #.# ### ..# ..#], 5 => %w[### #.. ##. ..# ##.], 6 => %w[.## #.. ### #.# ###],
  7 => %w[### ..# .#. .#. .#.], 8 => %w[### #.# ### #.# ###], 9 => %w[### #.# ### ..# ##.]
}

# A unit's health under 100 sits in the bottom-right corner, drawn from
# three stamps: a black box (one digit wide or two), the ones digit, and
# the tens digit to its left.
def digit(n, x0)
  t = Tile.new
  DIGITS[n].each_with_index do |row, y|
    row.each_char.with_index { |ch, x| t.set(x0 + x, 10 + y, rgb("#ffffff")) if ch == "#" }
  end
  t
end

def digit_box(x0)
  t = Tile.new
  t.rect(x0, 9, T - x0, 7, rgb("#000000"))
  t
end

# Fog: every other pixel darkened, the ground still shows.
def fog
  t = Tile.new
  T.times { |y| T.times { |x| t.set(x, y, rgb("#000024")) if (x + y).even? } }
  t
end

def flash
  Tile.new.art([
    "................",
    ".......f........",
    "...f...F...f....",
    "....f.FwF.f.....",
    ".....FwwwF......",
    "..f.FwwwwwF.f...",
    "...FwwwwwwwF....",
    ".fFwwwwwwwwwFf..",
    "...FwwwwwwwF....",
    "..f.FwwwwwF.f...",
    ".....FwwwF......",
    "....f.FwF.f.....",
    "...f...F...f....",
    ".......f........",
    "................",
    "................"
  ], ART)
end

# ---- the sheet ----------------------------------------------------------------

sheet = ChunkyPNG::Image.new(T * 16, T * 9, C::TRANSPARENT)
put = lambda do |tile, n|
  ox = (n % 16) * T
  oy = (n / 16) * T
  tile.px.each_with_index do |c, i|
    next if c.nil?
    q = RGB332.round(c)
    sheet[ox + i % T, oy + i / T] = q if q
  end
end

row0 = [regolith, craters, grove, peak,
        city(0), city(1), city(2), factory(0), factory(1), factory(2),
        hq(1), hq(2), cursor, mark(rgb("#b6ffff")), mark(rgb("#ff6d6d")), flash]
row0.each_with_index { |t, i| put.call(t, i) }
16.times { |m| put.call(road(m), 16 + m) }
16.times { |m| put.call(lava(m), 32 + m) }
UNITS.values.each_with_index do |art, i|
  put.call(unit(art, 1, false), 48 + i)
  put.call(unit(art, 2, false), 64 + i)
  put.call(unit(art, 1, true), 80 + i)
  put.call(unit(art, 2, true), 96 + i)
end
10.times { |n| put.call(digit(n, 12), 112 + n) }
10.times { |n| put.call(digit(n, 8), 128 + n) }
put.call(fog, 126)
4.times { |c| put.call(lava_corner(c), 122 + c) }
put.call(digit_box(11), 127)
put.call(digit_box(7), 143)
sheet.save(OUT)
puts "wrote #{OUT} (#{File.size(OUT)} bytes)"
