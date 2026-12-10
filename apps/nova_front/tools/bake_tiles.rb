# Bakes gfx/tiles.png, the terrain tiles of Nova Front, on the PC.
#
#   ruby apps/nova_front/tools/bake_tiles.rb
#
# Every tile is drawn here by code (no outside picture), 16x16, with the
# colours rounded to the screen's RGB332. The sheet is 16 tiles wide:
#
#   row 0: plain, wasteland, crystal forest, mountain, city x3 (neutral,
#          red, blue), factory x3, HQ red, HQ blue, cursor, (free)
#   row 1: road, one tile per neighbour mask (1 up, 2 right, 4 down, 8 left)
#   row 2: river, the same 16 masks
#
# data/terrain.json names these tile numbers (row * 16 + column).
require "chunky_png"
require_relative "../../dungeon_tale/tools/rgb332"

T = 16
OUT = File.expand_path("../gfx/tiles.png", __dir__)

C = ChunkyPNG::Color
def rgb(hex) = C.from_hex(hex)

GRASS  = rgb("#3a8a4a"); GRASS2 = rgb("#4fa85a"); GRASS3 = rgb("#2e6e3c")
SAND   = rgb("#a8864a"); SAND2  = rgb("#c4a060"); SAND3  = rgb("#7a5e30")
SOIL   = rgb("#26304a"); CRYS   = rgb("#5ad8f0"); CRYS2  = rgb("#b080f0"); CRYS3 = rgb("#e8ffff")
ROCK   = rgb("#929255"); ROCK2  = rgb("#dadaaa"); ROCK3  = rgb("#494955")
ROAD   = rgb("#6d6d55"); ROAD2  = rgb("#b6b6aa"); ROADL  = rgb("#e0d060")
WATER  = rgb("#2858c8"); WATER2 = rgb("#5890f0"); BANK   = rgb("#2e6e3c")
WALL   = rgb("#c8ccd4"); WALL2  = rgb("#8890a0"); WIN    = rgb("#203048"); LIT = rgb("#f0e060")
OWNER  = [rgb("#d8d8d8"), rgb("#e04040"), rgb("#4070f0")]
OWNER2 = [rgb("#909090"), rgb("#902020"), rgb("#203890")]
CURSOR = rgb("#fff040"); CURSOR2 = rgb("#202020")

class Tile
  attr_reader :px
  def initialize(fill = nil) = @px = Array.new(T * T, fill)
  def set(x, y, c) = (x.between?(0, T - 1) && y.between?(0, T - 1) && @px[y * T + x] = c)
  def rect(x, y, w, h, c) = h.times { |j| w.times { |i| set(x + i, y + j, c) } }
  # Specks that look random but are the same on every bake.
  def specks(colour, n, seed)
    r = Random.new(seed)
    n.times { set(r.rand(T), r.rand(T), colour) }
  end
end

def plain
  t = Tile.new(GRASS)
  t.specks(GRASS2, 14, 1)
  t.specks(GRASS3, 8, 2)
  t
end

def wasteland
  t = Tile.new(SAND)
  t.specks(SAND2, 12, 3)
  t.specks(SAND3, 10, 4)
  t.rect(3, 11, 3, 1, SAND3)
  t.rect(10, 4, 2, 1, SAND3)
  t
end

def crystal(t, x, y, h, c)
  h.times { |j| t.rect(x - j / 3, y - h + j, 1 + (j / 3) * 2, 1, c) }
  t.set(x, y - h, CRYS3)
end

def forest
  t = Tile.new(SOIL)
  t.specks(GRASS3, 10, 5)
  crystal(t, 4, 14, 8, CRYS)
  crystal(t, 11, 15, 10, CRYS2)
  crystal(t, 8, 9, 6, CRYS)
  t
end

def mountain
  t = plain
  12.times { |j| t.rect(7 - j * 2 / 3, 2 + j, 2 + (j * 2 / 3) * 2, 1, ROCK) }
  12.times { |j| t.rect(7 - j * 2 / 3, 2 + j, 1 + j / 3, 1, ROCK2) }
  6.times { |j| t.rect(12 - j / 2, 8 + j, 1 + j, 1, ROCK3) }
  t.rect(0, 14, T, 1, ROCK3)
  t
end

def city(o)
  t = Tile.new(ROAD)
  t.rect(1, 6, 6, 9, WALL); t.rect(1, 5, 6, 1, OWNER[o])
  t.rect(8, 2, 7, 13, WALL2); t.rect(8, 1, 7, 1, OWNER[o])
  [7, 10, 13].each { |y| [2, 4].each { |x| t.set(x, y, LIT) } }
  [4, 7, 10].each { |y| [10, 12].each { |x| t.rect(x, y, 1, 2, WIN) } }
  t.rect(0, 15, T, 1, ROAD2)
  t
