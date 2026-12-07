# dungeon_tale engine: one floor of the dungeon.
#
# A floor is written in the scenario language (dsl.rb); its map is text,
# two characters per cell:
#
#   +-+-+      '+' a corner
#   |a  D      '-' '|' a wall, 'D' a door, '#' an iron gate, ' ' open
#   +-+-+      a letter in a cell: the event of that cell (event :a)

# A gate blocks the way but not the eye; an event may open it.
#
# Parsing keeps one Integer per cell, the kind of each of its four sides
# (two bits each: north, east, south, west), and the cells that have an
# event. The text of the map is dropped.
class DtFloor
  OPEN = 0
  WALL = 1
  DOOR = 2
  GATE = 3

  # Directions: 0 north, 1 east, 2 south, 3 west (y grows southwards).
  DX = [0, 1, 0, -1]
  DY = [-1, 0, 1, 0]

  attr_reader :name, :look, :encounters, :width, :height, :start_x, :start_y, :start_dir, :intro

  DIRS = [:north, :east, :south, :west]

  # Zones: bits of a cell's nature.
  DARK = 1              # nothing seen, nothing mapped
  QUIET = 2             # no spells
  ZONES = { dark: DARK, quiet: QUIET }

  # :north, :east, :south, :west -> 0..3.
  def self.dir(name)
    d = DIRS.index(name)
    raise ArgumentError, "dungeon_tale: no direction #{name.inspect}" unless d
    d
  end

  # :dark, :quiet -> its bit.
  def self.zone(name)
    z = ZONES[name]
    raise ArgumentError, "dungeon_tale: no zone #{name.inspect}" unless z
    z
  end

  # spec: what DtFloorDsl made of the floor's file -- "name", "intro"
  # (texts in the machine's language), "look", "start" [x, y, dir],
  # "encounters" {"rate", "parties"}, "map" (rows), "events" (letter ->
  # DtEvent), "zones" ([bit, x, y, w, h], ...) and "scenes" (name -> block).
  def initialize(spec)
    @name = spec["name"]
    @intro = spec["intro"]
    @look = spec["look"]
    @encounters = spec["encounters"]
    @events = spec["events"]
    @scenes = spec["scenes"] || {}
    @event_ids = {}                       # cell index -> event id
    rows = spec["map"]
    @height = (rows.length - 1) / 2
    @width = (rows[0].length - 1) / 2
    @sides = Array.new(@width * @height, 0)
    @seen = Array.new(@width * @height, false)
    @zones = nil                          # cell index -> zone bits, if any
    parse(rows)
    (spec["zones"] || []).each { |z| add_zone(*z) }
    start = spec["start"]
    @start_x = start[0]
    @start_y = start[1]
    @start_dir = start[2]
  end

  def inside?(x, y)
    x >= 0 && y >= 0 && x < @width && y < @height
  end

  # The kind of side dir of cell (x, y). Outside the map is solid.
  def side(x, y, dir)
    return WALL unless inside?(x, y)
    (@sides[y * @width + x] >> (dir * 2)) & 3
  end

  # Can the party cross this kind of side?
  def self.passable?(kind)
    kind == OPEN || kind == DOOR
  end

  # Make side dir of cell (x, y) -- and the same side of the cell beyond
  # it -- kind.
  def set_side(x, y, dir, kind)
    set_one(x, y, dir, kind)
    set_one(x + DX[dir], y + DY[dir], (dir + 2) & 3, kind)
  end

  # ---- events ----

  # The id of the event in cell (x, y), or nil.
  def event_id_at(x, y)
    inside?(x, y) ? @event_ids[y * @width + x] : nil
  end

  def event(id)
    @events[id]
  end

  # This floor's own scene of that name, or nil.
  def scene(name)
    @scenes[name]
  end

  # ---- zones ----

  def dark?(x, y) = zone?(x, y, DARK)
  def quiet?(x, y) = zone?(x, y, QUIET)

  def zone?(x, y, bit)
    return false unless @zones && inside?(x, y)
    (@zones[y * @width + x] & bit) != 0
  end

  # What is drawn in cell (x, y): "up", "down" (stairs) or nil.
  def mark_at(x, y)
    id = event_id_at(x, y)
    id ? @events[id].mark : nil
  end

  # ---- automap: the cells the party has stood in ----

  # A dark cell is not mapped.
  def mark_seen(x, y)
    @seen[y * @width + x] = true if inside?(x, y) && !dark?(x, y)
  end

  def seen?(x, y)
    inside?(x, y) && @seen[y * @width + x]
  end

  # The seen cells, to keep while the floor itself is dropped.
  def seen_cells
    @seen
  end

  def restore_seen(cells)
    @seen = cells if cells.length == @seen.length
  end

  private

  def add_zone(bit, x0, y0, w, h)
    @zones ||= Array.new(@width * @height, 0)
    y = y0
    while y < y0 + h
      x = x0
      while x < x0 + w
        raise ArgumentError, "dungeon_tale: zone cell (#{x},#{y}) off the map" unless inside?(x, y)
        @zones[y * @width + x] |= bit
        x += 1
      end
      y += 1
    end
  end

  def set_one(x, y, dir, kind)
    return unless inside?(x, y)
    i = y * @width + x
    shift = dir * 2
    @sides[i] = (@sides[i] & ~(3 << shift)) | (kind << shift)
  end

  def parse(rows)
    y = 0
    while y < @height
      top = rows[y * 2]
      mid = rows[y * 2 + 1]
      bottom = rows[y * 2 + 2]
      x = 0
      while x < @width
        c = x * 2 + 1
        i = y * @width + x
        @sides[i] =
          kind_of(top[c]) |
          (kind_of(mid[c + 1]) << 2) |
          (kind_of(bottom[c]) << 4) |
          (kind_of(mid[c - 1]) << 6)
        id = mid[c]
        @event_ids[i] = id if id != " " && @events[id]
        x += 1
      end
      y += 1
    end
  end

  def kind_of(ch)
    case ch
    when "-", "|" then WALL
    when "D" then DOOR
    when "#" then GATE
    else OPEN
    end
  end
end
