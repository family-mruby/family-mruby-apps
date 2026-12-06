# Widget: header, footer, hints, separators, tabs (AREA512 draw/bar.c).

Area512.need("a512_w_base")

class Widget
  def self.header(sp, title, right = "")
    w = WIDTH
    ty = _vc(0, HEADER_H)
    sp.rect(0, 0, w - 1, HEADER_H, theme_border)
    sp.text(5, ty, clip(sp, title, w - 10), theme_emphasis)
    unless right.empty?
      r = clip(sp, right, w / 2)
      sp.text(w - 5 - text_width(sp, r), ty, r, theme_text)
    end
    nil
  end

  def self.footer(sp, message)
    fy = HEIGHT - FOOTER_H
    sp.line(0, fy, WIDTH - 1, fy, theme_border)
    sp.text(3, fy + 1, clip(sp, message, WIDTH - 6), theme_text)
    nil
  end

  def self.hints(sp, hints)
    fy = HEIGHT - FOOTER_H
    ty = fy + 1
    x = 3
    sp.line(0, fy, WIDTH - 1, fy, theme_border)
    i = 0
    n = hints.size
    n = 12 if n > 12
    while i < n
      pair = hints[i]
      i += 1
      k = "[" + pair[0] + "]"
      sp.text(x, ty, k, theme_emphasis)
      x += text_width(sp, k) + 6
      sp.text(x, ty, pair[1], theme_text)
      x += text_width(sp, pair[1]) + 6
    end
    nil
  end

  def self.separator(sp, y)
    sp.line(0, y, WIDTH - 1, y, theme_border)
    nil
  end

  def self.vseparator(sp, x, y, height)
    sp.line(x, y, x, y + height - 1, theme_border) if height > 0
    nil
  end

  def self.tabs(sp, y, labels, active)
    x = 0
    i = 0
    n = labels.size
    n = 12 if n > 12
    while i < n
      label = labels[i]
      tw = text_width(sp, label) + 12
      if i == active
        sp.fill_rect(x, y, tw, 15, theme_box)
        sp.rect(x, y, tw, 15, theme_selected)
      else
        sp.line(x, y + 14, x + tw - 1, y + 14, theme_border)
      end
      sp.text(x + 6, _vc(y, 15), label, i == active ? theme_selected : theme_text)
      x += tw
      i += 1
    end
    sp.line(x, y + 14, WIDTH - 1, y + 14, theme_border) if x < WIDTH
    nil
  end
end
