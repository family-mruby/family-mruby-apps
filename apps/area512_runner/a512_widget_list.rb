# AREA512 WidgetList: scrollable, selectable rows with an optional tag and
# multi-select marks (AREA512 core/list.c). 128 rows, 39-byte text and
# 11-byte tag at most, as there.

Area512.need("a512_widget")
Area512.need("a512_w_base")

# The core's stub of WidgetList.new gives way to Class#new.
WidgetList.singleton_class.__send__(:remove_method, :new)

class WidgetList
  MAX_ROWS = 128

  def initialize
    @x = 0
    @y = Widget.body_top
    @w = Widget::WIDTH
    @h = Widget.body_height
    @index = 0
    @top = 0
    @show_marks = false
    @empty_text = "No items"
    @texts = []
    @tags = []
    @marks = []
  end

  # Cut to at most max bytes, on a character boundary.
  def self._cut(s, max)
    s = s.to_s
    return s.dup if s.bytesize <= max
    s.byteslice(0, Area512.prev_char(s, max + 1))
  end

  def area(x, y, w, h)
    @x = x
    @y = y
    @w = w
    @h = h
    _clamp
    nil
  end

  def clear
    @index = 0
    @top = 0
    @texts = []
    @tags = []
    @marks = []
    nil
  end

  def add(text, tag = "")
    return nil if @texts.size >= MAX_ROWS
    @texts << WidgetList._cut(text, 39)
    @tags << WidgetList._cut(tag, 11)
    @marks << false
    nil
  end

  def empty_text=(text)
    @empty_text = WidgetList._cut(text, 39)
    text
  end

  def show_marks=(v)
    @show_marks = v ? true : false
    v
  end

  def toggle_mark
    @marks[@index] = !@marks[@index] if @index < @marks.size
    nil
  end

  def mark(i, marked)
    @marks[i] = marked ? true : false if i >= 0 && i < @marks.size
    nil
  end

  def marked?(i)
    i >= 0 && i < @marks.size && @marks[i] ? true : false
  end

  def count
    @texts.size
  end

  def index
    @index
  end

  def index=(i)
    @index = i
    _clamp
    @index
  end

  def top
    @top
  end

  def handle(key)
    d = 0
    d = -1 if key == "UP" || key == "k" || key == ";"
    d = 1 if key == "DOWN" || key == "j" || key == "."
    return false if d == 0
    self.index = @index + d
    true
  end

  def _rows
    r = @h / Widget::ROW_H
    r > 0 ? r : 1
  end

  def _clamp
    n = @texts.size
    if n == 0
      @index = 0
      @top = 0
      return
    end
    @index = 0 if @index < 0
    @index = n - 1 if @index >= n
    r = _rows
    @top = @index if @index < @top
    @top = @index - r + 1 if @index >= @top + r
    mt = n - r
    mt = 0 if mt < 0
    @top = mt if @top > mt
    @top = 0 if @top < 0
  end

  def draw(sp)
    n = @texts.size
    if n == 0
      tw = Widget.text_width(sp, @empty_text)
      sp.text(@x + (@w - tw) / 2, Widget._vc(@y, @h), @empty_text, Widget.theme_text)
      return nil
    end
    r = _rows
    row = 0
    while row < r
      i = @top + row
      break if i >= n
      _draw_row(sp, i, @y + row * Widget::ROW_H)
      row += 1
    end
    Widget.scrollbar(sp, @x + @w - 2, @y, @h, @top, r, n)
    nil
  end

  def _draw_row(sp, i, y)
    sel = (i == @index)
    if sel
      sp.fill_rect(@x, y, @w - 4, Widget::ROW_H - 1, Widget.theme_box)
      sp.rect(@x, y, @w - 4, Widget::ROW_H - 1, Widget.theme_selected)
    end
    color = sel ? Widget.theme_selected : Widget.theme_text
    ty = Widget._vc(y, Widget::ROW_H)
    x = @x + 3
    if @show_marks
      sp.text(x, ty, @marks[i] ? "[x]" : "[ ]", color)
      x += 24
    end
    tag = @tags[i]
    unless tag.empty?
      sp.text(x, ty, tag, Widget.theme_emphasis)
      x += Widget.text_width(sp, tag) + 6
    end
    cw = @w - 6 - (x - @x)
    sp.text(x, ty, Widget.clip(sp, @texts[i], cw), color)
  end

  def delete
    clear
    nil
  end
end
