# Make the maps the game loads from their readable sources.
#
#   ruby apps/rpg_demo/tools/make_maps.rb
#
# Reads apps/rpg_demo/scenario/game.json ("tilesets", "maps"),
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
#           bit 2 door, bit 3 locked (a door), bit 4 chest
#     EXIT  10 bytes an exit: u16 x, y, u8 map, u16 x, y, u8 direction
#     OPEN  256 bytes: for each over tile id, the over tile once opened
#           (a door: 0xFF, nothing; a chest: the open chest)
#
# The map is surrounded by PAD_X / PAD_Y squares of its border so the camera
# can always keep the leader in the middle. Coordinates in the sources, the
# game.json and the RdBin chunks are the map's own (0, 0 is its top-left
# square as written); the engine adds the pad.
# Directions: 0 down, 1 up, 2 left, 3 right, 255 keep. PC only (chunky_png).
require "json"
require_relative "rgb332"
require_relative "rdbin"

APP = File.expand_path("..", __dir__)
SRC = File.join(APP, "scenario", "src")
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

# Neighbour mask bits.
N = 1
E = 2
S = 4
W = 8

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

Entry = Struct.new(:char, :layer, :how, :x, :y, :w, :h, :on, :walk, :opened)

def read_tiles(name)
  path = File.join(SRC, "#{name}.tiles")
  art = nil
  entries = {}
  File.readlines(path, chomp: true).each_with_index do |line, i|
    f = line.split
    entry = f.size == 6 && f[0].size == 1 && %w[g o].include?(f[1])
    next if f.empty? || (line.start_with?("#") && !entry)   # "#" may be a map character
    if f[0] == "art"
      art = f[1]
      next
    end
    abort "#{path}:#{i + 1}: expected CHAR LAYER HOW X,Y ON WALK" unless f.size == 6 && f[0].size == 1
    xy = f[3].split(",").map { |s| Integer(s) }
    w, h = f[2] == "stamp" ? xy[2, 2] : [1, 1]
    walk = f[5]
    opened = nil
    if walk.start_with?("chest:")
      opened = walk.delete_prefix("chest:").split(",").map { |s| Integer(s) }
      walk = "chest"
    end
    abort "#{path}:#{i + 1}: WALK is walk, block, door, lock or chest:X,Y" unless %w[walk block door lock chest].include?(walk)
    abort "#{path}:#{i + 1}: a #{walk} must be an over tile" if %w[door lock chest].include?(walk) && f[1] != "o"
    entries[f[0]] = Entry.new(f[0], f[1], f[2], xy[0], xy[1], w, h, f[4] == "-" ? nil : f[4], walk, opened)
  end
  abort "#{path}: no art line" unless art
  { art: art, entries: entries }
end

def read_map(name)
  path = File.join(SRC, "maps", "#{name}.txt")
  parts = File.read(path).split(/^---\s*$/)
  abort "#{path}: expected a header, ---, the rows, ---, the commands" unless parts.size == 3
  head = {}
  parts[0].each_line do |l|
    next if l.strip.empty? || l.start_with?("#")
    k, v = l.split
    head[k] = v
  end
  rows = parts[1].lines.map(&:chomp).reject(&:empty?)
  width = rows.map(&:size).max
  abort "#{path}: rows differ in length" unless rows.all? { |r| r.size == width }
  cmds = parts[2].lines.map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.map(&:split)
  { name: name, path: path, tiles: head["tiles"], border: head["border"], rows: rows, cmds: cmds }
end

game = JSON.parse(File.read(File.join(APP, "scenario", "game.json")))
tilesets = game["tilesets"]
map_names = game["maps"]
sets = tilesets.to_h { |t| [t, read_tiles(t)] }
maps = map_names.map { |m| read_map(m) }

