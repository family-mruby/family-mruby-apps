# nova_front engine: the board -- the map's terrain and who owns each base.
#
# Draws nothing, so the PC's Ruby can test it (doc/tools/test_board.rb).
# Cells are kept in flat arrays, index = y * w + x.

# One kind of ground, from data/terrain.json. tiles: one tile number per
# owner (0 neutral, 1 red, 2 blue); auto: the first of the 16 joined tiles.
NfTerrain = Data.define(:ch, :name, :defense, :tiles, :auto, :joins, :edge)

class NfBoard
  attr_reader :w, :h, :name

  # terrain_doc, map_doc: the parsed data/terrain.json and maps/*.json.
  def initialize(terrain_doc, map_doc)
    @kinds = []
    by_ch = {}
    list = terrain_doc["terrain"]
    i = 0
    while i < list.size
      e = list[i]
      t = e["tile"]
      tiles = t.nil? ? nil : (t.is_a?(Array) ? t : [t, t, t])
      kind = NfTerrain.new(e["ch"], e["name"], e["def"], tiles, e["auto"], e["joins"] || "", e["edge"] == true)
      by_ch[kind.ch] = @kinds.size
      @kinds << kind
      i += 1
    end

    @name = map_doc["name"]
    rows = map_doc["rows"]
    @h = rows.size
    @w = rows[0].size
    @ground = Array.new(@w * @h, 0)
    @owner = Array.new(@w * @h, 0)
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
      @owner[y * @w + x] = o
      i += 1
    end

    @tile = Array.new(@w * @h, 0)
    i = 0
    while i < @tile.size
      @tile[i] = pick_tile(i % @w, i / @w)
      i += 1
    end
  end

  def inside?(x, y)
    x >= 0 && y >= 0 && x < @w && y < @h
  end

  def terrain(x, y)
    @kinds[@ground[y * @w + x]]
  end

  def owner(x, y)
    @owner[y * @w + x]
  end

  # The tile number to draw at x, y (in gfx/tiles.png).
  def tile(x, y)
    @tile[y * @w + x]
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
