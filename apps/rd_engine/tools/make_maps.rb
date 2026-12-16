# Make the maps a game loads from their readable sources.
#
#   ruby apps/rd_engine/tools/make_maps.rb GAME_DIR [--preview DIR]
#
# GAME_DIR is the game (apps/rpg_demo, apps/<id>). Reads its
# scenario/game.json ("tilesets", "maps"),
# scenario/src/<tileset>.tiles (what each map character means; the format is
# in world.tiles) and scenario/src/maps/<map>.txt, and writes:
#
#   scenario/gfx/tiles_<tileset>.png  only the tiles the maps use, 16 to a row
#   scenario/maps/<map>.rdb           an RdBin file (tools/rdbin.rb) with
#     INFO  u16 pad_x, pad_y, width, height (the map as written, without the
#           border), u8 tileset index, u8 edge map index (255: none),
#           u16 edge x, edge y, u8 edge direction
#     FMAP  the board's TileMap packed form: 2 layers (ground, over), 0xFF empty
#     CELL  one byte a square of the bordered map: bit 0 blocked, bit 1 border,
#           bit 2 door, bit 3 locked (a door), bit 4 chest, bit 5 counter
#     EXIT  10 bytes an exit: u16 x, y, u8 map, u16 x, y, u8 direction
#     PLAC  (when it has any) the map's named places (place NAME X Y [DIR]), each: u8 name
#           length, the name, u16 x, y, u8 direction (warp and outside
#           in the events name them; exits and edges are baked as numbers)
#     OPEN  256 bytes: for each over tile id, the over tile once opened
#           (a door: 0xFF, nothing; a chest: the open chest)
#     REGN  (when any square has one) one byte a square of the map as written
#           (no border), row by row: its region, 0 none or 1 to 9 (the
#           source's "--- regions" part; rd_engine 1.3.0 reads it)
#
# The map is surrounded by PAD_X / PAD_Y squares of its border so the camera
# can always keep the leader in the middle. Coordinates in the sources, the
# game.json and the RdBin chunks are the map's own (0, 0 is its top-left
# square as written); the engine adds the pad.
# Directions: 0 down, 1 up, 2 left, 3 right, 255 keep. PC only (chunky_png).
require "json"
require_relative "rgb332"
require_relative "rdbin"
require_relative "map_text"

# The game whose files these are: make_maps' first argument, or use_game
# (the RPG editor, which loads this file for its definitions).
def use_game(dir) = (@game_dir = File.expand_path(dir))
def game_dir = @game_dir || abort("which game? give its directory (apps/<id>)")
def game_file(*parts) = File.join(game_dir, *parts)

PAD_X = 14
PAD_Y = 8
SHEET_COLS = 16
EMPTY = 0xFF
DIRS = { "down" => 0, "up" => 1, "left" => 2, "right" => 3 }.freeze
BLOCK = 1
BORDER = 2
DOOR = 4
LOCK = 8
CHEST = 16
COUNTER = 32

# Neighbour mask bits.
N = 1
E = 2
S = 4
W = 8
NE = 16
SE = 32
SW = 64
NW = 128

# "auto": strips and a blob, laid out as Puny World's dirt and water
# (a vertical strip at x0, the lone tile under it, a horizontal strip to its
# right, and a 3x3 blob 7 columns to the right).
def auto_tile(x0, y0, m)
  bx = x0 + 7
  case m
  when 0 then [x0, y0 + 3]
  when N then [x0, y0 + 2]
  when S then [x0, y0]
  when N | S then [x0, y0 + 1]
  when E then [x0 + 1, y0 + 3]
  when W then [x0 + 3, y0 + 3]
  when E | W then [x0 + 2, y0 + 3]
  else
    [bx + ((m & W).zero? ? 0 : (m & E).zero? ? 2 : 1),
     y0 + ((m & N).zero? ? 0 : (m & S).zero? ? 2 : 1)]
  end
end

