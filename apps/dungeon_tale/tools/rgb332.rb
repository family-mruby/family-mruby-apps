# Shared by the baking tools: a colour rounded to the screen's RGB332.
#
# Pixel art has few colours, so this rounds to the nearest (no dither).
# A pixel with alpha below 128 is see-through (nil), and 0x01, the
# see-through colour of the device's images, is never used.
require "chunky_png"

module RGB332
  # A ChunkyPNG colour -> the nearest RGB332 colour, or nil if see-through.
  def self.round(c)
    return nil if ChunkyPNG::Color.a(c) < 128
    r = (ChunkyPNG::Color.r(c) * 7 / 255.0).round
    g = (ChunkyPNG::Color.g(c) * 7 / 255.0).round
    b = (ChunkyPNG::Color.b(c) * 3 / 255.0).round
    b = 0 if r == 0 && g == 0 && b == 1
    ChunkyPNG::Color.rgb(r * 255 / 7, g * 255 / 7, b * 255 / 3)
  end
end
