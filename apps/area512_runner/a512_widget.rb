# AREA512 Widget: the fixed colours (the palette from before the theme) and
# the layout sizes. A group of Widget's methods (the theme colours and the
# group table are in the core, area512.rb), read on the first call to one
# of these.

class Widget
  class << self
    attr_reader :bg, :amber, :dim, :gold, :dark, :char_width, :row_height,
                :header_height, :body_top, :body_bottom, :body_height
  end
  @bg = 0x000000
  @amber = 0xF5972D
  @dim = 0xCFA45F
  @gold = 0xFFD966
  @dark = 0x241604
  @char_width = 6
  @row_height = ROW_H
  @header_height = HEADER_H
  @body_top = HEADER_H + 3
  @body_bottom = HEIGHT - 16
  @body_height = @body_bottom - @body_top + 1
end