# "wall": Puny Dungeon's thin walls, a 4x4 block.
WALL = {
  0 => [0, 3], N => [0, 2], S => [0, 0], N | S => [0, 1],
  E => [1, 3], W => [3, 3], E | W => [2, 3],
  E | S => [1, 0], S | W => [3, 0], N | E => [1, 2], N | W => [3, 2],
  E | S | W => [2, 0], N | E | S => [1, 1], N | S | W => [3, 1], N | E | W => [2, 2],
  N | E | S | W => [2, 1]
}.freeze

# "blob3": a 3x3 block, edges where the neighbour differs.
def blob3_tile(x0, y0, m)
  [x0 + ((m & W).zero? ? 0 : (m & E).zero? ? 2 : 1),
   y0 + ((m & N).zero? ? 0 : (m & S).zero? ? 2 : 1)]
end

# "forest": Puny World's square forest, a 3x3 block (one whole tree to a
# square) and the inner corners 3 columns to its right (a 2x3 block: NW, NE /
# SW, SE / NW+SE, NE+SW, the diagonal squares that are not forest). Each tree
# reaches into the squares around it, so a forest must be at least 2 squares
# thick both ways and every square of it must have a piece; make_maps stops
# on a shape it cannot draw (use single trees there).
FOREST_INNER = { 0 => [1, 1], NW => [3, 0], NE => [4, 0], SW => [3, 1], SE => [4, 1],
                 NW | SE => [3, 2], NE | SW => [4, 2] }.freeze

def forest_tile(x0, y0, m, open, where)
  return forest_wrong(where, "a forest must be 2 squares thick (north-south)", x0, y0) if (m & (N | S)).zero?
  return forest_wrong(where, "a forest must be 2 squares thick (east-west)", x0, y0) if (m & (E | W)).zero?
  # The diagonals between two forest neighbours must be forest too, except
  # in the middle of the forest, where the inner corners draw them.
  inner = 0
  inner |= NE if (m & (N | E)) == (N | E)
  inner |= SE if (m & (S | E)) == (S | E)
  inner |= SW if (m & (S | W)) == (S | W)
  inner |= NW if (m & (N | W)) == (N | W)
  miss = open & inner
  if m == (N | E | S | W)
    dx, dy = FOREST_INNER[miss] || (return forest_wrong(where, "no forest piece for these open corners", x0, y0))
    return [x0 + dx, y0 + dy]
  end
  return forest_wrong(where, "an edge of the forest has an open corner beside it", x0, y0) unless miss.zero?
  blob3_tile(x0, y0, m)
end

# Every square a forest cannot draw is listed before make_maps stops.
WRONG = []
def forest_wrong(where, what, x0, y0)
  WRONG << "#{where}: #{what}"
  [x0 + 1, y0 + 1]
end

# "kwall": Kenney's wall tops, a 7x2 block (picked by the four neighbours of
# the same CHAR or ON). A wall top with no wall to its south shows its face
# there: write the face as its own CHARs ("ends").
KWALL = {
  E => [0, 0], E | W => [1, 0], W => [2, 0], E | S => [3, 0], S | W => [4, 0],
  N | E | S => [5, 0], N | E | W => [6, 0],
  S => [0, 1], N | E | S | W => [1, 1], N | S => [2, 1], N | E => [3, 1], N | W => [4, 1],
  N | S | W => [5, 1], E | S | W => [6, 1]
}.freeze

# "kpath": Kenney's dirt, a 5x6 block at X,Y: 1-wide paths by the four
# neighbours, and where the dirt is 2 squares wide or more a 3x3 blob (from
# X+2,Y+2) with inner corners (X..X+1, Y+2..Y+3: open SE, SW / NE, NW).
KPATH_THIN = {
  E | S | W => [0, 0], N | S | W => [1, 0], E | S => [2, 0], S | W => [3, 0], N | S => [4, 0],
  N | E | S => [0, 1], N | E | W => [1, 1], N | E => [2, 1], N | W => [3, 1], E | W => [4, 1],
  N => [0, 4], S => [1, 4], W => [0, 5], E => [1, 5], N | E | S | W => [2, 5], 0 => [3, 5]
}.freeze
KPATH_INNER = { SE => [0, 2], SW => [1, 2], NE => [0, 3], NW => [1, 3] }.freeze

