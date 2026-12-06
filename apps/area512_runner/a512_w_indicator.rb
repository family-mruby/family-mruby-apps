# Widget: gauge, slider, scrollbars, badge, battery, busy, page_dots
# (AREA512 draw/indicator.c).

Area512.need("a512_w_base")

class Widget
  def self.gauge(sp, x, y, w, value, max)
    return nil if max <= 0 || w < 4
    value = _clamp(value, 0, max)
    sp.rect(x, y, w, 9, theme_border)
    sp.fill_rect(x + 2, y + 2, (w - 4) * value / max, 5, theme_emphasis)
    nil
  end

  def self.slider(sp, x, y, w, value, max, focused)
    return nil if max <= 0 || w < 7
    value = _clamp(value, 0, max)
    kx = x + (w - 7) * value / max
    sp.line(x, y + 5, x + w - 1, y + 5, theme_border)
    sp.fill_rect(kx, y, 7, 11, focused ? theme_selected : theme_border)
    nil
  end

  def self.scrollbar(sp, x, y, h, top, visible, total)
    return nil if total <= visible || visible <= 0 || h < 3
    top = _clamp(top, 0, total - visible)
    th = h * visible / total
    th = 6 if th < 6
    th = h if th > h
    ty = y + h * top / total
    ty = y + h - th if ty + th > y + h
    sp.fill_rect(x, y, 3, h, theme_box)
    sp.fill_rect(x, ty, 3, th, theme_border)
    nil
  end

  def self.hscrollbar(sp, x, y, w, left, visible, total)
    return nil if total <= visible || visible <= 0 || w < 3
    left = _clamp(left, 0, total - visible)
    tw = w * visible / total
    tw = 6 if tw < 6
    tw = w if tw > w
    tx = x + w * left / total
    tx = x + w - tw if tx + tw > x + w
    sp.fill_rect(x, y, w, 3, theme_box)
    sp.fill_rect(tx, y, tw, 3, theme_border)
    nil
  end

  def self.badge(sp, x, y, text)
    w = text_width(sp, text) + 8
    sp.fill_rect(x, y, w, 13, theme_border)
    sp.text(x + 4, _vc(y, 13), text, theme_background)
    nil
  end

  # The device's battery level; "?" where it has none (the sim).
  def self.battery(sp, x, y)
    pct = FmrbApp.battery_level
    sp.rect(x, y, 18, 9, theme_border)
    sp.fill_rect(x + 18, y + 2, 2, 5, theme_border)
    if !pct.is_a?(Integer) || pct < 0
      sp.text(x + 5, _vc(y, 9), "?", theme_text)
      return nil
    end
    pct = _clamp(pct, 0, 100)
    sp.fill_rect(x + 2, y + 2, 14 * pct / 100, 5, theme_emphasis)
    nil
  end

  def self.busy(sp, x, y, frame)
    sp.text(x, y, "|/-\\"[frame % 4], theme_emphasis)
    nil
  end

  def self.page_dots(sp, y, count, active)
    return nil if count <= 0
    x = (WIDTH - (count * 10 - 4)) / 2
    i = 0
    while i < count
      if i == active
        sp.fill_circle(x + i * 10, y, 2, theme_selected)
      else
        sp.circle(x + i * 10, y, 2, theme_border)
      end
      i += 1
    end
    nil
  end
end
