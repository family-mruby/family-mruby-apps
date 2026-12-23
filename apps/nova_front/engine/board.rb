# nova_front engine: the board -- the map's terrain, who owns each base and
# where the units stand.
#
# Draws nothing, so the PC's Ruby can test it (doc/tools/test_board.rb).
# Cells are kept in flat arrays, index = y * w + x.

# One kind of ground, from data/terrain.json. tiles: one tile number per
# owner (0 neutral, 1 red, 2 blue); auto: the first of the 16 joined tiles.
# move: a Hash, way of moving => what a step onto it costs (absent: no way).
# base: it can be owned and captured; income: what it pays its owner a turn.
# corners: the first of 4 tiles that fill a joined tile's corner (top-right,
# bottom-right, bottom-left, top-left) where the diagonal joins too, so a
# block of it (a lava lake) has no gaps where four tiles meet; or nil.
NfTerrain = Data.define(:ch, :name, :defense, :move, :tiles, :auto, :joins, :edge,
                        :base, :income, :factory, :hq, :corners)

# One kind of unit, from data/units.json. near / far: the cells it shoots
# at; attack: a Hash, kind id => damage at full health on bare ground (of 100).
# air: it flies (way "air"): the ground gives it no cover. vision: how far it
# sees in the fog.
NfKind = Data.define(:id, :name, :move, :way, :cost, :sprite, :near, :far, :indirect, :attack,
                     :capture, :air, :vision)

# A unit on the board. hp: 0-100, shown as it is. done: it has acted this turn.
NfUnit = Struct.new(:id, :kind, :owner, :x, :y, :hp, :done)

FULL_HP = 100
FULL_HOLD = 100    # a base's hold against capture

