# Widget: input, input_number, confirm, dialog, menu, alert (AREA512
# core/modal.c). Each runs its own key loop and draws the whole screen.
#
# AREA512 draws a modal only through the screen's BandedSprite (with any
# other sprite nothing is drawn). Here a modal given a plain Sprite draws
# through a BandedSprite of its own, so it is seen.

Area512.need("a512_w_base")

class Widget
  def self._screen(sp)
    return sp if sp.is_a?(BandedSprite)
    @modal_screen = BandedSprite.new(12) unless @modal_screen
    @modal_screen
  end

  # read_key without the arrows.
  def self._read_text_key
    while true
      k = read_key
      return k unless k == "UP" || k == "DOWN" || k == "LEFT" || k == "RIGHT"
    end
  end

  def self._input_panel(sp, label, input)
    y = HEIGHT - 50
    vis = input + "_"
    while !vis.empty? && text_width(sp, vis) > WIDTH - 8
      vis = vis.byteslice(Area512.next_char(vis, 0), vis.bytesize)
    end
    ly = y + (36 - (ROW_H + FONT_H)) / 2
    scr = _screen(sp)
    while scr.draw
      scr.fill(theme_background)
      panel(scr, 0, y, WIDTH, 36)
      scr.text(4, ly, label, theme_text)
      scr.text(4, ly + ROW_H, vis, theme_emphasis)
    end
  end

  # The text on Enter, nil on ESC.
  def self._input_loop(sp, label, input, numeric)
    while true
      _input_panel(sp, label, input)
      k = _read_text_key
      return nil if k == "ESC"
      return input if k == "ENTER"
      if k == "BS"
        input = input.byteslice(0, Area512.prev_char(input, input.bytesize)) unless input.empty?
        next
      end
      next unless k.bytesize == 1
      b = k.getbyte(0)
      next if b < 0x20 || b > 0x7E
      next if numeric && !((b >= 0x30 && b <= 0x39) || (b == 0x2D && input.empty?))
      input = input + k if input.bytesize < 63
    end
  end

  def self.input(sp, label, initial = "")
    s = initial.to_s
    s = s.byteslice(0, Area512.prev_char(s, 64)) if s.bytesize > 63
    _input_loop(sp, label, s, false)
  end

  def self.input_number(sp, label, initial, min, max)
    s = _input_loop(sp, label, initial.to_s, true)
    return nil unless s
    _clamp(s.to_i, min, max)
  end

  def self.confirm(sp, question)
    while true
      _input_panel(sp, question, "[y] Yes   [n] No")
      k = read_key
      return false if k == "ESC"
      return true if k == "y" || k == "Y"
      return false if k == "n" || k == "N"
    end
  end

  def self._panel_width(sp, title, items)
    w = text_width(sp, title) + 24
    i = 0
    while i < items.size
      iw = text_width(sp, items[i]) + 24
      w = iw if iw > w
      i += 1
    end
    _clamp(w, 96, WIDTH - 24)
  end

  def self.dialog(sp, message, buttons)
    n = buttons.size
    n = 12 if n > 12
    return nil if n <= 0
    sel = 0
    pw = _panel_width(sp, message, buttons)
    px = (WIDTH - pw) / 2
    py = (HEIGHT - 44) / 2
    bw = (pw - 12) / n
    scr = _screen(sp)
    while true
      while scr.draw
        scr.fill(theme_background)
        titled_panel(scr, px, py, pw, 44, message)
        i = 0
        while i < n
          button(scr, px + 6 + i * bw, py + 22, bw - 2, buttons[i], i == sel)
          i += 1
        end
      end
      k = read_key
      return nil if k == "ESC"
      return sel if k == "ENTER"
      sel = _clamp(sel - 1, 0, n - 1) if k == "LEFT"
      sel = _clamp(sel + 1, 0, n - 1) if k == "RIGHT"
    end
  end

  def self.menu(sp, title, items, initial = 0)
    n = items.size
    n = 12 if n > 12
    return nil if n <= 0
    sel = _clamp(initial, 0, n - 1)
    vis = (HEIGHT - 34) / ROW_H
    vis = n if vis > n
    pw = _panel_width(sp, title, items)
    ph = vis * ROW_H + 18
    px = (WIDTH - pw) / 2
    py = (HEIGHT - ph) / 2
    scr = _screen(sp)
    while true
      top = sel - vis + 1
      top = 0 if top < 0
      while scr.draw
        scr.fill(theme_background)
        titled_panel(scr, px, py, pw, ph, title)
        r = 0
        while r < vis
          idx = top + r
          ry = py + 16 + r * ROW_H
          scr.fill_rect(px + 2, ry, pw - 4, ROW_H, theme_box) if idx == sel
          scr.text(px + 8, _vc(ry, ROW_H), items[idx], idx == sel ? theme_selected : theme_text)
          r += 1
        end
        scrollbar(scr, px + pw - 4, py + 16, vis * ROW_H, top, vis, n)
      end
      k = read_key
      return nil if k == "ESC"
      return sel if k == "ENTER"
      sel = _clamp(sel - 1, 0, n - 1) if k == "UP" || k == "k" || k == ";"
      sel = _clamp(sel + 1, 0, n - 1) if k == "DOWN" || k == "j" || k == "."
    end
  end

  def self.alert(sp, message)
    pw = _clamp(text_width(sp, message) + 24, 96, WIDTH - 24)
    px = (WIDTH - pw) / 2
    py = (HEIGHT - 44) / 2
    my = py + (44 - (ROW_H + FONT_H)) / 2
    scr = _screen(sp)
    while scr.draw
      scr.fill(theme_background)
      panel(scr, px, py, pw, 44)
      text_center(scr, my, message, theme_emphasis)
      text_center(scr, my + ROW_H, "Press any key", theme_text)
    end
    read_key
    nil
  end
end
