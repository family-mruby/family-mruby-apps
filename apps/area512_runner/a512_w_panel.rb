# Widget: panel, titled_panel, toast, splash (AREA512 draw/panel.c).

Area512.need("a512_w_base")

class Widget
  def self.panel(sp, x, y, w, h)
    return nil if w <= 0 || h <= 0
    sp.fill_rect(x, y, w, h, theme_box)
    sp.rect(x, y, w, h, theme_border)
    nil
  end

  def self.titled_panel(sp, x, y, w, h, title)
    panel(sp, x, y, w, h)
    sp.text(x + 4, _vc(y, 15), clip(sp, title, w - 8), theme_emphasis)
    sp.line(x, y + 14, x + w - 1, y + 14, theme_border)
    nil
  end

  def self.toast(sp, message)
    w = text_width(sp, message) + 16
    w = WIDTH - 16 if w > WIDTH - 16
    x = (WIDTH - w) / 2
    y = HEIGHT - 34
    panel(sp, x, y, w, 18)
    sp.text(x + 8, _vc(y, 18), clip(sp, message, w - 16), theme_emphasis)
    nil
  end

  def self.splash(sp, title, subtitle = "")
    cy = HEIGHT / 2
    sp.fill(theme_background)
    sp._font_size = 24
    text_center(sp, cy - 18, title, theme_emphasis)
    sp._font_size = 12   # as AREA512: back to 12, not to what it was
    text_center(sp, cy + 12, subtitle, theme_text) unless subtitle.empty?
    nil
  end
end
