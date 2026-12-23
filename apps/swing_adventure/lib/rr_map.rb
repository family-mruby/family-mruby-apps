# Swing Adventure: the stage's squares, and the ring canvas that shows them.
#
# A stage is a text file, a character a square:
#   (space) or .  nothing         #  earth          %  carved stone
#   =  a floor to jump through    ~  one that falls when stood on
#   ^  spikes                     o  a hook for the rope
#   F  a flag (start again here)  G  the door out
#   f  a frog   w  a runner   e  an eagle (where it hangs in the air)
#   B  a bat (hangs under the square above)   S  the middle of a spiked stone
#      that falls, its top at this square's
#   *  a coin   +  a cherry   $  a hidden jewel
#   W  water (deadly)
#   :  a track; on it  M  a floor that goes from end to end (two squares
#      wide, along the row if the track goes sideways)  O  a hook that does
#   > <  U  wind that way, or up       I  a pillar that sinks when stood on (its
#      top; two squares wide)       n N  clouds, there by turns: n, then N
#   Z  the guardian (its feet)          |  a gate; it opens when that is beaten
# These stand on their square, growing right and up. Only to look at:
#   T tree   P palm   p pine   b bush   r rock   s skulls   m mushrooms   i sign
# As hard as stone (two squares each way, c one):
#   K stone face   k stone block   C big crate   c crate
# A line that starts with ; is a remark; one with ;i is what a sign says, from
# the left on: ";i Japanese | English"; ";t cave" gives the stage the cave's
# look; ";w COLUMN ROW TOP" is water that rises from ROW to TOP once the
# explorer is past COLUMN. A short line is filled up with nothing.

