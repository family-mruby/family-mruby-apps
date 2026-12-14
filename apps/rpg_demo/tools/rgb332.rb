# Shared by the baking tools: colours rounded to the screen's RGB332.
#
# Pixel art has few colours, so this rounds to the nearest (no dither).
#
# A see-through pixel stays see-through in the baked PNG: the board loads it
# as RGB332 0x01, and the game makes its images with key 0x01 (KEY in
# engine/view.rb). So a colour that rounds to 0x01 itself (a dark navy) is
# moved to the next one, NOT_KEY; black stays black.
require "chunky_png"

module RGB332
  NOT_KEY = ChunkyPNG::Color.rgb(0, 36, 85)  # r0 g1 b1, beside the key's r0 g0 b1
  BLACK = ChunkyPNG::Color.rgb(0, 0, 0)
  CLEAR = ChunkyPNG::Color::TRANSPARENT

  # A ChunkyPNG colour -> the nearest RGB332 colour (never the key 0x01),
  # or nil if see-through.
  def self.round(c)
    return nil if ChunkyPNG::Color.a(c) < 128
    # Near-black greys (the dungeon's void is 23,23,23) would round to an
    # olive (36,36,0); black reads truer.
    return BLACK if ChunkyPNG::Color.r(c) < 32 && ChunkyPNG::Color.g(c) < 32 && ChunkyPNG::Color.b(c) < 32
    r =(ChunkyPNG::Color.r(c) * 7 / 255.0).round
    g = (ChunkyPNG::Color.g(c) * 7 / 255.0).round
    b = (ChunkyPNG::Color.b(c) * 3 / 255.0).round
    return NOT_KEY if r == 0 && g == 0 && b == 1
    ChunkyPNG::Color.rgb(r * 255 / 7, g * 255 / 7, b * 255 / 3)
  end

  # A new sheet, see-through everywhere.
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