def kpath_tile(x0, y0, m, open)
  wide = [[N | E, NE], [E | S, SE], [S | W, SW], [W | N, NW]].any? { |sides, diag| (m & sides) == sides && (open & diag).zero? }
  return KPATH_THIN[m].then { |dx, dy| [x0 + dx, y0 + dy] } unless wide
  if m == (N | E | S | W)
    dx, dy = KPATH_INNER[open] || [3, 3]
    return [x0 + dx, y0 + dy]
  end
  blob3_tile(x0 + 2, y0 + 2, m)
end

# One picture on a sheet: [art name, x, y] in squares of that art.
Spot = Struct.new(:art, :x, :y)

Entry = Struct.new(:char, :layer, :how, :art, :x, :y, :w, :h, :on, :walk, :opened, :spots)

# "[ART:]X,Y[,W,H]" -> [art, numbers]
def parse_spot(text, where)
  art, xy = text.include?(":") ? text.split(":", 2) : ["", text]
  [art, xy.split(",").map { |v| Integer(v) }]
rescue ArgumentError
  abort "#{where}: bad place #{text.inspect}"
end

def read_tiles(name)
  path = game_file("scenario", "src", "#{name}.tiles")
  arts = {}
  entries = {}
  kin = Hash.new { |h, c| h[c] = [c] }
  prefabs = {}
  last = nil
  File.readlines(path, chomp: true).each_with_index do |line, i|
    f = line.split
    # prefab NAME, then its rows: "| CELL CELL ..." (a CELL is [ART:]X,Y,
    # several joined by +, or . for nothing). A stamp of @NAME draws it.
    if f[0] == "prefab"
      last = prefabs["@#{f[1]}"] = []
      next
    end
    if f[0] == "|"
      abort "#{path}:#{i + 1}: a | row outside a prefab" unless last
      last << f[1..].map { |c| c == "." ? [] : c.split("+").map { |t| parse_spot(t, "#{path}:#{i + 1}") } }
      next
    end
    entry = f.size == 6 && f[0].size == 1 && %w[g o].include?(f[1])
    next if f.empty? || (line.start_with?("#") && !entry)   # "#" may be a map character
    # kin CHARS: these characters count as one another to the shape of each
    # (a cliff on a plateau, its top, its stairs and what stands on it)
    if f[0] == "kin"
      f[1].each_char { |c| kin[c] = f[1].chars }
      next
    end
    if f[0] == "art"
      # art PATH (the default, 16x16 squares edge to edge), or
      # art NAME PATH PITCH (squares PITCH apart: Kenney's sheets have a 1 px gap)
      f.size == 2 ? arts[""] = [f[1], 16] : arts[f[1]] = [f[2], Integer(f[3])]
      next
    end
    where = "#{path}:#{i + 1}"
    abort "#{where}: expected CHAR LAYER HOW X,Y ON WALK" unless f.size == 6 && f[0].size == 1
    # X,Y may be several pictures drawn on each other ("tile": A+B) or, for
    # "ends", the three ends L/M/R
    if f[2] == "stamp" && f[3].start_with?("@")
      grid = prefabs[f[3]] || abort("#{where}: no prefab #{f[3]}")
      art, xy = f[3], [0, 0]
      w, h = grid.map(&:size).max, grid.size
      spots = [[art, xy]]
    else
      spots = f[3].split(/[+\/]/).map { |t| parse_spot(t, where) }
      art, xy = spots[0]
      w, h = f[2] == "stamp" ? xy[2, 2] : [1, 1]
    end
    spots = spots.map { |a, v| Spot.new(a, v[0], v[1]) }
    walk = f[5]
    opened = nil
    # chest:X,Y (the open chest), door:X,Y / lock:X,Y (the open doorway; a
    # plain door or lock leaves nothing on the square once open)
    if walk =~ /\A(chest|door|lock):(.+)\z/
      walk = $1
      a, v = parse_spot($2, where)
      opened = [Spot.new(a, v[0], v[1])]
    end
    abort "#{path}:#{i + 1}: WALK is walk, block, counter, door[:X,Y], lock[:X,Y] or chest:X,Y" unless %w[walk block counter door lock chest].include?(walk)
    abort "#{path}:#{i + 1}: a #{walk} must be an over tile" if %w[door lock chest].include?(walk) && f[1] != "o"
    entries[f[0]] = Entry.new(f[0], f[1], f[2], art, xy[0], xy[1], w, h, f[4] == "-" ? nil : f[4], walk, opened, spots)
  end
  abort "#{path}: no art line" if arts.empty?
  prefabs.each { |name, grid| arts[name] = [grid, 16] }
  entries.each_value do |e|
    (e.spots + (e.opened || [])).each { |sp| abort "#{path}: #{e.char}: no art #{sp.art.inspect}" unless arts[sp.art] }
  end
  { arts: arts, entries: entries, kin: kin }
