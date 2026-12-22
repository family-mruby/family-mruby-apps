# Rope and Ruins: the stage's squares, and the ring canvas that shows them.
#
# A stage is a text file, a character a square:
#   (space) or .  nothing         #  earth          %  carved stone
#   =  a floor to jump through    ~  one that falls when stood on
#   ^  spikes                     o  a hook for the rope
#   F  a flag (start again here)  G  the door out
#   f  a frog   w  a runner   e  an eagle (where it hangs in the air)
#   *  a coin   +  a cherry   $  a hidden jewel
# These stand on their square, growing right and up. Only to look at:
#   T tree   P palm   p pine   b bush   r rock   s skulls   m mushrooms   i sign
# As hard as stone (two squares each way, c one):
#   K stone face   k stone block   C big crate   c crate
# A line that starts with ; is a remark; one with ;i is what a sign says, from
# the left on: ";i Japanese | English". A short line is filled up with nothing.

class RrMap
  TILE = 16
  MARKS = " .#%=~o^fwe*+$" + RrArt::STAND.keys.join
  HARD = "KkCc"
  # x, y of each, flat, in pixels: hooks, coins, cherries and jewels the
  # middle, flags, creatures (with their character before) and signs the feet
  attr_reader :w, :h, :hooks, :flags, :foes, :coins, :cherries, :jewels, :signs, :words, :goal_x, :goal_y

  # strict false (the editor's, for a stage half made): no flag and any size
  # will do.
  def initialize(text, strict = true)
    @flag = -1                 # the flag that is up (its place in flags)
    @rows = []
    @hooks = []                # x, y of each middle, flat
    @flags = []
    @foes = []
    @coins = []
    @cherries = []
    @jewels = []
    @signs = []
    @words = []                # what the signs say: [Japanese, English]
    @goal_x = nil
    @w = 0
    n = 0
    text.split("\n").each do |l|
      n += 1
      l = l.chomp("\r")
      if l.start_with?(";")
        @words << l[2..-1].split("|").map { |t| t.strip } if l.start_with?(";i")
        next
      end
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
        when "f", "w", "e" then @foes << @rows[y][x] << x * TILE + 8 << (y + 1) * TILE
        when "*" then @coins << x * TILE + 8 << y * TILE + 8
        when "+" then @cherries << x * TILE + 8 << y * TILE + 8
        when "$" then @jewels << x * TILE + 8 << y * TILE + 8
        when "i" then @signs << x * TILE + 16 << (y + 1) * TILE
        when "G"
          @goal_x = x * TILE
          @goal_y = (y + 1) * TILE
        end
        y += 1
      end
      x += 1
    end
    if strict
      raise "smaller than the screen (#{@w}x#{@h}, at least 27x15)" if @w < 27 || @h < 15
      raise "no flag (F) to start from" if @flags.empty?
    end
    stand
  end

  # The squares of the things that stand about, a byte each beside @rows.
  def stand
    @over = []
    y = 0
    while y < @h
      @over << "\0" * @w
      y += 1
    end
    y = 0
    while y < @h
      x = 0
      while x < @w
        s = RrArt::STAND[@rows[y][x]]
        if s
          put_squares(x, y, @rows[y][x] == "F" ? RrArt::FLAG_OFF : s[0], s[1], s[2])
          harden(x, y, s[1], s[2]) if HARD.include?(@rows[y][x])
        end
        x += 1
      end
      y += 1
    end
  end

  # The squares of a hard thing are & from here on.
  def harden(x, y, w, h)
    j = y - h + 1
    while j <= y
      i = x
      while i < x + w
        @rows[j].setbyte(i, 38) if j >= 0 && i < @w
        i += 1
      end
      j += 1
    end
  end

  def put_squares(x, y, first, w, h)
    y -= h - 1
    j = 0
    while j < h
      i = 0
      while i < w
        @over[y + j].setbyte(x + i, first + j * w + i) if y + j >= 0 && x + i < @w
        i += 1
      end
      j += 1
    end
  end

  # Flag i (its place in flags) goes up and the one before goes grey. The
  # changed squares' x, and y of the lower, are given to the block.
  def raise_flag(i)
    return if i == @flag
    was = @flag
    @flag = i
    [was, i].each do |f|
      next if f < 0
      x = @flags[f] / TILE
      y = @flags[f + 1] / TILE - 1
      put_squares(x, y, f == i ? RrArt::STAND["F"][0] : RrArt::FLAG_OFF, 1, 2)
      yield x, y
    end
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

  def solid?(x, y)
    c = at(x, y)
    c == 35 || c == 37 || c == 38
  end

  # A floor that holds only from above?
  def ledge?(x, y)
    c = at(x, y)
    c == 61 || c == 126 || c == 33
  end

  # A falling floor's square: 126 whole, 33 cracked, 46 gone.
  def set_floor(x, y, code)
    @rows[y].setbyte(x, code)
  end

  # Earth or stone, for the looks: it goes on past the top and the bottom.
  def full?(x, y)
    c = at(x, y.clamp(0, @h - 1))
    c == 35 || c == 37
  end

  # Which picture of the sheet a square shows.
  def picture(x, y)
    c = at(x, y)
    case c
    when 35, 37
      open = 0
      open += 1 unless full?(x, y - 1)
      open += 2 unless full?(x + 1, y)
      open += 4 unless full?(x, y + 1)
      open += 8 unless full?(x - 1, y)
      return RrArt::STONE + open if c == 37
      return RrArt::PEBBLE + (x & 1) if open == 0 && (x * 7 + y * 5) % 11 == 0
      RrArt::EARTH + open
    when 61 then RrArt::FLOOR + (x & 1)
    when 111 then RrArt::HOOK
    when 126 then RrArt::CRUMBLE
    when 33 then RrArt::CRACKED
    when 94 then RrArt::SPIKES
    else y < @h && x < @w ? @over[y].getbyte(x) : 0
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

  # A square changed its look.
  def again(x, y)
    @q << y * 4096 + x if @x0 && x >= @x0 && x < @x0 + W && y >= @y0 && y < @y0 + H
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
    n = @map.picture(x, y)
    @c.draw_tile_raw(@sheet, n % 32 * 16, n / 32 * 16, 16, 16, x % W * 16, y % H * 16)
  end
end
