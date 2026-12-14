# Bake the people and the monsters into the sheets the game loads.
#
#   ruby apps/rpg_demo/tools/bake_gfx.rb
#
# Writes apps/rpg_demo/scenario/gfx/ (the tiles are baked by make_maps.rb):
#
#   chars.png     one row per look of scenario/game.json "looks", in that order;
#                 8 cells of 16x24: down, up, left, right, two steps each.
#                 The game loads it as one image and shows a cell of it per
#                 sprite (SpriteInstance#source_rect=). The figure stands on
#                 the cell's bottom; its head pokes above its square.
#   monsters.png  the fronts of scenario/monsters.json's monsters, 64x64,
#                 MON_COLS to a row, in its order (the big ones left out)
#   big.png       its big ones (bosses), drawn twice the size, 128x128, in a row
#
# Colours and see-through pixels are rgb332.rb's. PC only (chunky_png).
require "json"
require_relative "rgb332"

APP = File.expand_path("..", __dir__)
ART = File.join(APP, "art")
OUT = File.join(APP, "scenario", "gfx")

DIRS = [0, 4, 6, 2].freeze # rows of a Puny sheet: down, up, left, right
STEPS = [1, 3].freeze      # the walking columns used: one foot, the other
CELL = 32                  # a Puny sheet's cell
CHAR_W = 16
CHAR_H = 24
CHAR_X = 8                 # the figure's columns within a cell (x 8..23)
CHAR_FOOT = 23             # its lowest row (the head starts at y 3 to 9)
MON = 64
MON_COLS = 8

def png(path) = ChunkyPNG::Image.from_file(path)

def save(img, name)
  path = File.join(OUT, name)
  img.save(path, :best_compression)
  puts "wrote #{path} (#{img.width}x#{img.height}, #{File.size(path)} bytes)"
end

def bake_chars(looks)
  out = RGB332.sheet(CHAR_W * DIRS.size * STEPS.size, CHAR_H * looks.size)
  looks.each_with_index do |name, row|
    src = png(File.join(ART, "characters", "#{name}.png"))
    DIRS.each_with_index do |srow, d|
      STEPS.each_with_index do |col, f|
        RGB332.blit(src, col * CELL + CHAR_X, srow * CELL + CHAR_FOOT + 1 - CHAR_H, CHAR_W, CHAR_H,
                    out, (d * STEPS.size + f) * CHAR_W, row * CHAR_H)
      end
    end
  end
  save(out, "chars.png")
end

def monster_png(pic)
  src = png(File.join(ART, "monsters", "#{pic}.png"))
  abort "#{pic} is not #{MON}x#{MON}" unless src.width == MON && src.height == MON
  src
end

# The monsters of scenario/monsters.json, in its order: the small ones to
# monsters.png, the big ones (bosses) at twice the size to big.png, a row each.
def bake_monsters(list)
  small = list.reject { |m| m["big"] }
  big = list.select { |m| m["big"] }
  rows = (small.size + MON_COLS - 1) / MON_COLS
  out = RGB332.sheet(MON * MON_COLS, MON * rows)
  small.each_with_index do |m, i|
    RGB332.blit(monster_png(m["pic"]), 0, 0, MON, MON, out, (i % MON_COLS) * MON, (i / MON_COLS) * MON)
  end
  save(out, "monsters.png")
  return if big.empty?
  out = RGB332.sheet(MON * 2 * big.size, MON * 2)
  big.each_with_index do |m, i|
    twice = monster_png(m["pic"]).resample_nearest_neighbor(MON * 2, MON * 2)
    RGB332.blit(twice, 0, 0, MON * 2, MON * 2, out, i * MON * 2, 0)
  end
  save(out, "big.png")
end

game = JSON.parse(File.read(File.join(APP, "scenario", "game.json")))
Dir.mkdir(OUT) unless Dir.exist?(OUT)
bake_chars(game["looks"])
bake_monsters(JSON.parse(File.read(File.join(APP, "scenario", "monsters.json")))["monsters"])
