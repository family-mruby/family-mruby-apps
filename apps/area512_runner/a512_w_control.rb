# Widget: button, checkbox, radio, toggle, spinner (AREA512 draw/control.c).

Area512.need("a512_w_base")

class Widget
  def self.button(sp, x, y, w, label, focused)
    sp.fill_rect(x, y, w, 15, theme_box) if focused
    sp.rect(x, y, w, 15, focused ? theme_selected : theme_border)
    sp.text(x + (w - text_width(sp, label)) / 2, _vc(y, 15), label, _focus_color(focused))
    nil
  end

  def self.checkbox(sp, x, y, label, checked, focused)
    sp.rect(x, y + 1, 9, 9, focused ? theme_selected : theme_border)
    sp.fill_rect(x + 2, y + 3, 5, 5, theme_selected) if checked
    sp.text(x + 13, y, label, _focus_color(focused))
    nil
  end

  def self.radio(sp, x, y, label, selected, focused)
    sp.circle(x + 4, y + 5, 4, focused ? theme_selected : theme_border)
    sp.fill_circle(x + 4, y + 5, 2, theme_selected) if selected
    sp.text(x + 13, y, label, _focus_color(focused))
    nil
  end

  def self.toggle(sp, x, y, on, focused)
    sp.rect(x, y, 24, 11, focused ? theme_selected : theme_border)
    sp.fill_rect(x + (on ? 13 : 2), y + 2, 9, 7, on ? theme_selected : theme_border)
    nil
  end

  def self.spinner(sp, x, y, w, text, focused)
    ac = focused ? theme_selected : theme_border
    sp.text(x, y, "<", ac)
    sp.text(x + w - 6, y, ">", ac)
    sp.text(x + (w - text_width(sp, text)) / 2, y, text, _focus_color(focused))
    nil
  end
end