end

# The pictures of a tile set: { name => [ChunkyPNG image, pitch] }. A prefab
# is drawn from the sheets into a picture of its own.
def load_arts(set)
  files = set[:arts].reject { |name, _| name.start_with?("@") }
  arts = files.transform_values { |file, pitch| [ChunkyPNG::Image.from_file(game_file("art", file)), pitch] }
  set[:arts].each do |name, (grid, _)|
    next unless name.start_with?("@")
    img = ChunkyPNG::Image.new(grid.map(&:size).max * 16, grid.size * 16, ChunkyPNG::Color::TRANSPARENT)
    grid.each_with_index do |row, y|
      row.each_with_index do |stack, x|
        stack.each do |art, (sx, sy)|
          src, pitch = arts[art] || abort("prefab #{name}: no art #{art.inspect}")
          img.compose!(src.crop(sx * pitch, sy * pitch, 16, 16), x * 16, y * 16)
        end
      end
    end
    arts[name] = [img, 16]
  end
  arts
end

def read_map(name)
  path = game_file("scenario", "src", "maps", "#{name}.txt")
  text = begin
    RdMapText.read(path)
  rescue RdMapText::Invalid => e
    abort e.message
  end
  rows = text.rows
  width = rows.map(&:size).max
  abort "#{path}: rows differ in length" unless rows.all? { |r| r.size == width }
  { name: name, path: path, tiles: text.tiles, border: text.border, rows: rows, cmds: text.commands,
    regions: text.regions }
end

# Each map's named places: { map => { name => [x, y, direction] } }. A name
# is said once on its map, and the square is on the map.
def read_places(maps)
  maps.to_h do |m|
    w = m[:rows][0].size
    h = m[:rows].size
    places = {}
    m[:cmds].each do |c|
      next unless c[0] == "place"

      where = "#{m[:path]}: #{c.join(' ')}"
      abort "#{where}: expected place NAME X Y [DIR]" unless c.size.between?(4, 5)
      abort "#{where}: a name is a-z, 0-9 and _" unless c[1].match?(RdMapText::NAME)
      abort "#{where}: #{c[1]} is said twice" if places[c[1]]
      x, y = Integer(c[2]), Integer(c[3])
      abort "#{where}: (#{x}, #{y}) is outside the map" unless x.between?(0, w - 1) && y.between?(0, h - 1)
      places[c[1]] = [x, y, dir_of(c[4], where)]
    end
    [m[:name], places]
  end
end

# Where an exit or the edge leads: [x, y, direction] from the words after
# its map (X Y [DIR], or NAME [DIR]: the place's square and, unless DIR is
# written, its direction).
def dest_of(places, map, words, where)
  if words[0].to_s.match?(RdMapText::NUMBER)
    abort "#{where}: expected X Y [DIR]" unless words.size.between?(2, 3)
    return [Integer(words[0]), Integer(words[1]), dir_of(words[2], where)]
  end
  abort "#{where}: expected NAME [DIR] or X Y [DIR]" unless words.size.between?(1, 2)
  x, y, dir = places[map]&.[](words[0]) || abort("#{where}: #{map} has no place #{words[0]}")
  [x, y, words[1] ? dir_of(words[1], where) : dir]
end