# Every square: [ground tile xy, over tile xy or nil, flags]
def build_cells(map, set)
  ent = set[:entries]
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
      m |= bit if c == own
    end
    m
  end
  pick = lambda do |e, x, y, ground|
    case e.how
    when "tile" then [e.x, e.y]
    when "auto" then auto_tile(e.x, e.y, mask.call(x, y, e.char, ground))
    when "blob3" then blob3_tile(e.x, e.y, mask.call(x, y, e.char, ground))
    when "wall" then WALL[mask.call(x, y, e.char, ground)].then { |dx, dy| [e.x + dx, e.y + dy] }
    when "stamp"
      dx = 0
      dx += 1 while x - dx - 1 >= 0 && char_at.call(x - dx - 1, y) == e.char
      dy = 0
      dy += 1 while y - dy - 1 >= 0 && char_at.call(x, y - dy - 1) == e.char
      [e.x + dx % e.w, e.y + dy % e.h]
    else abort "#{map[:tiles]}.tiles: unknown way #{e.how.inspect}"
    end
  end
  Array.new(bh) do |y|
    Array.new(bw) do |x|
      c = char_at.call(x, y)
      e = ent[c] || abort("#{map[:path]}: #{c.inspect} is not in #{map[:tiles]}.tiles")
      g = ground_of.call(c)
      ground = pick.call(ent[g], x, y, true)
      over = e.layer == "o" ? pick.call(e, x, y, false) : nil
      flags = case e.walk
              when "block" then BLOCK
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

cells = {}
maps.each do |m|
  abort "#{m[:path]}: unknown tiles #{m[:tiles].inspect}" unless sets[m[:tiles]]
  cells[m[:name]] = build_cells(m, sets[m[:tiles]])
end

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
    closed = reg[[e.x, e.y]] or next
    table[closed] = e.walk == "chest" ? (reg[e.opened] ||= reg.size) : EMPTY
  end
  opens[t] = table.pack("C*")
end
tilesets.each do |t|
  reg = ids[t]
  abort "#{t}: #{reg.size} tiles, at most #{EMPTY} fit" if reg.size > EMPTY
  src = ChunkyPNG::Image.from_file(File.join(APP, "art", sets[t][:art]))
  rows = (reg.size + SHEET_COLS - 1) / SHEET_COLS
  out = RGB332.sheet(SHEET_COLS * 16, [rows, 1].max * 16)
  reg.each { |(sx, sy), id| RGB332.blit(src, sx * 16, sy * 16, 16, 16, out, (id % SHEET_COLS) * 16, (id / SHEET_COLS) * 16) }
  path = File.join(APP, "scenario", "gfx", "tiles_#{t}.png")
  out.save(path, :best_compression)
  puts "wrote #{path} (#{reg.size} tiles, #{File.size(path)} bytes)"
end

Dir.mkdir(File.join(APP, "scenario", "maps")) unless Dir.exist?(File.join(APP, "scenario", "maps"))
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
      tx, ty = Integer(c[4]), Integer(c[5])
      abort "#{where}: #{c[3]} (#{tx}, #{ty}) cannot be stood on" unless walkable.call(c[3], tx, ty)
      exits << [x, y, to, tx, ty, dir_of(c[6], where)].pack("vvCvvC")
    when "edge"
      to = map_names.index(c[1]) || abort("#{where}: no map #{c[1]}")
      tx, ty = Integer(c[2]), Integer(c[3])
      abort "#{where}: #{c[1]} (#{tx}, #{ty}) cannot be stood on" unless walkable.call(c[1], tx, ty)
      edge = [to, tx, ty, dir_of(c[4], where)]
    else abort "#{where}: unknown command"
    end
  end
  info = [PAD_X, PAD_Y, w, h, tilesets.index(m[:tiles]), edge[0], edge[1], edge[2], edge[3]].pack("vvvvCCvvC")
  ground = grid.flatten(1).map { |g, _, _| reg[g] }
  over = grid.flatten(1).map { |_, o, _| o ? reg[o] : EMPTY }
  fmap = "FMAP".b + [1, 16, bw, bh, 2, SHEET_COLS, 0, 0, 0, 0, 0, 0].pack("CCvvCCvvCCCC") +
         ground.pack("C*") + over.pack("C*")
  cell = grid.flatten(1).map { |_, _, f| f }.pack("C*")
  path = File.join(APP, "scenario", "maps", "#{m[:name]}.rdb")
  RdBinWriter.write(path, { "INFO" => info, "FMAP" => fmap, "CELL" => cell, "EXIT" => exits,
                            "OPEN" => opens[m[:tiles]] })
  puts "wrote #{path} (#{w}x#{h}, bordered #{bw}x#{bh}, #{exits.bytesize / 10} exits, #{File.size(path)} bytes)"
end

start = game["start"]
abort "game.json start: (#{start['x']}, #{start['y']}) on #{start['map']} cannot be stood on" unless
  walkable.call(start["map"], start["x"], start["y"])
