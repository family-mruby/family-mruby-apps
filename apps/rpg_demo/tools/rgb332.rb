# Shared by the baking tools: a colour rounded to the screen's RGB332.
#
# Pixel art has few colours, so this rounds to the nearest (no dither).
# A pixel with alpha below 128 is see-through (nil), and 0x01, the
# see-through colour of the device's images, is never used.
# (A copy of dungeon_tale's; apps do not share files.)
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

  # Copy a w x h block of src at (sx, sy) to dst at (dx, dy), rounded.
  def self.blit(src, sx, sy, w, h, dst, dx, dy)
    y = 0
    while y < h
      x = 0
      while x < w
        c = round(src[sx + x, sy + y])
        dst[dx + x, dy + y] = c if c
        x += 1
      end
      y += 1
    end
  end
end
