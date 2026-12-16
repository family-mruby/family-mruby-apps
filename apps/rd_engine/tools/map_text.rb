# frozen_string_literal: true

# A map's source, scenario/src/maps/<map>.txt: read (make_maps.rb bakes
# from it) and written back keeping every line that was not changed byte
# for byte (the RPG editor, tools/rpg_editor, edits maps with it):
#
#   header lines ("tiles SET", "border CHAR", comments)
#   ---
#   the rows, one character a square
#   ---
#   commands: exit X Y MAP X Y [DIR], edge MAP X Y [DIR],
#             place NAME X Y [DIR], comments
#   --- regions                  (only on a map with regions painted)
#   comments, then the regions: one character a square, as the rows
#   are laid out: . none, 1 to 9 the square's region
#
# A region is a number painted on squares: `encounter ..., region: N` in
# the events meets its monsters only there, and player.region reads it
# (rd_engine 1.3.0). A map with none painted has no regions part.
#
# A place is a named square of this map. An exit or the edge may lead to
# one by its name instead of the numbers: exit X Y MAP NAME [DIR],
# edge MAP NAME [DIR] (DIR, when written, wins over the place's own).
# make_maps.rb turns the names into numbers when it bakes.
#
# This is the one place that layout is read. PC only.
class RdMapText
  class Invalid < StandardError; end

  SEP = /\A---\s*\z/
  REGION_SEP = /\A--- regions\s*\z/
  REGION_ROW = /\A[.1-9]+\z/
  REGION_HEAD = "# a square's region: . none, 1 to 9 (encounter region:, player.region)"
  NAME = /\A[a-z_][a-z0-9_]*\z/
  NUMBER = /\A-?\d+\z/
  DIRS = %w[down up left right].freeze
  # tx, ty: the numbers, or nil when place names the square.
  Exit = Struct.new(:line, :x, :y, :map, :tx, :ty, :place, :dir, keyword_init: true)
  Edge = Struct.new(:line, :map, :tx, :ty, :place, :dir, keyword_init: true)
  Place = Struct.new(:line, :name, :x, :y, :dir, keyword_init: true)

  attr_reader :head, :rows, :cmds, :path

  def self.read(path) = new(File.read(path, encoding: Encoding::UTF_8), path)

  def initialize(text, path = "map")
    @path = path
    @final_newline = text.end_with?("\n")
    lines = text.split("\n", -1)
    lines.pop if @final_newline
    seps = lines.each_index.select { |i| lines[i].match?(SEP) }
    raise Invalid, "#{path}: expected a header, ---, the rows, ---, the commands" unless seps.size == 2

    @head = lines[0...seps[0]]
    @sep = [lines[seps[0]], lines[seps[1]]]
    body = lines[(seps[0] + 1)...seps[1]]
    # Empty lines before and after the rows are kept so the file comes back
    # the same; one among them is refused.
    first = body.index { |l| !l.empty? } || body.size
    last = body.rindex { |l| !l.empty? } || -1
    @rows_before = first
    @rows_after = body.size - 1 - last
    @rows = first <= last ? body[first..last] : []
    raise Invalid, "#{path}: an empty line among the rows" if @rows.any?(&:empty?)

    rest = lines[(seps[1] + 1)..]
    at = rest.index { |l| l.match?(REGION_SEP) }
    @cmds = at ? rest[0...at] : rest
    read_regions(rest[at..]) if at
  end

  # The regions, a String a row (as the rows), or nil when none is painted.
  def regions = @regions&.dup

  # The region of square (x, y), 0 when none.
  def region_at(x, y)
    c = @regions&.[](y)&.[](x)
    c.nil? || c == "." ? 0 : c.to_i
  end

  # The regions replaced: rows of . and 1 to 9 the size of the map, or
  # nil (or every square .) to have none.
  def regions=(rows)
    rows = rows && Array(rows).map(&:to_s)
    if rows.nil? || rows.all? { |r| r.delete(".").empty? }
      @regions = nil
      return
    end
    unless rows.size == height && rows.all? { |r| r.size == width && r.match?(REGION_ROW) }
      raise Invalid, "#{@path}: the regions are #{width}x#{height} squares of . and 1 to 9"
    end

    @region_sep ||= "--- regions"
    @region_head ||= [REGION_HEAD]
    @regions = rows
  end

  def header(key)
    @head.each do |l|
      next if l.strip.empty? || l.start_with?("#")

      k, v = l.split
      return v if k == key
    end
    nil
  end

  def tiles = header("tiles")
  def border = header("border")
  def width = @rows.map(&:size).max || 0
  def height = @rows.size

  # The command lines (comments and empty lines left out), each split into
  # its words: [["exit", "3", "2", "field", ...], ...]
  def commands = @cmds.map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.map(&:split)

  def exits
    @cmds.each_with_index.filter_map do |l, i|
      f = l.strip.split
      next unless f[0] == "exit" && !l.start_with?("#")

      tx, ty, place, dir = dest(f[4..])
      Exit.new(line: i, x: f[1].to_i, y: f[2].to_i, map: f[3], tx: tx, ty: ty, place: place, dir: dir)
    end
  end

  def edge
    @cmds.each_with_index do |l, i|
      f = l.strip.split
      next unless f[0] == "edge"

      tx, ty, place, dir = dest(f[2..])
      return Edge.new(line: i, map: f[1], tx: tx, ty: ty, place: place, dir: dir)
    end
    nil
  end

  def places
    @cmds.each_with_index.filter_map do |l, i|
      f = l.strip.split
      next unless f[0] == "place"

      Place.new(line: i, name: f[1], x: f[2].to_i, y: f[3].to_i, dir: f[4])
    end
  end

  # The words after the map of an exit or edge: [tx, ty, place, dir].
  def dest(f)
    f[0].to_s.match?(NUMBER) ? [f[0].to_i, f[1].to_i, nil, f[2]] : [nil, nil, f[0], f[1]]
  end

  def to_h
    { name: File.basename(@path, ".txt"), tiles: tiles, border: border, width: width, height: height,
      rows: @rows, exits: exits.map(&:to_h), edge: edge&.to_h, places: places.map(&:to_h), regions: regions }
  end

  # The rows replaced (each the same length, as make_maps wants). The
  # regions, when there are any, are cut or grown (with .) to the new size
  # at the right and the bottom.
  def rows=(rows)
    rows = Array(rows).map(&:to_s)
    raise Invalid, "#{@path}: no rows" if rows.empty?
    raise Invalid, "#{@path}: rows differ in length" unless rows.all? { |r| r.size == rows[0].size }
    raise Invalid, "#{@path}: a row holds a space or a control character" if rows.any? { |r| r.match?(/[\s[:cntrl:]]/) }

    @rows = rows
    return unless @regions && (@regions.size != height || @regions[0].size != width)

    w = width
    cut = @regions.first(height).map { |r| r.size >= w ? r[0, w] : r + "." * (w - r.size) }
    self.regions = cut + ["." * w] * (height - cut.size)
  end

  # exits: [{line:, x:, y:, map:, tx:, ty:, place:, dir:}] (place, or tx
  # and ty); an exit with the line it was read from keeps that line when
  # nothing in it changed, one without (new) goes after the last exit.
  # edge: the same for the one edge line, or nil to drop it. places (nil:
  # leave them as they are): [{line:, name:, x:, y:, dir:}], new ones after
  # the last place (or before the first command).
  def set_commands(exits, edge, places = nil)
    exits = exits.map { |e| norm_exit(e) }
    old = self.exits.to_h { |e| [e.line, e] }
    keep = {}
    exits.each { |e| keep[e.line] = e if e.line && old[e.line] }
    out = []
    added = exits.reject { |e| e.line && old[e.line] }
    last_exit = old.keys.max
    old_edge = self.edge
    edge = edge && norm_edge(edge)
    old_places = self.places.to_h { |p| [p.line, p] }
    places = places&.map { |p| norm_place(p) }
    keep_places = {}
    places&.each { |p| keep_places[p.line] = p if p.line && old_places[p.line] }
    added_places = (places || []).reject { |p| p.line && old_places[p.line] }
    last_place = old_places.keys.max
    @cmds.each_with_index do |l, i|
      if old[i]
        e = keep[i]
        out << (e.nil? ? nil : same_exit?(old[i], e) ? l : exit_line(e))
      elsif old_edge && old_edge.line == i
        out << (edge.nil? ? nil : same_edge?(old_edge, edge) ? l : edge_line(edge))
      elsif old_places[i] && places
        p = keep_places[i]
        out << (p.nil? ? nil : same_place?(old_places[i], p) ? l : place_line(p))
      else
        out << l
      end
      out.concat(added.map { |e| exit_line(e) }) if i == last_exit
      out.concat(added_places.map { |p| place_line(p) }) if i == last_place
    end
    out.concat(added.map { |e| exit_line(e) }) if last_exit.nil?
    out << edge_line(edge) if edge && old_edge.nil?
    out.unshift(*added_places.map { |p| place_line(p) }) if last_place.nil?
    @cmds = out.compact
  end

  def to_s
    body = [""] * @rows_before + @rows + [""] * @rows_after
    lines = @head + [@sep[0]] + body + [@sep[1]] + @cmds
    lines += [@region_sep] + @region_head + @regions if @regions
    text = lines.join("\n")
    @final_newline ? "#{text}\n" : text
  end

  private

  # The lines from "--- regions" on: comments (and empty lines) first, then
  # one row a row of the map.
  def read_regions(lines)
    @region_sep = lines[0]
    body = lines[1..]
    first = body.index { |l| !(l.strip.empty? || l.start_with?("#")) } || body.size
    @region_head = body[0...first]
    rows = body[first..]
    unless rows.size == height && rows.all? { |r| r.size == width && r.match?(REGION_ROW) }
      raise Invalid, "#{@path}: after --- regions, #{height} rows of #{width} squares, each . or 1 to 9"
    end

    @regions = rows
  end

  def norm_exit(e)
    e = e.transform_keys(&:to_s)
    place, tx, ty = norm_dest(e)
    Exit.new(line: e["line"]&.to_i, x: Integer(e["x"]), y: Integer(e["y"]), map: word(e["map"], "map"),
             tx: tx, ty: ty, place: place, dir: dir(e["dir"]))
  end

  def norm_edge(e)
    e = e.transform_keys(&:to_s)
    place, tx, ty = norm_dest(e)
    Edge.new(line: e["line"]&.to_i, map: word(e["map"], "map"), tx: tx, ty: ty, place: place, dir: dir(e["dir"]))
  end

  def norm_place(p)
    p = p.transform_keys(&:to_s)
    Place.new(line: p["line"]&.to_i, name: word(p["name"], "place"), x: Integer(p["x"]), y: Integer(p["y"]),
              dir: dir(p["dir"]))
  end

  # [place, tx, ty]: a place's name, or the numbers.
  def norm_dest(e)
    return [word(e["place"], "place"), nil, nil] if blank(e["place"])

    [nil, Integer(e["tx"]), Integer(e["ty"])]
  end

  def word(v, what)
    v = v.to_s
    raise Invalid, "#{@path}: #{what} #{v.inspect}: a name is a-z, 0-9 and _" unless v.match?(NAME)

    v
  end

  def dir(v)
    v = blank(v)
    raise Invalid, "#{@path}: no direction #{v.inspect}" if v && !DIRS.include?(v)

    v
  end

  def blank(v) = v.nil? || v.to_s.empty? ? nil : v.to_s

  def same_exit?(a, b) = %i[x y map tx ty place dir].all? { |k| a[k] == b[k] }
  def same_edge?(a, b) = %i[map tx ty place dir].all? { |k| a[k] == b[k] }
  def same_place?(a, b) = %i[name x y dir].all? { |k| a[k] == b[k] }

  def exit_line(e) = ["exit", e.x, e.y, e.map, e.place || e.tx, e.place ? nil : e.ty, e.dir].compact.join(" ")
  def edge_line(e) = ["edge", e.map, e.place || e.tx, e.place ? nil : e.ty, e.dir].compact.join(" ")
  def place_line(p) = ["place", p.name, p.x, p.y, p.dir].compact.join(" ")
end
