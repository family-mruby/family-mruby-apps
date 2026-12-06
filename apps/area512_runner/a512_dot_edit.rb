# AREA512 Dot.edit: the dot editor of .a5d images (core/dot_editor.c and
# dot_draw.c of picoruby-area512-dot), read by Dot.edit (a512_dot.rb) the
# first time it is called.

module Area512
  # Draws as dot_draw.c does, but after the first frame only the cells and
  # the parts that changed (AREA512 draws the whole screen each key; 1024
  # cells are too many commands to send each time).
  class DotEditor
    CL = 4      # canvas left
    CT = 3      # canvas top
    CELL = 4
    PL = 140    # palette left
    PT = 4
    TILE = 14
    GAP = 1
    COLS = 4
    HIT_X = 140 + 4 * 15
    PREV_X = 140
    PREV_Y = 70
    ST_X = 140
    ST_Y = 110
    BG = 0x111111
    TEXT = 0xDDDDDD
    GRID = 0x222222
    CURSOR = 0xFFFFFF
    EMPTY = 0x303840
    FRAME = 0x695AFF
    HIT = 0x00FF87

    def initialize(dot, path)
      @dot = dot
      @path = path
      @cx = 0
      @cy = 0
      @color = 1
      @sel = :color
      @pen = false
      @grid = true
    end

    def run
      @sp = BandedSprite.new(12)
      draw_all
      loop do
        k = Area512.getch
        b = k ? k.getbyte(0) : nil
        next unless b
        old = [@cx, @cy, @color, @sel, @pen, @grid]
        r = key(b)
        break if r == :quit
        if r == :save
          @dot._save(@path)
          next
        end
        if @grid != old[5] || (@sel == :color) != (old[3] == :color)
          draw_all
        else
          redraw(old)
        end
      end
      nil
    end

    def key(b)
      ci = -1
      ci = b - 48 if b >= 48 && b <= 57
      ci = b - 97 + 10 if b >= 97 && b <= 102
      if ci >= 0
        if ci < @dot._palette_count
          @color = ci
          @sel = :color
        end
        return nil
      end
      c = b.chr
      if c == "h" || c == "l" || c == "k" || c == "j"
        x = @cx
        y = @cy
        x -= 1 if c == "h"
        x += 1 if c == "l"
        y -= 1 if c == "k"
        y += 1 if c == "j"
        x = 0 if x < 0
        y = 0 if y < 0
        x = @dot.width - 1 if x >= @dot.width
        y = @dot.height - 1 if y >= @dot.height
        @cx = x
        @cy = y
        paint if @pen
        return nil
      end
      return paint if c == " "
      if c == "p"
        @pen = !@pen
        paint if @pen
        return nil
      end
      @grid = !@grid if c == "g"
      @sel = :hit_add if c == "x"
      @sel = :hit_del if c == "z"
      return :save if c == "s"
      return :quit if c == "q"
      nil
    end

    def paint
      if @sel == :color
        @dot._set_index(@cx, @cy, @color)
      else
        @dot._set_hit(@cx, @cy, @sel == :hit_add)
      end
      nil
    end

    def cell(x, y)
      sp = @sp
      l = CL + x * CELL
      t = CT + y * CELL
      i = @dot._index(x, y)
      sp.fill_rect(l, t, CELL, CELL, i == 0 ? EMPTY : @dot._rgb(i))
      if @grid
        sp.line(l, t, l + CELL - 1, t, GRID)
        sp.line(l, t, l, t + CELL - 1, GRID)
      end
      if @sel != :color && @dot._hit?(x, y)
        sp.fill_rect(l + 1, t + 1, 3, 3, HIT)   # (CELL - 1 - 3) / 2 = 0
      end
      sp.rect(l, t, CELL, CELL, CURSOR) if x == @cx && y == @cy
    end

    def light?(rgb)
      (299 * ((rgb >> 16) & 0xFF) + 587 * ((rgb >> 8) & 0xFF) + 114 * (rgb & 0xFF)) / 1000 > 127
    end

    def tile(l, t, rgb, s, selected)
      sp = @sp
      sp.fill_rect(l, t, TILE, TILE, rgb)
      w = Area512.text_width(s, 10)
      sp.text(l + (TILE - w) / 2, t + (TILE - 10) / 2, s, light?(rgb) ? 0x000000 : 0xFFFFFF)
      sp.rect(l, t, TILE, TILE, FRAME) if selected
    end

    def palette
      @sp._font_size = 10
      i = 0
      n = @dot._palette_count
      while i < n
        l = PL + (i % COLS) * (TILE + GAP)
        t = PT + (i / COLS) * (TILE + GAP)
        s = i < 10 ? (48 + i).chr : (87 + i).chr
        tile(l, t, i == 0 ? EMPTY : @dot._rgb(i), s, @sel == :color && i == @color)
        i += 1
      end
      tile(HIT_X, PT, HIT, "x", @sel == :hit_add)
      tile(HIT_X, PT + TILE + GAP, EMPTY, "z", @sel == :hit_del)
      @sp._font_size = 12
    end

    def preview
      @sp.fill_rect(PREV_X, PREV_Y, @dot.width, @dot.height, BG)
      @dot.push(@sp, PREV_X, PREV_Y)
    end

    def status
      sel = "hit"
      sel = "c" + @color.to_s if @sel == :color
      sel = "delhit" if @sel == :hit_del
      s = (@pen ? "pen" : "move") + " " + @cx.to_s + "," + @cy.to_s + " " + sel
      @sp.fill_rect(ST_X, ST_Y, Area512::SCREEN_W - ST_X, 16, BG)
      @sp.text(ST_X, ST_Y, s, TEXT)
    end

    # The whole canvas in a few commands: the empty colour, runs of painted
    # cells, the grid as whole lines, then the hitbox marks and the cursor.
    # Each cell ends up as cell() would draw it.
    def canvas
      sp = @sp
      w = @dot.width
      h = @dot.height
      sp.fill_rect(CL, CT, w * CELL, h * CELL, EMPTY)
      y = 0
      while y < h
        x = 0
        while x < w
          i = @dot._index(x, y)
          n = 1
          n += 1 while x + n < w && @dot._index(x + n, y) == i
          sp.fill_rect(CL + x * CELL, CT + y * CELL, n * CELL, CELL, @dot._rgb(i)) if i != 0
          x += n
        end
        y += 1
      end
      if @grid
        k = 0
        while k < h
          sp.line(CL, CT + k * CELL, CL + w * CELL - 1, CT + k * CELL, GRID)
          k += 1
        end
        k = 0
        while k < w
          sp.line(CL + k * CELL, CT, CL + k * CELL, CT + h * CELL - 1, GRID)
          k += 1
        end
      end
      if @sel != :color
        y = 0
        while y < h
          x = 0
          while x < w
            sp.fill_rect(CL + x * CELL + 1, CT + y * CELL + 1, 3, 3, HIT) if @dot._hit?(x, y)
            x += 1
          end
          y += 1
        end
      end
      sp.rect(CL + @cx * CELL, CT + @cy * CELL, CELL, CELL, CURSOR)
    end

    def draw_all
      @sp.draw
      @sp.fill(BG)
      canvas
      palette
      preview
      status
      @sp.draw
    end

    def redraw(old)
      @sp.draw
      cell(old[0], old[1])
      cell(@cx, @cy)
      palette if @color != old[2] || @sel != old[3]
      preview
      status
      @sp.draw
    end
  end
end