# Every square: [ground tile xy, over tile xy or nil, flags]
def build_cells(map, set)
  ent = set[:entries]
  kin = set[:kin]
  rows = map[:rows]
  bw = rows[0].size + PAD_X * 2
  bh = rows.size + PAD_Y * 2
  border = map[:border]
  char_at = lambda do |x, y|
    sx = x - PAD_X
    sy = y - PAD_Y
    return border if sy < 0 || sy >= rows.size || sx < 0 || sx >= rows[0].size
    rows[sy][sx]
  end
  ground_of = lambda do |c|
    e = ent[c] || abort("#{map[:path]}: #{c.inspect} is not in #{map[:tiles]}.tiles")
    e.layer == "g" ? c : e.on
  end
  mask = lambda do |x, y, own, ground|
    m = 0
    [[0, -1, N], [1, 0, E], [0, 1, S], [-1, 0, W]].each do |dx, dy, bit|
      nx = x + dx
      ny = y + dy
      nx = x if nx < 0 || nx >= bw
      ny = y if ny < 0 || ny >= bh
      c = char_at.call(nx, ny)
      c = ground_of.call(c) if ground
      m |= bit if kin[own].include?(c)
    end
    m
  end
  # A neighbour that a face ("ends") runs on into: the same face, or a wall.
  joins = lambda do |x, y, own|
    c = ground_of.call(char_at.call(x.clamp(0, bw - 1), y))
    c == own || ent[c].how == "kwall"
  end
  # The diagonal squares that are not CHAR (or, for a ground, not on it).
  open_corners = lambda do |x, y, own, ground|
    [[1, -1, NE], [1, 1, SE], [-1, 1, SW], [-1, -1, NW]].sum do |dx, dy, bit|
      c = char_at.call((x + dx).clamp(0, bw - 1), (y + dy).clamp(0, bh - 1))
      c = ground_of.call(c) if ground
      kin[own].include?(c) ? 0 : bit
    end
  end
  where_at = ->(x, y) { "#{map[:path]}: (#{x - PAD_X}, #{y - PAD_Y})" }
  pick = lambda do |e, x, y, ground|
    return e.spots if e.how == "tile"
    # one of the pictures A/B/..., the same for a square every time
    return [e.spots[((x * 73_856_093) ^ (y * 19_349_663)) % e.spots.size]] if e.how == "vary"
    if e.how == "ends"
      i = joins.call(x - 1, y, e.char) ? (joins.call(x + 1, y, e.char) ? 1 : 2) : (joins.call(x + 1, y, e.char) ? 0 : 1)
      return [e.spots[i]]
    end
    xy = case e.how
    when "auto" then auto_tile(e.x, e.y, mask.call(x, y, e.char, ground))
    when "blob3" then blob3_tile(e.x, e.y, mask.call(x, y, e.char, ground))
    when "kpath"
      kpath_tile(e.x, e.y, mask.call(x, y, e.char, ground), open_corners.call(x, y, e.char, ground))
    when "kwall"
      m = mask.call(x, y, e.char, ground)
      d = KWALL[m] || (WRONG << "#{where_at.call(x, y)}: no wall piece for this shape" and [1, 1])
      [e.x + d[0], e.y + d[1]]
    when "forest"
      forest_tile(e.x, e.y, mask.call(x, y, e.char, ground), open_corners.call(x, y, e.char, ground), where_at.call(x, y))
    when "wall" then WALL[mask.call(x, y, e.char, ground)].then { |dx, dy| [e.x + dx, e.y + dy] }
    when "stamp"
      dx = 0
      dx += 1 while x - dx - 1 >= 0 && char_at.call(x - dx - 1, y) == e.char
      dy = 0
      dy += 1 while y - dy - 1 >= 0 && char_at.call(x, y - dy - 1) == e.char
      [e.x + dx % e.w, e.y + dy % e.h]
    else abort "#{map[:tiles]}.tiles: unknown way #{e.how.inspect}"
    end
    [Spot.new(e.art, xy[0], xy[1])]
  end
  Array.new(bh) do |y|
    Array.new(bw) do |x|
      c = char_at.call(x, y)
      e = ent[c] || abort("#{map[:path]}: #{c.inspect} is not in #{map[:tiles]}.tiles")
      g = ground_of.call(c)
      ground = pick.call(ent[g], x, y, true)
      ground = pick.call(ent[ent[g].on], x, y, true) + ground if ent[g].on   # a ground on another
      over = e.layer == "o" ? pick.call(e, x, y, false) : nil
      flags = case e.walk
              when "block" then BLOCK
              when "counter" then BLOCK | COUNTER
              when "door" then BLOCK | DOOR
              when "lock" then BLOCK | DOOR | LOCK
              when "chest" then BLOCK | CHEST
              else 0
              end
      inside = x >= PAD_X && y >= PAD_Y && x < PAD_X + rows[0].size && y < PAD_Y + rows.size
      flags |= BORDER | BLOCK unless inside
      [ground, over, flags]
    end
  end
