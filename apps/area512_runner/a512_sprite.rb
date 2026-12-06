# AREA512 'area512-sprite': Display, Sprite and BandedSprite.
# Read by the core (area512.rb) on require 'area512-sprite' or on the first
# use of one of these classes.

# The core's stubs of Sprite.new and BandedSprite.new give way to Class#new.
Sprite.singleton_class.__send__(:remove_method, :new)
BandedSprite.singleton_class.__send__(:remove_method, :new)

module Area512
  # Drawing primitives shared by Sprite and BandedSprite. (dx, dy) is where
  # the sprite's (0, 0) lands on the 240x135 screen.
  module Draw
    def fill(color)
      fill_rect(0, 0, @w, @h, color)
    end

    def pixel(x, y, color)
      _op([:fill_rect, x, y, 1, 1, color])
    end

    def line(x0, y0, x1, y1, color)
      _op([:draw_line, x0, y0, x1, y1, color])
    end

    def rect(x, y, w, h, color)
      _op([:draw_rect, x, y, w, h, color])
    end

    def fill_rect(x, y, w, h, color)
      _op([:fill_rect, x, y, w, h, color])
    end

    def circle(x, y, r, color)
      _op([:draw_circle, x, y, r, color])
    end

    def fill_circle(x, y, r, color)
      _op([:fill_circle, x, y, r, color])
    end

    # The font size is kept with the command: Widget changes it for a
    # while (big_text, splash).
    def text(x, y, str, color)
      _op([:text, x, y, str.to_s, @font_size, color])
    end

    def width
      @w
    end

    def height
      @h
    end

    # The efont size text is drawn in (Widget switches to 24 and back).
    def _font_size
      @font_size
    end

    def _font_size=(size)
      @font_size = size
    end

    def delete
      @ops = nil
      nil
    end

    # Run one drawing command on the screen with its origin at (dx, dy).
    # Text is cut to the columns x0...x1 of the 240x135 screen: the canvas
    # would wrap a line that runs past its edge, where AREA512 cuts it.
    def _run(op, dx, dy, x0 = 0, x1 = Area512::SCREEN_W)
      g = Area512.gfx
      kind = op[0]
      if kind == :text
        Area512.font(op[4])
        str = op[3]
        x = op[1] + dx - Area512.ox
        str, x = Area512.cut_text(str, x, op[4], x0, x1) if x < x0 || x + Area512.text_width(str, op[4]) > x1
        g.draw_text(x + Area512.ox, op[2] + dy, str, Area512.color(op[5])) if str
      elsif kind == :fill_rect
        g.fill_rect(op[1] + dx, op[2] + dy, op[3], op[4], Area512.color(op[5]))
      elsif kind == :draw_rect
        g.draw_rect(op[1] + dx, op[2] + dy, op[3], op[4], Area512.color(op[5]))
      elsif kind == :draw_line
        g.draw_line(op[1] + dx, op[2] + dy, op[3] + dx, op[4] + dy, Area512.color(op[5]))
      elsif kind == :draw_circle
        g.draw_circle(op[1] + dx, op[2] + dy, op[3], Area512.color(op[4]))
      elsif kind == :fill_circle
        g.fill_circle(op[1] + dx, op[2] + dy, op[3], Area512.color(op[4]))
      end
    end
  end
end

module Area512
  # The part of str (drawn at x) that lies within x0...x1, whole characters
  # only: [str, x], or nil when nothing is left.
  def self.cut_text(str, x, size, x0, x1)
    s = 0
    n = str.bytesize
    while s < n && x < x0
      e = s + 1
      e += 1 while e < n && (str.getbyte(e) & 0xC0) == 0x80
      x += text_width(str.byteslice(s, e - s), size)
      s = e
    end
    e = s
    w = x
    while e < n
      f = e + 1
      f += 1 while f < n && (str.getbyte(f) & 0xC0) == 0x80
      cw = text_width(str.byteslice(e, f - e), size)
      break if w + cw > x1
      w += cw
      e = f
    end
    return nil if e <= s
    [str.byteslice(s, e - s), x]
  end
end

class Display
  def self.width
    Area512::SCREEN_W
  end

  def self.height
    Area512::SCREEN_H
  end

  def self.screen_width
    Area512::SCREEN_W
  end

  def self.screen_height
    Area512::SCREEN_H
  end

  def self.full_screen
    nil
  end

  def self.fill_screen(color)
    a = Area512.app
    return nil unless a && a.running? && a.gfx
    g = a.gfx
    g.fill_rect(Area512.ox, Area512.oy, Area512::SCREEN_W, Area512::SCREEN_H, Area512.color(color))
    g.present
    nil
  end

  def self.brightness=(v)
    v
  end

  def self.console
    nil
  end
end

# An off-screen sprite. The commands are kept and drawn at push time, at
# the place push names (no pixel buffer: the canvas is the window's).
class Sprite
  include Area512::Draw

  def initialize(w, h, font_size = 12)
    @w = w
    @h = h
    @font_size = font_size
    @ops = []
  end

  def _op(op)
    return self unless @ops
    kind = op[0]
    if kind == :fill_rect
      # Cut to the sprite (what the pixel buffer would hold).
      x = op[1]
      y = op[2]
      x2 = x + op[3]
      y2 = y + op[4]
      x = 0 if x < 0
      y = 0 if y < 0
      x2 = @w if x2 > @w
      y2 = @h if y2 > @h
      return self if x2 <= x || y2 <= y
      if x == 0 && y == 0 && x2 == @w && y2 == @h
        @ops = []   # a fill of the whole sprite hides everything before it
      end
      op = [:fill_rect, x, y, x2 - x, y2 - y, op[5]]
    elsif kind == :text
      return self if op[1] >= @w || op[2] >= @h
    end
    @ops << op
    self
  end

  def push(x, y, transparent = nil)
    return self unless @ops
    tc = transparent
    dx = Area512.ox + x
    dy = Area512.oy + y
    x0 = x < 0 ? 0 : x
    x1 = x + @w
    x1 = Area512::SCREEN_W if x1 > Area512::SCREEN_W
    Area512.forget_font
    i = 0
    n = @ops.size
    while i < n
      op = @ops[i]
      # The transparent colour is not drawn (approximation: per command,
      # not per pixel).
      col = op[op.size - 1]
      _run(op, dx, dy, x0, x1) unless tc && col == tc
      i += 1
    end
    Area512.gfx.present
    self
  end
end

# AREA512 draws the screen one band of rows at a time to save RAM:
#   while sp.draw; render; end
# Here the canvas holds the whole screen, so there is a single band: the
# first draw opens it (true), the second presents it (false).
class BandedSprite
  include Area512::Draw

  def initialize(font_size = 12)
    @w = Area512::SCREEN_W
    @h = Area512::SCREEN_H
    @font_size = font_size
    @open = false
  end

  def _op(op)
    _run(op, Area512.ox, Area512.oy)
    self
  end

  def draw
    if @open
      @open = false
      Area512.gfx.present
      return false
    end
    Area512.forget_font
    @open = true
    true
  end

  def region_top
    0
  end

  def region_bottom
    @h
  end

  def delete
    nil
  end
end
