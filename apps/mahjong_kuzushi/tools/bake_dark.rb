#!/usr/bin/env ruby
# frozen_string_literal: true

# Mahjong Kuzushi: makes data/tiles_dark.png, the tiles that cannot go when the
# light is on: data/tiles_river.png (which stays as it is) in darker colours.
# Runs on the PC, needs chunky_png: ruby apps/mahjong_kuzushi/tools/bake_dark.rb

require "chunky_png"

DIR = File.expand_path("../data", __dir__)
C = ChunkyPNG::Color
KEY = C.rgb(255, 0, 255)
i = ChunkyPNG::Image.from_file("#{DIR}/tiles_river.png")
i.pixels.map! do |c|
  next KEY if c == KEY
  r, g, b = C.to_truecolor_bytes(c).map { |v| v * 56 / 100 }
  C.rgb((r * 7 / 255.0).round * 255 / 7, (g * 7 / 255.0).round * 255 / 7, (b * 3 / 255.0).round * 255 / 3)
end
i.save("#{DIR}/tiles_dark.png", color_mode: ChunkyPNG::COLOR_INDEXED, bit_depth: 8)
puts "tiles_dark.png #{i.width}x#{i.height} #{File.size("#{DIR}/tiles_dark.png")} bytes"
