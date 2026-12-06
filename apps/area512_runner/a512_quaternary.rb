# AREA512 'area512-quaternary-sprite': QuaternarySprite, a sprite of 4-bit
# palette indices whose palette is the theme's six colours, taken when the
# sprite is made (components/area512/mrbgems/picoruby-area512-quaternary-
# sprite). Here it is the same pixel box as Sprite (a512_sprite.rb), drawn
# in the palette's colours; the indices are checked as there.
#
# Not carried over: the theme's CRT look (crt=on in /etc/theme, the bloom
# and stripes of area512_hal/gfx/area512_quaternary_crt.cpp). The theme key
# is ignored and sprites are pushed plain, as AREA512 does with crt off
# (its default).
#
# The core reads a512_sprite (the Box) first; the theme is in the core.

QuaternarySprite.singleton_class.__send__(:remove_method, :new)

class QuaternarySprite
  include Area512::Box

  def initialize(w, h, font_size = 10)
    # The palette: the theme colours in index order (the constants are set
    # in the core, area512.rb).
    @pal = [Widget.theme_background, Widget.theme_text, Widget.theme_emphasis,
            Widget.theme_border, Widget.theme_selected, Widget.theme_box]
    _make(w, h, font_size)
  end

  def _initial_color
    BACKGROUND_COLOR_INDEX
  end

  def _c332(index)
    raise TypeError, "expected Integer" unless index.is_a?(Integer)
    unless index >= 0 && index < 6
      raise ArgumentError, "expected a QuaternarySprite color index constant"
    end
    Area512.color(@pal[index])
  end

  def push(x, y, transparent_index = nil)
    _push(x, y, transparent_index.nil? ? nil : _c332(transparent_index))
  end
end
