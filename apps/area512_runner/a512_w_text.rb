# Widget: text_center, text_right, center_lines, wrap_text, marquee,
# big_text (AREA512 draw/text.c).

Area512.need("a512_w_base")

class Widget
  def self.text_center(sp, y, text, color = nil)
    color = theme_text if color.nil?
    sp.text((WIDTH - text_width(sp, text)) / 2, y, text, color)
    nil
  end

  def self.text_right(sp, right_x, y, text, color = nil)
    color = theme_text if color.nil?
    sp.text(right_x - text_width(sp, text), y, text, color)
    nil
  end

  # [[text, color?], ...] or plain strings, centred as a block.
  def self.center_lines(sp, lines)
    n = lines.size
    n = 12 if n > 12
    y = (HEIGHT - n * ROW_H) / 2
    i = 0
    while i < n
      row = lines[i]
      if row.is_a?(String)
        t = row
        c = theme_text
      else
        t = row[0]
        c = row.size >= 2 ? row[1] : theme_text
      end
      text_center(sp, _vc(y + i * ROW_H, ROW_H), t, c)
      i += 1
    end
    nil
  end

  # Bytes of the first line of text from byte s that fit in width: break
  # at the last space, or at the character that does not fit.
  def self._wrap_len(text, s, width, m)
    off = s
    last_space = -1
    w = 0
    n = text.bytesize
    while off < n
      b = text.getbyte(off)
      break if b == 10
      last_space = off if b == 32
      w += Area512.char_w(text, off, m)
      return (last_space > s ? last_space : off) - s if w > width
      off = Area512.next_char(text, off)
    end
    off - s
  end

  def self.wrap_text(sp, x, y, w, h, text, color = nil)
    color = theme_text if color.nil?
    t = text.to_s
    m = Area512.metrics(sp._font_size)
    max = h / ROW_H
    line = 0
    s = 0
    n = t.bytesize
    while s < n && line < max
      len = _wrap_len(t, s, w, m)
      len = Area512.next_char(t, s) - s if len == 0 && t.getbyte(s) != 10
      sp.text(x, y + line * ROW_H, t.byteslice(s, len), color)
      s += len
      if s < n && t.getbyte(s) == 10
        s += 1
      else
        s += 1 while s < n && t.getbyte(s) == 32
      end
      line += 1
    end
    line
  end

  # Text scrolled left by offset px inside w; answers the text's width.
  def self.marquee(sp, x, y, w, text, offset)
    t = text.to_s
    m = Area512.metrics(sp._font_size)
    n = t.bytesize
    offset = 0 if offset < 0
    total = 0
    i = 0
    while i < n
      total += Area512.char_w(t, i, m)
      i = Area512.next_char(t, i)
    end
    start = 0
    start_w = 0
    while start < n
      cw = Area512.char_w(t, start, m)
      break if start_w + cw > offset
      start_w += cw
      start = Area512.next_char(t, start)
    end
    len = 0
    vw = 0
    while start + len < n
      cw = Area512.char_w(t, start + len, m)
      break if vw + cw > w
      vw += cw
      len = Area512.next_char(t, start + len) - start
    end
    sp.text(x - (offset - start_w), y, t.byteslice(start, len), theme_text)
    total
  end

  def self.big_text(sp, x, y, text, color = nil)
    color = theme_emphasis if color.nil?
    sp._font_size = 24
    sp.text(x, y, text, color)
    sp._font_size = 12   # as AREA512: back to 12
    nil
  end
end
