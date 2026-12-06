# AREA512 Sprite: an off-screen sprite that holds its pixels. Read by the
# core (area512.rb) on the first Sprite.new (Display, BandedSprite and the
# drawing primitives, Area512::Draw, are in the core). QuaternarySprite
# (a512_quaternary.rb) builds on the Box module here.

# The core's stub of Sprite.new gives way to Class#new.
Sprite.singleton_class.__send__(:remove_method, :new)

module Area512
  # A sprite that holds its pixels, as on AREA512: an RGB332 sprite image on
  # the graphics side (the pixels never enter the VM). Drawing goes into the
  # image (cut at its edges by the image itself); push stamps it on the
  # window, cut to the 240x135 screen.
  #
  # The image keys out one colour, @key, which is the colour of the last
  # fill of the whole sprite (black to begin with, the colour a new sprite
  # has). So:
  # - push(x, y): the screen area is filled with @key first, then the
  #   image is stamped; the result is the whole sprite, exactly.
  # - push(x, y, t) with t's colour == @key: the image is stamped; exact.
  # - push(x, y, t) with another colour that the sprite has not drawn since
  #   its last whole fill: nothing to leave out, so as push(x, y); exact.
  # - push(x, y, t) with another colour that it has drawn: the image cannot
  #   key out a second colour, so those pixels are drawn (logged once).
  module Box
    include Draw

    def _make(w, h, font_size)
      Area512.font_key(font_size)   # checks the size
      @width = w
      @height = h
      @dx = 0
      @dy = 0
      @_font_size = font_size
      @img = nil
      @used = "\0" * 32
      c = _c332(_initial_color)
      _rekey(c)
      raise RuntimeError, "failed to allocate sprite" unless @img
      fill_rect(0, 0, w, h, _initial_color)
    end

    # A fresh image that keys out colour c (the previous one is let go of).
    def _rekey(c)
      g = Area512.gfx
      g.delete_sprite_image(@img) if @img
      id = g.create_sprite_image(@width, @height, c, true)
      @img = id && id > 0 ? id : nil
      @key = c
    end

    # Drawing goes into the image; which colours were drawn is kept (a bit
    # each) for push.
    def _begin(color)
      return nil unless @img
      c = _c332(color)
      @used.setbyte(c >> 3, @used.getbyte(c >> 3) | (1 << (c & 7)))
      Area512.gfx.set_sprite_image_target(@img)
      c
    end

    def _end
      Area512.gfx.set_sprite_image_target(0)
      self
    end

    # The image has a face of its own (the canvas's is not touched).
    def _face
      k = Area512.font_key(@_font_size)
      Area512.gfx.set_font_raw(k[0], k[1])
    end

    # A fill of the whole sprite hides all before it: the image is keyed
    # to its colour from here on.
    def fill_rect(x, y, w, h, color)
      return self unless @img
      if x <= 0 && y <= 0 && x + w >= @width && y + h >= @height
        c = _c332(color)
        _rekey(c) unless c == @key
        return self unless @img
        @used = "\0" * 32
      end
      super
    end

    # tc: the RGB332 colour to leave out, or nil.
    def _push(x, y, tc)
      return self unless @img
      g = Area512.gfx
      sw = Area512::SCREEN_W
      sh = Area512::SCREEN_H
      ox = Area512.ox
      oy = Area512.oy
      if tc.nil? || (tc != @key && (@used.getbyte(tc >> 3) & (1 << (tc & 7))) == 0)
        x0 = x < 0 ? 0 : x
        y0 = y < 0 ? 0 : y
        x1 = x + @width > sw ? sw : x + @width
        y1 = y + @height > sh ? sh : y + @height
        return self if x1 <= x0 || y1 <= y0
        g.fill_rect(ox + x0, oy + y0, x1 - x0, y1 - y0, @key)
      elsif tc != @key && !@warned
        @warned = true
        Log.info("area512: Sprite#push leaves out only the colour of the last whole fill")
      end
      g.draw_tile_scaled_raw(@img, 0, 0, @width, @height, ox + x, oy + y, 1, ox, oy, sw, sh)
      g.present
      self
    end

    def delete
      img = @img
      @img = nil
      a = Area512.app
      a.gfx.delete_sprite_image(img) if img && a && a.running? && a.gfx
      nil
    end
  end
end

# An off-screen sprite with its own pixels (RGB888 colours, cut to RGB332).
class Sprite
  include Area512::Box

  def initialize(w, h, font_size = 10)
    _make(w, h, font_size)
  end

  def _initial_color
    0x000000
  end

  def _c332(color)
    Area512.color(color)
  end

  def push(x, y, transparent = nil)
    _push(x, y, transparent.nil? ? nil : Area512.color(transparent))
  end
end
