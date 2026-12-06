# AREA512 WidgetTextView: word-wrapped, scrollable text (AREA512
# core/text_view.c). Up to 2047 bytes, as there.

Area512.need("a512_widget")
Area512.need("a512_w_base")

# The core's stub of WidgetTextView.new gives way to Class#new.
WidgetTextView.singleton_class.__send__(:remove_method, :new)

class WidgetTextView
  MAX_LINES = 256

  def initialize
    @x = 0
    @y = Widget.body_top
    @w = Widget::WIDTH
    @h = Widget.body_height
    @scroll = 0
    @text = ""
    @lines = nil   # [start, length, start, length, ...] for @wrapped_w
    @wrapped_w = -1
    @wrapped_size = 0
  end

  def area(x, y, w, h)
    @x = x
    @y = y
    @w = w
    @h = h
    nil
  end

  def text=(text)
    t = text.to_s
    if t.bytesize >= 2048
      n = 2047
      n -= 1 while n > 0 && (t.getbyte(n) & 0xC0) == 0x80
      t = t.byteslice(0, n)
    else
      t = t.dup
    end
    @text = t
    @lines = nil
    @scroll = 0
    text
  end

  def scroll
    @scroll
  end

  # Only the lower bound here: the upper one needs the wrapped lines, which
  # need a sprite (as on AREA512; draw clamps it).
  def scroll=(v)
    v = 0 if v < 0
    @scroll = v
  end

  # As AREA512: no sprite here, so the scroll is not held to the end until
  # the next draw.
  def handle(key)
    d = 0
    d = -1 if key == "UP" || key == "k" || key == ";"
    d = 1 if key == "DOWN" || key == "j" || key == "."
    return false if d == 0
    @scroll += d
    @scroll = 0 if @scroll < 0
    true
  end

  def _visible
    c = @h / Widget::ROW_H
    c > 0 ? c : 1
  end

  # The wrapped lines, kept until the text, the width or the font changes.
  def _wrap(sp)
    size = sp._font_size
    return @lines if @lines && @wrapped_w == @w && @wrapped_size == size
    m = Area512.metrics(size)
    t = @text
    n = t.bytesize
    lines = []
    s = 0
    while s < n && lines.size < MAX_LINES * 2
      off = s
      last_space = -1
      w = 0
      while off < n && t.getbyte(off) != 10
        nx = Area512.next_char(t, off)
        last_space = off if t.getbyte(off) == 32
        w += Area512.char_w(t, off, m)
        if w > @w
          e = last_space > s ? last_space : off
          e = nx if e == s
          lines << s
          lines << e - s
          s = e
          s += 1 while s < n && t.getbyte(s) == 32
          break
        end
        off = nx
      end
      # As AREA512's wrap_lines: a cut with no space to break at leaves
      # s == off and adds an empty line here.
      next if s != off && off < n && t.getbyte(off) != 10
      lines << s
      lines << off - s
      s = (off < n && t.getbyte(off) == 10) ? off + 1 : off
    end
    if lines.empty? || (s > 0 && t.getbyte(s - 1) == 10)
      lines << s
      lines << 0
    end
    @lines = lines
    @wrapped_w = @w
    @wrapped_size = size
    lines
  end

  def draw(sp)
    lines = _wrap(sp)
    total = lines.size / 2
    vis = _visible
    mx = total - vis
    mx = 0 if mx < 0
    @scroll = mx if @scroll > mx
    @scroll = 0 if @scroll < 0
    row = 0
    while row < vis
      li = @scroll + row
      break if li >= total
      sp.text(@x, @y + row * Widget::ROW_H, @text.byteslice(lines[li * 2], lines[li * 2 + 1]), Widget.theme_text)
      row += 1
    end
    Widget.scrollbar(sp, @x + @w - 2, @y, @h, @scroll, vis, total)
    nil
  end

  def delete
    @text = ""
    @lines = nil
    nil
  end
end
