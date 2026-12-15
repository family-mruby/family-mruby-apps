# frozen_string_literal: true

# What the map characters look like, taken from the game's own
# tools/make_maps.rb so the editor draws a map exactly as the bake does:
# its definitions (read_tiles, load_arts, build_cells and the shape tables)
# are loaded into a module of their own; the part of the script that reads
# every map and writes the files is not run (only its top-level `def`s,
# constants and requires are evaluated, found with Prism). Its `abort`
# raises here.
require "json"
require "prism"

module RpgEditor
  class ToolAbort < StandardError; end

  class Tiles
    KEEP = [Prism::DefNode, Prism::ConstantWriteNode].freeze

    def self.load_make_maps(app_dir)
      path = File.join(app_dir, "tools", "make_maps.rb")
      src = File.read(path, encoding: Encoding::UTF_8)
      res = Prism.parse(src)
      raise ToolAbort, "#{path}: #{res.errors.first.message}" unless res.success?

      mod = Module.new
      mod.module_eval do
        def abort(msg = nil) = raise(RpgEditor::ToolAbort, msg.to_s)
      end
      found = []
      res.value.statements.body.each do |node|
        req = node.is_a?(Prism::CallNode) && %i[require require_relative].include?(node.name) && node.receiver.nil?
        next unless req || KEEP.any? { |k| node.is_a?(k) }

        found << node.name if node.is_a?(Prism::DefNode)
        mod.module_eval(node.slice, path, node.location.start_line)
      end
      missing = %i[read_tiles load_arts build_cells] - found
      raise ToolAbort, "#{path}: the editor needs #{missing.join(', ')} and did not find it" unless missing.empty?

      mod.extend(mod)
      mod
    end

    attr_reader :name, :mm

    def initialize(app_dir, name, mm)
      @app_dir = app_dir
      @name = name
      @mm = mm
      @set = mm.read_tiles(name)
      @arts = nil
    end

    def set = @set

    # [{name, pitch, url}] in a fixed order: spots refer to them by index.
    def art_list
      @art_list ||= @set[:arts].map do |n, (_, pitch)|
        { name: n, pitch: n.start_with?("@") ? 16 : pitch,
          url: "/api/tilesets/#{@name}/art/#{n.empty? ? '_' : n}.png" }
      end
    end

    def art_index = @art_index ||= art_list.each_with_index.to_h { |a, i| [a[:name], i] }

    # The PNG bytes of one picture of the set: an art file as it is, a
    # prefab drawn from the sheets.
    def art_png(n)
      n = "" if n == "_"
      raise ToolAbort, "#{@name}: no art #{n.inspect}" unless @set[:arts].key?(n)
      return File.binread(File.join(@app_dir, "art", @set[:arts][n][0])) unless n.start_with?("@")

      @arts ||= @mm.load_arts(@set)
      @arts[n][0].to_blob
    end

    def spots(list) = list.map { |s| [art_index.fetch(s.art), s.x, s.y] }

    # The palette: each character with a picture of it: a shaped one
    # (auto, blob3, forest, wall, kwall, kpath) the top-left corner of a 3x3
    # block of it on plain ground, so its edge shows; else (or when that
    # shape cannot be drawn) the middle of a field of itself; a stamp its
    # top-left square.
    def palette
      @set[:entries].values.map do |e|
        pic = begin
          if e.how == "stamp"
            g = e.on && @set[:entries][e.on] ? sample(e.on)[0] : []
            g + [@mm::Spot.new(e.art, e.x, e.y)]
          else
            g, o = SHAPED.include?(e.how) ? (corner(e) || sample(e.char)) : sample(e.char)
            g + (o || [])
          end
        rescue ToolAbort, StandardError
          e.spots
        end
        { char: e.char, layer: e.layer, how: e.how, walk: e.walk, on: e.on, w: e.w, h: e.h,
          spots: spots(pic) }
      end
    end

    # cells of the rows as written: [[ground spots, over spots, flags], ...]
    # row by row, and the shapes make_maps could not draw.
    def render(rows, border)
      @mm::WRONG.clear
      map = { name: "draft", path: "draft", tiles: @name, border: border, rows: rows, cmds: [] }
      grid = @mm.build_cells(map, @set)
      px = @mm::PAD_X
      py = @mm::PAD_Y
      cells = rows.each_index.map do |y|
        rows[0].size.times.map do |x|
          g, o, f = grid[y + py][x + px]
          [spots(g), o ? spots(o) : [], f]
        end
      end
      { cells: cells, wrong: @mm::WRONG.dup }
    ensure
      @mm::WRONG.clear
    end

    private

    SHAPED = %w[auto blob3 forest wall kwall kpath].freeze

    # A plain ground to set a shape on: the over tile's own ground, else the
    # first ground of the set drawn as one tile.
    def plain_ground(e)
      return e.on if e.layer == "o" && e.on && @set[:entries][e.on]

      g = @set[:entries].values.find { |x| x.layer == "g" && x.how == "tile" && x.char != e.char }
      g&.char
    end

    def corner(e)
      bg = plain_ground(e) or return nil
      rows = Array.new(5) { |y| Array.new(5) { |x| x.between?(1, 3) && y.between?(1, 3) ? e.char : bg }.join }
      @mm::WRONG.clear
      grid = @mm.build_cells({ name: "palette", path: "palette", tiles: @name, border: bg, rows: rows, cmds: [] }, @set)
      return nil unless @mm::WRONG.empty?

      g, o, = grid[@mm::PAD_Y + 1][@mm::PAD_X + 1]
      [g, o]
    rescue ToolAbort
      nil
    ensure
      @mm::WRONG.clear
    end

    def sample(char)
      @mm::WRONG.clear
      rows = Array.new(5) { char * 5 }
      grid = @mm.build_cells({ name: "palette", path: "palette", tiles: @name, border: char, rows: rows, cmds: [] }, @set)
      g, o, = grid[@mm::PAD_Y + 2][@mm::PAD_X + 2]
      [g, o]
    ensure
      @mm::WRONG.clear
    end
  end
end
