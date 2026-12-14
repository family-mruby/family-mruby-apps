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
#   monsters.png  the monsters' fronts, 64x64, MON_COLS to a row, m01 first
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
MON = 64
MON_COUNT = 56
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
        RGB332.blit(src, col * CELL + CHAR_X, srow * CELL + CELL - CHAR_H, CHAR_W, CHAR_H,
                    out, (d * STEPS.size + f) * CHAR_W, row * CHAR_H)
      end
    end
  end
  save(out, "chars.png")
end

def bake_monsters
  rows = (MON_COUNT + MON_COLS - 1) / MON_COLS
  out = RGB332.sheet(MON * MON_COLS, MON * rows)
  MON_COUNT.times do |i|
    src = png(File.join(ART, "monsters", format("m%02d.png", i + 1)))
    abort "m#{i + 1} is not #{MON}x#{MON}" unless src.width == MON && src.height == MON
    RGB332.blit(src, 0, 0, MON, MON, out, (i % MON_COLS) * MON, (i / MON_COLS) * MON)
  end
  save(out, "monsters.png")
end

game = JSON.parse(File.read(File.join(APP, "scenario", "game.json")))
Dir.mkdir(OUT) unless Dir.exist?(OUT)
bake_chars(game["looks"])
bake_monsters
