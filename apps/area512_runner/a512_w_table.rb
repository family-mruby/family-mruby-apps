# Widget: cell, table_header, table_row, field (AREA512 draw/table.c).

Area512.need("a512_w_base")

class Widget
  def self.cell(sp, x, y, w, h, text, selected)
    border = selected ? theme_selected : theme_border
    tc = selected ? theme_selected : theme_text
    sp.fill_rect(x, y, w, h, theme_box) if selected
    sp.rect(x, y, w, h, border)
    sp.text(x + 3, _vc(y, h), clip(sp, text, w - 6), tc)
    nil
  end

  def self._table(sp, x, y, widths, texts, selected)
    n = widths.size
    n = texts.size if texts.size < n
    n = 8 if n > 8
    i = 0
    while i < n
      cell(sp, x, y, widths[i], ROW_H, texts[i], selected)
      x += widths[i]
      i += 1
    end
    nil
  end

  def self.table_header(sp, x, y, widths, labels)
    _table(sp, x, y, widths, labels, false)
  end

  def self.table_row(sp, x, y, widths, texts, selected)
    _table(sp, x, y, widths, texts, selected)
  end

  def self.field(sp, x, y, w, label, value, focused)
    ty = _vc(y, 15)
    if focused
      sp.fill_rect(x, y, w, 15, theme_box)
      sp.rect(x, y, w, 15, theme_selected)
    end
    sp.text(x + 3, ty, label, focused ? theme_selected : theme_text)
    sp.text(x + w - 3 - text_width(sp, value), ty, value, theme_emphasis)
    nil
  end
end
