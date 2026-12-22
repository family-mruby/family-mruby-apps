# Rope and Ruins: the stage's squares, and the ring canvas that shows them.
#
# A stage is a text file, a character a square:
#   (space) or .  nothing         #  stone          =  a floor to jump through
#   o  a hook for the rope        ^  spikes         F  a flag (start again here)
#   E  a target for the whip      G  the goal
# A line that starts with ; is a remark. A short line is filled up with nothing.

class RrMap
  TILE = 16
  MARKS = " .#=o^FEG"
  attr_reader :w, :h, :hooks, :flags, :targets, :goal_x

  def initialize(text)
    @rows = []
    @hooks = []                # x, y of each middle, flat
    @flags = []
    @targets = []
    @goal_x = nil
    @w = 0
    n = 0
    text.split("\n").each do |l|
      n += 1
      l = l.chomp("\r")
      next if l.start_with?(";")
      check_line(l, n)
      @rows << l
      @w = l.size if l.size > @w
    end
    @h = @rows.size
    y = 0
    while y < @h
      @rows[y] += "." * (@w - @rows[y].size) if @rows[y].size < @w
      y += 1
    end
    x = 0                      # column by column, so the flags go left to right
    while x < @w
      y = 0
      while y < @h
        case @rows[y][x]
        when "o" then @hooks << x * TILE + 8 << y * TILE + 8
        when "F" then @flags << x * TILE + 8 << (y + 1) * TILE
        when "E" then @targets << x * TILE + 8 << (y + 1) * TILE
        when "G" then @goal_x = x * TILE
        end
        y += 1
      end
      x += 1
    end
    raise "smaller than the screen (#{@w}x#{@h}, at least 27x15)" if @w < 27 || @h < 15
    raise "no flag (F) to start from" if @flags.empty?
  end

  def check_line(l, n)
    i = 0
    while i < l.size
      raise "line #{n}, column #{i + 1}: what is '#{l[i]}'?" unless MARKS.include?(l[i])
      i += 1
    end
  end

  # The square's character code; stone beside the map, nothing over and under.
  def at(x, y)
    return 35 if x < 0 || x >= @w
    return 32 if y < 0 || y >= @h
    @rows[y].getbyte(x)
  end

  def solid?(x, y) = at(x, y) == 35

  # Which picture of the sheet a square shows.
  def picture(x, y)
    case at(x, y)
    when 35 then solid?(x, y - 1) ? 2 : 1
    when 61 then 3
    when 111 then 4
    when 94 then 5
    when 70 then 6
    when 71 then 7
    else 0
    end
  end
end

# The map's canvas is a ring a square larger than the screen on each side:
# only squares coming near are stamped, and set_viewport slides the shown
# part over it. A square is one opaque draw_tile, its see-through pixels
# (KEY) included, so nothing has to be wiped first.
class RrRing
  W = 30                     # 28 squares can be in sight, one more on each side
  H = 18                     # 16 and one more above and below
  BUDGET = 10                # squares stamped a frame before they are needed

  def initialize(canvas, map, sheet_id)
    @c = canvas
    @map = map
    @sheet = sheet_id
    @q = []                  # squares to stamp: y * 4096 + x
    @x0 = nil
    @y0 = 0
  end

  # Another map: all of it is stamped anew.
  def map=(map)
    @map = map
    @q.clear
    @x0 = nil
  end

  # Gets the view at (vx, vy) ready. True when it stamped something.
  def look(vx, vy)
    x0 = vx / 16 - 1
    y0 = vy / 16 - 1
    near(x0, y0) if x0 != @x0 || y0 != @y0
    q = @q
    return false if q.empty?
    n = 0
    i = 0
    left = BUDGET
    # what is in sight now, whatever it costs; of the rest, a few
    x1 = (vx + 425) / 16
    y1 = (vy + 239) / 16
    keep = 0
    while i < q.size
      k = q[i]
      x = k & 4095
      y = k >> 12
      if x > x0 && x <= x1 && y > y0 && y <= y1
        stamp(x, y)
        n += 1
      elsif left > 0
        if x >= x0 && x < x0 + W && y >= y0 && y < y0 + H
          stamp(x, y)
          n += 1
          left -= 1
        end
      else
        q[keep] = k
        keep += 1
      end
      i += 1
    end
    q.pop while q.size > keep
    n > 0
  end

  private

  def near(x0, y0)
    ox = @x0
    oy = @y0
    @x0 = x0
    @y0 = y0
    y = y0
    while y < y0 + H
      x = x0
      while x < x0 + W
        if ox.nil? || x < ox || x >= ox + W || y < oy || y >= oy + H
          @q << y * 4096 + x if x >= 0 && y >= 0
        elsif y >= oy && y < oy + H
          x = ox + W - 1 if x0 >= ox     # the old part: skip over it
        end
        x += 1
      end
      y += 1
    end
  end

  def stamp(x, y)
    @c.draw_tile_raw(@sheet, @map.picture(x, y) * 16, 0, 16, 16, x % W * 16, y % H * 16)
  end
end
