# Bake the monsters' pictures into one strip.
#
#   ruby apps/dungeon_tale/tools/bake_monsters.rb
#
# Reads apps/dungeon_tale/scenario/monsters.json; for each monster, takes
# art/monsters/<id>.png (SIZE x SIZE) and puts it at x = sprite * SIZE in
# apps/dungeon_tale/scenario/gfx/monsters.png, in the screen's colours (rgb332.rb).
# Runs on the PC only (chunky_png).
require "json"
require_relative "rgb332"

APP = File.expand_path("..", __dir__)
SIZE = 32

monsters = JSON.parse(File.read(File.join(APP, "scenario", "monsters.json")))
count = monsters.values.map { |m| m["sprite"] }.max + 1
out = ChunkyPNG::Image.new(SIZE * count, SIZE, ChunkyPNG::Color::TRANSPARENT)

taken = {}
monsters.each do |id, m|
  n = m["sprite"]
  abort "sprite #{n} used twice (#{taken[n]}, #{id})" if taken[n]
  taken[n] = id
  img = ChunkyPNG::Image.from_file(File.join(APP, "art", "monsters", "#{id}.png"))
  abort "#{id}.png is not #{SIZE}x#{SIZE}" unless img.width == SIZE && img.height == SIZE
  SIZE.times do |y|
    SIZE.times do |x|
      c = RGB332.round(img[x, y])
      out[n * SIZE + x, y] = c if c
    end
  end
end

path = File.join(APP, "scenario", "gfx", "monsters.png")
out.save(path, :best_compression)
puts "wrote #{path} (#{out.width}x#{out.height}, #{File.size(path)} bytes)"
