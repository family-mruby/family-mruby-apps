# Bake the art into the sheets the game loads, in the screen's colours.
#
#   ruby apps/rpg_demo/tools/bake_gfx.rb
#
# Reads apps/rpg_demo/art/ and writes apps/rpg_demo/scenario/gfx/:
#
#   world.png     the Puny World tileset, empty rows at the bottom cut off (16x16 tiles)
#   dungeon.png   the Puny Dungeon tileset (16x16 tiles)
#   chars.png     one row per character (CHARS order), 16 cells of 16x24:
#                 directions down, up, left, right (DIRS), 4 walking frames each.
#                 The figure stands on the cell's bottom; its head pokes above a tile.
#   monsters.png  the monsters' fronts, 64x64, MON_COLS to a row, m01 first
#
# Runs on the PC only (chunky_png). The sheets hold every tile for now;
# once the maps exist (step 1) they will keep only the tiles in use.
require_relative "rgb332"

APP = File.expand_path("..", __dir__)
ART = File.join(APP, "art")
OUT = File.join(APP, "scenario", "gfx")

TILE = 16
CHARS = %w[Warrior-Blue Warrior-Red Soldier-Blue Soldier-Red Soldier-Yellow
           Mage-Cyan Mage-Red Archer-Green Archer-Purple Character-Base].freeze
DIRS = [0, 4, 6, 2].freeze # rows of a Puny sheet: down, up, left, right
FRAMES = 4                 # walking frames: the first four columns
CELL = 32                  # a Puny sheet's cell
CHAR_W = 16
CHAR_H = 24
CHAR_X = 8                 # the figure's columns within a cell (x 8..23)
MON = 64
MON_COUNT = 56
MON_COLS = 8

def png(path) = ChunkyPNG::Image.from_file(path)

def blank(w, h) = ChunkyPNG::Image.new(w, h, ChunkyPNG::Color::TRANSPARENT)

def save(img, name)
  path = File.join(OUT, name)
  img.save(path, :best_compression)
  puts "wrote #{path} (#{img.width}x#{img.height}, #{File.size(path)} bytes)"
end

# The height down to the last 16-px row with anything in it.
def used_height(img)
  y = img.height - 1
  y -= 1 while y >= 0 && (0...img.width).all? { |x| ChunkyPNG::Color.a(img[x, y]) < 128 }
  (y / TILE + 1) * TILE
end

def bake_tiles(src_name, out_name)
  src = png(File.join(ART, src_name))
  out = blank(src.width, used_height(src))
  RGB332.blit(src, 0, 0, out.width, out.height, out, 0, 0)
  save(out, out_name)
end

def bake_chars
  out = blank(CHAR_W * DIRS.size * FRAMES, CHAR_H * CHARS.size)
  CHARS.each_with_index do |name, row|
    src = png(File.join(ART, "characters", "#{name}.png"))
    DIRS.each_with_index do |srow, d|
      FRAMES.times do |f|
        RGB332.blit(src, f * CELL + CHAR_X, srow * CELL + CELL - CHAR_H, CHAR_W, CHAR_H,
                    out, (d * FRAMES + f) * CHAR_W, row * CHAR_H)
      end
    end
  end
  save(out, "chars.png")
end

def bake_monsters
  rows = (MON_COUNT + MON_COLS - 1) / MON_COLS
  out = blank(MON * MON_COLS, MON * rows)
  MON_COUNT.times do |i|
    src = png(File.join(ART, "monsters", format("m%02d.png", i + 1)))
    abort "m#{i + 1} is not #{MON}x#{MON}" unless src.width == MON && src.height == MON
    RGB332.blit(src, 0, 0, MON, MON, out, (i % MON_COLS) * MON, (i / MON_COLS) * MON)
  end
  save(out, "monsters.png")
end

Dir.mkdir(OUT) unless Dir.exist?(OUT)
bake_tiles("world/punyworld-overworld-tileset.png", "world.png")
bake_tiles("dungeon/punyworld-dungeon-tileset.png", "dungeon.png")
bake_chars
bake_monsters
