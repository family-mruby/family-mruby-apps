# AREA512 Sprite: an off-screen sprite that holds its pixels. Read by the
# core (area512.rb) on the first Sprite.new. Its drawing methods are the
# firmware's (Area512::Draw); QuaternarySprite (a512_quaternary.rb) builds
# on the Box module here.

# The core's stub of Sprite.new gives way to Class#new.
Sprite.singleton_class.__send__(:remove_method, :new)

module Area512
  # A sprite that holds its pixels, as on AREA512: an RGB332 sprite image on
  # the graphics side (the pixels never enter the VM). Drawing goes into the
  # image (cut at its edges by the image itself); push stamps it on the
  # window, cut to the 240x135 screen. The colour the image leaves out is
  # set for each push: none for push(x, y), the given one for push(x, y, t).
  module Box
    include Draw

    def _make(w, h, font_size)
      Area512.font_key(font_size)   # checks the size
      @width = w
      @height = h
      @dx = 0
      @dy = 0
      @_font_size = font_size
      id = Area512.gfx.create_sprite_image(w, h, 0, true)
      @img = id && id > 0 ? id : nil
      raise RuntimeError, "failed to allocate sprite" unless @img
      @key = 0   # the RGB332 colour the image leaves out now; nil: none
      fill_rect(0, 0, w, h, _initial_color)
    end

    # tc: the RGB332 colour to leave out, or nil.
    def _push(x, y, tc)
      return self unless @img
      g = Area512.gfx
      if tc != @key
        g.set_sprite_image_transparent(@img, tc || 0, !tc.nil?)
        @key = tc
      end
      ox = Area512.ox
      oy = Area512.oy
      g.draw_tile_scaled_raw(@img, 0, 0, @width, @height, ox + x, oy + y, 1, ox, oy,
                             Area512::SCREEN_W, Area512::SCREEN_H)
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

  def push(x, y, transparent = nil)
    _push(x, y, transparent.nil? ? nil : Area512.color(transparent))
  end
end
