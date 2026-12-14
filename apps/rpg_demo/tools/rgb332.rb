# Shared by the baking tools: colours rounded to the screen's RGB332.
#
# Pixel art has few colours, so this rounds to the nearest (no dither).
#
# The see-through colour is 0x00, pure black: the board's sprites leave out
# colour 0 whatever key their image was made with, and TileSheet makes its
# images with key 0 as well. So a baked sheet is opaque everywhere: a
# see-through pixel is written as pure black, and a pixel that really is
# black becomes NEAR_BLACK (r1 g0 b0, the darkest colour left, which reads
# as black). A ground tile must have no see-through pixel at all: TileRing
# does not clear a square before stamping it.
require "chunky_png"

module RGB332
  NEAR_BLACK = ChunkyPNG::Color.rgb(36, 0, 0)
  CLEAR = ChunkyPNG::Color.rgb(0, 0, 0)

  # A ChunkyPNG colour -> the nearest RGB332 colour (never pure black),
  # or nil if see-through.
  def self.round(c)
    return nil if ChunkyPNG::Color.a(c) < 128
    r = (ChunkyPNG::Color.r(c) * 7 / 255.0).round
    g = (ChunkyPNG::Color.g(c) * 7 / 255.0).round
    b = (ChunkyPNG::Color.b(c) * 3 / 255.0).round
    return NEAR_BLACK if r == 0 && g == 0 && b <= 1
    ChunkyPNG::Color.rgb(r * 255 / 7, g * 255 / 7, b * 255 / 3)
  end

  # A new sheet, see-through (black) everywhere.
  def self.sheet(w, h) = ChunkyPNG::Image.new(w, h, CLEAR)

  # Copy a w x h block of src at (sx, sy) to dst at (dx, dy), rounded.
  # See-through pixels leave dst as it was.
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