end

def dir_of(word, where)
  return 255 if word.nil?
  DIRS[word] || abort("#{where}: unknown direction #{word.inspect}")
end

# Bake every map (and, with --preview DIR, draw them). The definitions above
# are what the RPG editor (tools/rpg_editor) loads; it does not run this.
def make_maps(argv)
  use_game(argv[0]) if argv[0] && !argv[0].start_with?("--")
  game = JSON.parse(File.read(game_file("scenario", "game.json")))
  tilesets = game["tilesets"]
  map_names = game["maps"]
  sets = tilesets.to_h { |t| [t, read_tiles(t)] }
  maps = map_names.map { |m| read_map(m) }
  places = read_places(maps)

  cells = {}
  maps.each do |m|
    abort "#{m[:path]}: unknown tiles #{m[:tiles].inspect}" unless sets[m[:tiles]]
    cells[m[:name]] = build_cells(m, sets[m[:tiles]])
  end
  abort WRONG.join("\n") unless WRONG.empty?

  walkable = lambda do |name, x, y|
    c = cells[name][y + PAD_Y]&.[](x + PAD_X)
    c && (c[2] & BLOCK).zero? && x >= 0 && y >= 0
  end

  # The packed sheets: tile ids in the order first met.
  ids = tilesets.to_h { |t| [t, {}] }
  maps.each do |m|
    reg = ids[m[:tiles]]
    cells[m[:name]].each { |row| row.each { |g, o, _| [g, o].compact.each { |t| reg[t] ||= reg.size } } }
  end
  # What an opened door or chest turns into, by over tile id (0xFF: nothing).
  opens = {}
  tilesets.each do |t|
    reg = ids[t]
    table = Array.new(256, EMPTY)
    sets[t][:entries].each_value do |e|
      next unless %w[door lock chest].include?(e.walk)
      abort "#{t}.tiles: #{e.char}: a #{e.walk} must be a single tile" unless e.how == "tile"
      closed = reg[e.spots] or next
      table[closed] = e.opened ? (reg[e.opened] ||= reg.size) : EMPTY
    end
    opens[t] = table.pack("C*")
  end
  Dir.mkdir(game_file("scenario", "gfx")) unless Dir.exist?(game_file("scenario", "gfx"))
  tilesets.each do |t|
    reg = ids[t]
    abort "#{t}: #{reg.size} tiles, at most #{EMPTY} fit" if reg.size > EMPTY
    srcs = load_arts(sets[t])
    rows = (reg.size + SHEET_COLS - 1) / SHEET_COLS
    out = RGB332.sheet(SHEET_COLS * 16, [rows, 1].max * 16)
    reg.each do |spots, id|
      spots.each do |sp|   # drawn in order, each on the last
        src, pitch = srcs[sp.art]
        RGB332.blit(src, sp.x * pitch, sp.y * pitch, 16, 16, out, (id % SHEET_COLS) * 16, (id / SHEET_COLS) * 16)
      end
    end
    path = game_file("scenario", "gfx", "tiles_#{t}.png")
    out.save(path, :best_compression)
    puts "wrote #{path} (#{reg.size} tiles, #{File.size(path)} bytes)"
  end

  Dir.mkdir(game_file("scenario", "maps")) unless Dir.exist?(game_file("scenario", "maps"))
  maps.each do |m|
    grid = cells[m[:name]]
    reg = ids[m[:tiles]]
    bw = grid[0].size
    bh = grid.size
    w = m[:rows][0].size
    h = m[:rows].size
    edge = [255, 0, 0, 255]
    exits = +""
    m[:cmds].each do |c|
      where = "#{m[:path]}: #{c.join(' ')}"
      case c[0]
      when "exit"
        x, y = Integer(c[1]), Integer(c[2])
        abort "#{where}: (#{x}, #{y}) is outside the map" unless x.between?(0, w - 1) && y.between?(0, h - 1)
        to = map_names.index(c[3]) || abort("#{where}: no map #{c[3]}")
        tx, ty, dir = dest_of(places, c[3], c[4..], where)
        abort "#{where}: #{c[3]} (#{tx}, #{ty}) cannot be stood on" unless walkable.call(c[3], tx, ty)
        exits << [x, y, to, tx, ty, dir].pack("vvCvvC")
      when "edge"
        to = map_names.index(c[1]) || abort("#{where}: no map #{c[1]}")
        tx, ty, dir = dest_of(places, c[1], c[2..], where)
        abort "#{where}: #{c[1]} (#{tx}, #{ty}) cannot be stood on" unless walkable.call(c[1], tx, ty)
        edge = [to, tx, ty, dir]
      when "place" then nil   # read_places
      else abort "#{where}: unknown command"
      end
    end
    info = [PAD_X, PAD_Y, w, h, tilesets.index(m[:tiles]), edge[0], edge[1], edge[2], edge[3]].pack("vvvvCCvvC")
    ground = grid.flatten(1).map { |g, _, _| reg[g] }
    over = grid.flatten(1).map { |_, o, _| o ? reg[o] : EMPTY }
    fmap = "FMAP".b + [1, 16, bw, bh, 2, SHEET_COLS, 0, 0, 0, 0, 0, 0].pack("CCvvCCvvCCCC") +
           ground.pack("C*") + over.pack("C*")
    cell = grid.flatten(1).map { |_, _, f| f }.pack("C*")
    path = game_file("scenario", "maps", "#{m[:name]}.rdb")
    plac = places[m[:name]].map { |n, (x, y, d)| [n.bytesize].pack("C") + n.b + [x, y, d].pack("vvC") }.join.b
    chunks = { "INFO" => info, "FMAP" => fmap, "CELL" => cell, "EXIT" => exits, "OPEN" => opens[m[:tiles]] }
    chunks["PLAC"] = plac unless plac.empty?
    chunks["REGN"] = m[:regions].join.tr(".", "0").bytes.map { |b| b - 48 }.pack("C*") if m[:regions]&.any? { |r| r.match?(/[1-9]/) }
    RdBinWriter.write(path, chunks)
    puts "wrote #{path} (#{w}x#{h}, bordered #{bw}x#{bh}, #{exits.bytesize / 10} exits, #{File.size(path)} bytes)"
  end

  # --preview DIR: each map as written (no border), drawn from the source art at
  # full colour, for looking the maps over on the PC.
  if (i = argv.index("--preview"))
    dir = argv[i + 1] || abort("--preview needs a directory")
    Dir.mkdir(dir) unless Dir.exist?(dir)
    arts = tilesets.to_h do |t|
      [t, load_arts(sets[t])]
    end
    maps.each do |m|
      srcs = arts[m[:tiles]]
      w = m[:rows][0].size
      h = m[:rows].size
      img = ChunkyPNG::Image.new(w * 16, h * 16, ChunkyPNG::Color::BLACK)
      h.times do |y|
        w.times do |x|
          g, o, = cells[m[:name]][y + PAD_Y][x + PAD_X]
          (g + (o || [])).each do |sp|
            src, pitch = srcs[sp.art]
            img.compose!(src.crop(sp.x * pitch, sp.y * pitch, 16, 16), x * 16, y * 16)
          end
        end
      end
      img.save(File.join(dir, "#{m[:name]}.png"))
    end
    puts "previews in #{dir}"
  end

  start = game["start"]
  abort "game.json start: (#{start['x']}, #{start['y']}) on #{start['map']} cannot be stood on" unless
    walkable.call(start["map"], start["x"], start["y"])
end

make_maps(ARGV) if __FILE__ == $PROGRAM_NAME