end

def factory(o)
  t = Tile.new(ROAD)
  t.rect(1, 7, 14, 8, WALL2)
  4.times { |i| t.rect(1 + i * 4, 5, 3, 2, WALL); t.set(1 + i * 4, 4, WALL) }
  t.rect(11, 1, 2, 6, WALL); t.rect(11, 0, 2, 1, OWNER[o])
  t.rect(5, 10, 6, 5, OWNER2[o]); t.rect(5, 10, 6, 1, OWNER[o])
  t.rect(0, 15, T, 1, ROAD2)
  t
end

def hq(o)
  t = Tile.new(ROAD)
  t.rect(2, 9, 12, 6, WALL2)
  t.rect(5, 4, 6, 11, WALL)
  t.rect(7, 7, 2, 3, WIN)
  t.rect(7, 0, 1, 4, CURSOR2)
  t.rect(8, 0, 5, 3, OWNER[o]); t.rect(8, 2, 5, 1, OWNER2[o])
  t.rect(2, 9, 12, 1, OWNER[o])
  t.rect(0, 15, T, 1, ROAD2)
  t
end

def cursor
  t = Tile.new(nil)
  [[0, 0, 1, 1], [T - 1, 0, -1, 1], [0, T - 1, 1, -1], [T - 1, T - 1, -1, -1]].each do |x, y, dx, dy|
    4.times do |k|
      t.set(x + dx * k, y, CURSOR); t.set(x, y + dy * k, CURSOR)
      t.set(x + dx * k, y + dy, CURSOR2) if k > 0
      t.set(x + dx, y + dy * k, CURSOR2) if k > 0
    end
  end
  t
end

# A strip from the centre toward each neighbour in the mask (1 up, 2 right,
# 4 down, 8 left); a lone piece (mask 0) is a short bit across.
def strip(base, mask, w, c, edge)
  t = base
  lo = (T - w) / 2
  hi = lo + w
  arms = mask == 0 ? 10 : mask
  t.rect(lo - 1, lo - 1, w + 2, w + 2, edge)
  t.rect(lo - 1, 0, w + 2, hi, edge) if arms & 1 != 0
  t.rect(lo, lo - 1, T - lo, w + 2, edge) if arms & 2 != 0
  t.rect(lo - 1, lo, w + 2, T - lo, edge) if arms & 4 != 0
  t.rect(0, lo - 1, hi, w + 2, edge) if arms & 8 != 0
  t.rect(lo, lo, w, w, c)
  t.rect(lo, 0, w, hi, c) if arms & 1 != 0
  t.rect(lo, lo, T - lo, w, c) if arms & 2 != 0
  t.rect(lo, lo, w, T - lo, c) if arms & 4 != 0
  t.rect(0, lo, hi, w, c) if arms & 8 != 0
  t
end

def road(mask)
  t = strip(plain, mask, 8, ROAD, ROAD2)
  m = mask == 0 ? 10 : mask
  # the yellow middle line, along the road
  (0...T).step(4) { |k| t.rect(k, 7, 2, 1, ROADL) } if m & 10 == 10 && m & 5 == 0
  (0...T).step(4) { |k| t.rect(7, k, 1, 2, ROADL) } if m & 5 == 5 && m & 10 == 0
  t
end

def river(mask)
  t = strip(plain, mask, 10, WATER, BANK)
  [[5, 6], [9, 9], [6, 10]].each { |x, y| t.set(x, y, WATER2); t.set(x + 1, y, WATER2) }
  t
end

sheet = ChunkyPNG::Image.new(T * 16, T * 3, C::TRANSPARENT)
put = lambda do |tile, n|
  ox = (n % 16) * T
  oy = (n / 16) * T
  tile.px.each_with_index do |c, i|
    next if c.nil?
    q = RGB332.round(c)
    sheet[ox + i % T, oy + i / T] = q if q
  end
end

row0 = [plain, wasteland, forest, mountain,
        city(0), city(1), city(2), factory(0), factory(1), factory(2),
        hq(1), hq(2), cursor]
row0.each_with_index { |t, i| put.call(t, i) }
16.times { |m| put.call(road(m), 16 + m) }
16.times { |m| put.call(river(m), 32 + m) }
sheet.save(OUT)
puts "wrote #{OUT} (#{File.size(OUT)} bytes)"
