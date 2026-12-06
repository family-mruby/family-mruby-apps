# Widget: text measuring, clip, read_key and the helpers the drawing
# groups share (AREA512 core/metrics.c and core/key.c). Read with the
# first group, or on the first call to one of these.

module Area512
  @metrics = {}

  # [ASCII, wide, half-width kana] glyph widths of an efont size.
  def self.metrics(size)
    m = @metrics[size]
    return m if m
    k = font_key(size)
    t = FmrbGfx::FONT_METRICS[k] || FmrbGfx::FONT_METRICS[[:default]]
    c = t[:char_w]
    m = [t[:half_w] || c, (k == [:default]) ? 8 : c, t[:kana_w] || c]
    @metrics[size] = m
    m
  end

  # Byte offset of the character after the one at i.
  def self.next_char(str, i)
    n = str.bytesize
    return n if i >= n
    i += 1
    while i < n && (str.getbyte(i) & 0xC0) == 0x80
      i += 1
    end
    i
  end

  # Byte offset of the character before i.
  def self.prev_char(str, i)
    return 0 if i <= 0
    i -= 1
    while i > 0 && (str.getbyte(i) & 0xC0) == 0x80
      i -= 1
    end
    i
  end

  # Width of the character at byte i, the same numbers FmrbGfx#text_width
  # adds up.
  def self.char_w(str, i, m)
    b = str.getbyte(i)
    return m[0] if b < 0x80
    return 0 if b < 0xC0
    if b == 0xEF
      b1 = str.getbyte(i + 1) || 0
      b2 = str.getbyte(i + 2) || 0
      return m[2] if (b1 == 0xBD && b2 >= 0xA1) || (b1 == 0xBE && b2 <= 0x9F)
    end
    m[1]
  end
end

class Widget
  def self.text_width(sp, text)
    Area512.text_width(text.to_s, sp._font_size)
  end

  # Cut text to a width in px; ">" marks a cut.
  def self.clip(sp, text, width)
    t = text.to_s
    m = Area512.metrics(sp._font_size)
    n = t.bytesize
    total = 0
    i = 0
    while i < n
      total += Area512.char_w(t, i, m)
      i = Area512.next_char(t, i)
    end
    return t.dup if total <= width
    mark = m[0]
    len = n
    while len > 0
      j = Area512.prev_char(t, len)
      total -= Area512.char_w(t, j, m)
      len = j
      return t.byteslice(0, len) + ">" if total + mark <= width
    end
    ""
  end

  # One key: "UP" "DOWN" "LEFT" "RIGHT" "ENTER" "ESC" "BS" or the byte.
  def self.read_key
    b = Area512.getch
    if b == "\e"
      return "ESC" unless Area512.getch_timeout(40) == "["
      f = Area512.getch_timeout(40)
      while f && f.getbyte(0) >= 0x20 && f.getbyte(0) < 0x40
        f = Area512.getch_timeout(40)
      end
      return "UP" if f == "A"
      return "DOWN" if f == "B"
      return "RIGHT" if f == "C"
      return "LEFT" if f == "D"
      return read_key
    end
    return "ENTER" if b == "\r" || b == "\n"
    return "BS" if b == "\b" || b == "\x7f"
    b
  end

  # Shared by the groups.
  def self._vc(y, h)
    y + (h - FONT_H) / 2
  end

  def self._clamp(v, lo, hi)
    return lo if v < lo
    return hi if v > hi
    v
  end

  def self._focus_color(focused)
    focused ? theme_selected : theme_text
  end
end