class NfBoard
  attr_reader :w, :h, :name, :units, :kinds
  # The board by the cell, for loops over all of it (owner, tile and corners
  # ask for one): corner_at is what corners gives + the first corner tile * 16.
  attr_reader :owner_at, :tile_at, :corner_at

  # terrain_doc, units_doc, map_doc: the parsed data/terrain.json,
  # data/units.json and maps/*.json.
  def initialize(terrain_doc, units_doc, map_doc)
    @grounds = []
    by_ch = {}
    list = terrain_doc["terrain"]
    i = 0
    while i < list.size
      e = list[i]
      t = e["tile"]
      tiles = t.nil? ? nil : (t.is_a?(Array) ? t : [t, t, t])
      g = NfTerrain.new(e["ch"], e["name"], e["def"], e["move"] || {}, tiles, e["auto"],
                        e["joins"] || "", e["edge"] == true, t.is_a?(Array), e["income"] || 0,
                        e["factory"] == true, e["hq"] == true, e["corners"])
      by_ch[g.ch] = @grounds.size
      @grounds << g
      i += 1
    end

    @kinds = {}
    list = units_doc["units"]
    i = 0
    while i < list.size
      e = list[i]
      r = e["range"] || [1, 1]
      @kinds[e["id"]] = NfKind.new(e["id"], e["name"], e["move"], e["way"], e["cost"], e["sprite"],
                                   r[0], r[1], e["indirect"] == true, e["attack"] || {},
                                   e["capture"] == true, e["way"] == "air", e["vision"] || 2)
      i += 1
    end

    @name = map_doc["name"]
    rows = map_doc["rows"]
    @h = rows.size
    @w = rows[0].size
    @ground = Array.new(@w * @h, 0)
    @owner_at = Array.new(@w * @h, 0)
    @hold = Array.new(@w * @h, FULL_HOLD)
    @unit_at = Array.new(@w * @h)
    y = 0
    while y < @h
      row = rows[y]
      raise ArgumentError, "map row #{y} is #{row.size} wide, not #{@w}" if row.size != @w
      x = 0
      while x < @w
        k = by_ch[row[x]]
        raise ArgumentError, "map: unknown ground '#{row[x]}' at #{x},#{y}" if k.nil?
        @ground[y * @w + x] = k
        x += 1
      end
      y += 1
    end
    owners = map_doc["owners"] || []
    i = 0
    while i < owners.size
      x, y, o = owners[i]
      @owner_at[y * @w + x] = o
      i += 1
    end

    @steps = {}
    @tile_at = Array.new(@w * @h, 0)
    @corner_at = Array.new(@w * @h, 0)
    i = 0
    while i < @tile_at.size
      @tile_at[i] = pick_tile(i % @w, i / @w)
      @corner_at[i] = pick_corners(i % @w, i / @w)
      i += 1
    end

    @units = []
    list = map_doc["units"] || []
    i = 0
    while i < list.size
      kid, x, y, o = list[i]
      add_unit(kid, x, y, o)
      i += 1
    end
  end

  def inside?(x, y)
    x >= 0 && y >= 0 && x < @w && y < @h
  end

  def terrain(x, y)
    @grounds[@ground[y * @w + x]]
  end

  def owner(x, y)
    @owner_at[y * @w + x]
  end

  # The tile number to draw at x, y (in gfx/tiles.png).
  def tile(x, y)
    @tile_at[y * @w + x]
  end

  # The corners to fill at x, y: bit i set = draw tile terrain.corners + i.
  def corners(x, y)
    @corner_at[y * @w + x] & 15
  end

  def base?(x, y)
    terrain(x, y).base
  end

  # Every base's cell (y * w + x), found once: the bases never move.
  def base_cells
    return @base_cells if @base_cells
    @base_cells = []
    c = 0
    while c < @ground.size
      @base_cells << c if @grounds[@ground[c]].base
      c += 1
    end
    @base_cells
  end

  # For one way of moving, the price of stepping onto each cell (0: cannot).
  # The ground never changes, so it is made once.
  def step_costs(way)
    s = @steps[way]
    return s if s
    s = Array.new(@ground.size, 0)
    c = 0
    while c < s.size
      s[c] = @grounds[@ground[c]].move[way] || 0
      c += 1
    end
    @steps[way] = s
    s
  end

  # A base changes hands: its picture follows and its hold is full again.
  def set_owner(x, y, o)
    i = y * @w + x
    @owner_at[i] = o
    @hold[i] = FULL_HOLD
    @tile_at[i] = pick_tile(x, y)
  end

  # How much is left before the base at x, y falls (FULL_HOLD untouched).
  def hold(x, y)
    @hold[y * @w + x]
  end

  def set_hold(x, y, v)
    @hold[y * @w + x] = v
  end

  def unit_at(x, y)
    @unit_at[y * @w + x]
  end

  def unit(id)
    i = 0
    while i < @units.size
      return @units[i] if @units[i].id == id
      i += 1
    end
    nil
  end

  def add_unit(kind_id, x, y, owner)
    kind = @kinds[kind_id]
    raise ArgumentError, "no kind of unit '#{kind_id}'" if kind.nil?
    raise ArgumentError, "#{x},#{y} is taken" if unit_at(x, y)
    @last_id = (@last_id || 0) + 1
    u = NfUnit.new(@last_id, kind, owner, x, y, FULL_HP, false)
    @units << u
    @unit_at[y * @w + x] = u
    u
  end

  # Takes a destroyed unit off the board (a capture it was making stops).
  def remove_unit(u)
    @unit_at[u.y * @w + u.x] = nil
    @hold[u.y * @w + u.x] = FULL_HOLD
    i = 0
    while i < @units.size
      if @units[i].id == u.id
        @units.delete_at(i)
        return
      end
      i += 1
    end
  end

  # A unit that leaves its cell stops any capture it was making there.
  def move_unit(u, x, y)
    return if u.x == x && u.y == y
    @unit_at[u.y * @w + u.x] = nil
    @hold[u.y * @w + u.x] = FULL_HOLD
    u.x = x
    u.y = y
    @unit_at[y * @w + x] = u
  end

  # The cell of owner's headquarters, as [x, y] (nil if none).
  def hq_of(owner)
    i = 0
    while i < @ground.size
      return [i % @w, i / @w] if @grounds[@ground[i]].hq && @owner_at[i] == owner
      i += 1
    end
    nil
  end

  # What owner's bases pay at the start of its turn.
  def income_of(owner)
    sum = 0
    i = 0
    while i < @ground.size
      sum += @grounds[@ground[i]].income if @owner_at[i] == owner
      i += 1
    end
    sum
  end

  def count_units(owner)
    n = 0
    i = 0
    while i < @units.size
      n += 1 if @units[i].owner == owner
      i += 1
    end
    n
  end

  # What changes in a battle, as plain values (for the network): the last
  # unit id, each base's owner and hold (in cell order), and each unit's
  # id, kind id, owner, x, y, hp, done (0 / 1) one after another.
  def state
    bases = []
    i = 0
    while i < @ground.size
      bases.push(@owner_at[i], @hold[i]) if @grounds[@ground[i]].base
      i += 1
    end
    us = []
    i = 0
    while i < @units.size
      u = @units[i]
      us.push(u.id, u.kind.id, u.owner, u.x, u.y, u.hp, u.done ? 1 : 0)
      i += 1
    end
    [@last_id || 0, bases, us]
  end

  # Puts back what state gave (from the other board). The units are made
  # anew; the @units Array stays the same object.
  def load_state(s)
    @last_id = s[0]
    bases = s[1]
    j = 0
    i = 0
    while i < @ground.size
      if @grounds[@ground[i]].base
        @owner_at[i] = bases[j]
        @hold[i] = bases[j + 1]
        @tile_at[i] = pick_tile(i % @w, i / @w)
        j += 2
      end
      @unit_at[i] = nil
      i += 1
    end
    @units.clear
    us = s[2]
    i = 0
    while i < us.size
      kind = @kinds[us[i + 1]]
      raise ArgumentError, "no kind of unit '#{us[i + 1]}'" if kind.nil?
      u = NfUnit.new(us[i], kind, us[i + 2], us[i + 3], us[i + 4], us[i + 5], us[i + 6] == 1)
      @units << u
      @unit_at[u.y * @w + u.x] = u
      i += 7
    end
  end

  private

  def pick_tile(x, y)
    k = terrain(x, y)
    return k.tiles[owner(x, y)] if k.auto.nil?
    mask = 0
    mask |= 1 if joins?(k, x, y - 1)
    mask |= 2 if joins?(k, x + 1, y)
    mask |= 4 if joins?(k, x, y + 1)
    mask |= 8 if joins?(k, x - 1, y)
    k.auto + mask
  end

  def pick_corners(x, y)
    k = terrain(x, y)
    return 0 if k.corners.nil?
    up = joins?(k, x, y - 1)
    right = joins?(k, x + 1, y)
    down = joins?(k, x, y + 1)
    left = joins?(k, x - 1, y)
    c = 0
    c |= 1 if up && right && joins?(k, x + 1, y - 1)
    c |= 2 if down && right && joins?(k, x + 1, y + 1)
    c |= 4 if down && left && joins?(k, x - 1, y + 1)
    c |= 8 if up && left && joins?(k, x - 1, y - 1)
    k.corners * 16 + c
  end

  def joins?(k, x, y)
    return k.edge unless inside?(x, y)
    k.joins.include?(terrain(x, y).ch)
  end
end

# What part of the board the screen shows: the top-left cell (x, y) of a
# view w x h cells big, kept inside the board.
class NfCamera
  attr_reader :x, :y, :w, :h

  def initialize(view_w, view_h, board_w, board_h)
    @w = view_w
    @h = view_h
    @max_x = board_w > view_w ? board_w - view_w : 0
    @max_y = board_h > view_h ? board_h - view_h : 0
    @x = 0
    @y = 0
  end

  # Moves the view so cell (cx, cy) stays margin cells from its edges (or
  # the board's edge). True when the view moved.
  def follow(cx, cy, margin)
    nx = @x
    ny = @y
    nx = cx - margin if cx - margin < nx
    nx = cx + margin - @w + 1 if cx + margin > nx + @w - 1
    ny = cy - margin if cy - margin < ny
    ny = cy + margin - @h + 1 if cy + margin > ny + @h - 1
    nx = 0 if nx < 0
    ny = 0 if ny < 0
    nx = @max_x if nx > @max_x
    ny = @max_y if ny > @max_y
    moved = nx != @x || ny != @y
    @x = nx
    @y = ny
    moved
  end

  def shows?(cx, cy)
    cx >= @x && cy >= @y && cx < @x + @w && cy < @y + @h
  end
end