class RrMap
  TILE = 16
  WIND = "><U"
  PLAIN = " .#%=~^W:"        # what a square is, no thing on it
  THINGS = "ofweBS*+$MOInNZ|" + RrArt::STAND.keys.join
  HARD = "KkCc"
  # x, y of each, flat, in pixels: hooks, coins, cherries and jewels the
  # middle, flags, creatures (with their character before) and signs the feet
  attr_reader :w, :h, :hooks, :flags, :foes, :coins, :cherries, :jewels, :signs, :words, :goal_x, :goal_y
  # theme: "day" or "cave"; rise: [column, row, top] in pixels, or nil;
  # stones: x, y (the top); tracks: kind (M or O), x, y, the ends x0, y0, x1,
  # y1, and for a hook its place in hooks (else -1), flat
  attr_reader :theme, :rise, :stones, :tracks
  # wind: is there any; pillars: x, y (the top); clouds: column, row, 0 n 1 N;
  # gates: column, row, all flat; boss: x, y of its feet, or nil (its ring is
  # the last of hooks, out of reach at first)
  attr_reader :wind, :pillars, :clouds, :gates, :boss

  # The squares' characters, row by row in one String; shared with RrPlayer.
  attr_reader :cells

  # @rbs @cells: String
  # @rbs @over: String
  # @rbs @w: int32
  # @rbs @h: int32

  # strict false (the editor's, for a stage half made): no flag and any size
  # will do.
  def initialize(text, strict = true)
    @flag = -1                 # the flag that is up (its place in flags)
    rows = []
    @hooks = []                # x, y of each middle, flat
    @flags = []
    @foes = []
    @coins = []
    @cherries = []
    @jewels = []
    @signs = []
    @theme = "day"
    @rise = nil
    @stones = []
    @tracks = []
    @wind = false
    @pillars = []
    @clouds = []
    @gates = []
    @boss = nil
    @words = []                # what the signs say: [Japanese, English]
    @goal_x = nil
    @w = 0
    kinds = "\0" * 256         # of each byte: 1 plain, 2 a thing, 3 wind, 0 neither
    PLAIN.each_byte { |b| kinds.setbyte(b, 1) }
    THINGS.each_byte { |b| kinds.setbyte(b, 2) }
    WIND.each_byte { |b| kinds.setbyte(b, 3) }
    found = []                 # x * 4096 + y of each thing
    n = 0
    text.split("\n").each do |l|
      n += 1
      l = l.chomp("\r")
      if l.start_with?(";")
        @words << l[2..-1].split("|").map { |t| t.strip } if l.start_with?(";i")
        @theme = l[2..-1].strip if l.start_with?(";t ")
        @rise = l[2..-1].split(" ").map { |t| t.to_i * TILE } if l.start_with?(";w ")
        next
      end
      read_line(l, n, rows.size, kinds, found)
      rows << l
      @w = l.bytesize if l.bytesize > @w
    end
    @h = rows.size
    y = 0
    while y < @h
      rows[y] += "." * (@w - rows[y].bytesize) if rows[y].bytesize < @w
      y += 1
    end
    @cells = rows.join
    # column by column, so the flags go left to right
    found.sort.each { |k| place(k >> 12, k & 4095) }
    @hooks << -10_000 << -10_000 if @boss
    if strict
      raise "smaller than the screen (#{@w}x#{@h}, at least 27x15)" if @w < 27 || @h < 15
      raise "no flag (F) to start from" if @flags.empty?
    end
    stand(found)
  end

  # Notes the thing on a square.
  def place(x, y)
    cx = x * TILE + 8
    cy = y * TILE + 8
    foot = (y + 1) * TILE
    c = at(x, y).chr
    case c
    when "o" then @hooks << cx << cy
    when "F" then @flags << cx << foot
    when "f", "w", "e", "B" then @foes << c << cx << foot
    when "*" then @coins << cx << cy
    when "+" then @cherries << cx << cy
    when "$" then @jewels << cx << cy
    when "i" then @signs << x * TILE + 16 << foot
    when "S" then @stones << cx << y * TILE
    when "I" then @pillars << cx << y * TILE
    when "n", "N" then @clouds << x << y << (c == "n" ? 0 : 1)
    when "|" then @gates << x << y
    when "Z" then @boss = [cx, foot]
    when "M" then add_track(77, x, y, -1)
    when "O"
      add_track(79, x, y, @hooks.size)
      @hooks << cx << cy
    when "G"
      @goal_x = x * TILE
      @goal_y = foot
    end
  end

  # What M and O at (x, y) go along: sideways if there is track beside them.
  def add_track(kind, x, y, hook)
    x0 = x1 = x
    y0 = y1 = y
    if track?(x - 1, y) || track?(x + 1, y)
      x0 -= 1 while track?(x0 - 1, y)
      x1 += 1 while track?(x1 + 1, y)
    else
      y0 -= 1 while track?(x, y0 - 1)
      y1 += 1 while track?(x, y1 + 1)
    end
    @tracks << kind << x * TILE + 8 << y * TILE + 8
    @tracks << x0 * TILE + 8 << y0 * TILE + 8 << x1 * TILE + 8 << y1 * TILE + 8 << hook
  end

  def track?(x, y) = at(x, y) == 58

  # @native
  #: (int32, int32) -> bool
  def on_track?(x, y)
    c = at(x, y)
    c == 58 || c == 77 || c == 79
  end

  # The squares of the things that stand about, a byte each beside @cells.
  # things: as initialize found them, row by row.
  def stand(things)
    @over = "\0" * (@w * @h)
    things.each do |k|
      x = k >> 12
      y = k & 4095
      c = at(x, y).chr         # & if a hard thing has covered it
      a = RrArt::STAND[c]
      next unless a
      put_squares(x, y, c == "F" ? RrArt::FLAG_OFF : a[0], a[1], a[2])
      harden(x, y, a[1], a[2]) if HARD.include?(c)
    end
  end

  # The squares of a hard thing are & from here on.
  def harden(x, y, w, h)
    j = y - h + 1
    while j <= y
      i = x
      while i < x + w
        @cells.setbyte(j * @w + i, 38) if j >= 0 && i < @w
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
        @over.setbyte((y + j) * @w + x + i, first + j * w + i) if y + j >= 0 && x + i < @w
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

  # Looks through line n for things and mistakes. By the byte: l[i] counts from
  # the line's start each time, and a stage took a P4-Nano 6 seconds with it.
  def read_line(l, n, y, kinds, found)
    size = l.bytesize
    i = 0
    while i < size
      b = l.getbyte(i)
      if b != 46 && b != 35
        k = kinds.getbyte(b)
        raise "line #{n}, column #{i + 1}: what is '#{l[i]}'?" if k == 0
        if k == 2
          found << i * 4096 + y
        elsif k == 3
          @wind = true
        end
      end
      i += 1
    end
  end

  # The square's character code; stone beside the map, nothing over and under.
  # RrPlayer has at, solid? and ledge? too: change both.
  # @native
  #: (int32, int32) -> int32
  def at(x, y)
    return 35 if x < 0 || x >= @w
    return 32 if y < 0 || y >= @h
    @cells.getbyte(y * @w + x)
  end

  def solid?(x, y)
    c = at(x, y)
    c == 35 || c == 37 || c == 38 || c == 124
  end

  # A floor that holds only from above?
  def ledge?(x, y)
    c = at(x, y)
    c == 61 || c == 126 || c == 33 || c == 110 || c == 78 || c == 123
  end

  # What a square is from now on. A falling floor: 126 whole, 33 cracked, 46
  # gone. A cloud: 110 there, 123 thin, 125 gone. A gate: 124, 46.
  def set_floor(x, y, code)
    @cells.setbyte(y * @w + x, code)
  end

  # Earth or stone, for the looks: it goes on past the top and the bottom.
  # @native
  #: (int32, int32) -> bool
  def full?(x, y)
    y = @h - 1 if y >= @h
    y = 0 if y < 0
    c = at(x, y)
    c == 35 || c == 37
  end

  # Which picture of the sheet a square shows.
  # @native
  #: (int32, int32) -> int32
  def picture(x, y)
    c = at(x, y)
    if c == 35 || c == 37
      open = 0
      open += 1 unless full?(x, y - 1)
      open += 2 unless full?(x + 1, y)
      open += 4 unless full?(x, y + 1)
      open += 8 unless full?(x - 1, y)
      return RrArt::STONE + open if c == 37
      return RrArt::PEBBLE + (x & 1) if open == 0 && (x * 7 + y * 5) % 11 == 0
      return RrArt::EARTH + open
    end
    return RrArt::FLOOR + (x & 1) if c == 61
    return RrArt::HOOK if c == 111
    return RrArt::CRUMBLE if c == 126
    return RrArt::CRACKED if c == 33
    return RrArt::SPIKES if c == 94
    return RrArt::CLOUD + (x & 1) if c == 110 || c == 78
    return RrArt::CLOUD_THIN if c == 123
    return RrArt::GATE if c == 124
    return at(x, y - 1) == 87 || full?(x, y - 1) ? RrArt::WATER : RrArt::WATER_TOP if c == 87
    return on_track?(x - 1, y) || on_track?(x + 1, y) ? RrArt::TRACK : RrArt::TRACK_V if c == 58 || c == 77 || c == 79
    y < @h && x < @w ? @over.getbyte(y * @w + x) : 0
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
