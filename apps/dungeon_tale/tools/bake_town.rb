# Bake the town's picture from tiles.
#
#   ruby apps/dungeon_tale/tools/bake_town.rb
#
# Reads apps/dungeon_tale/art/town/town.json: a map of letters, each a
# stack of tiles (art/town/<name>.png, bottom first), laid at (x, y) on a
# width x height picture. Writes apps/dungeon_tale/scenario/gfx/town.png in the
# screen's colours (rgb332.rb). Runs on the PC only (chunky_png).
require "json"
require_relative "rgb332"

APP = File.expand_path("..", __dir__)
DIR = File.join(APP, "art", "town")

spec = JSON.parse(File.read(File.join(DIR, "town.json")))
size = spec["tile"]
out = ChunkyPNG::Image.new(spec["width"], spec["height"], ChunkyPNG::Color::BLACK)
tiles = Hash.new { |h, name| h[name] = ChunkyPNG::Image.from_file(File.join(DIR, "#{name}.png")) }

spec["map"].each_with_index do |row, ty|
  row.each_char.with_index do |ch, tx|
    stack = spec["legend"].fetch(ch) { abort "no legend for #{ch.inspect}" }
    stack.each do |name|
      img = tiles[name]
      size.times do |y|
        size.times do |x|
          px = spec["x"] + tx * size + x
          py = spec["y"] + ty * size + y
          next unless px >= 0 && py >= 0 && px < out.width && py < out.height
          c = RGB332.round(img[x, y])
          out[px, py] = c if c
        end
      end
    end
  end
end

path = File.join(APP, "scenario", "gfx", "town.png")
out.save(path, :best_compression)
puts "wrote #{path} (#{out.width}x#{out.height}, #{File.size(path)} bytes)"
