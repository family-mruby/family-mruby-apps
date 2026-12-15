# frozen_string_literal: true

# A map's source, scenario/src/maps/<map>.txt, read the way the game's
# tools/make_maps.rb (read_map) reads it, and written back keeping every
# line the editor did not change byte for byte:
#
#   header lines ("tiles SET", "border CHAR", comments)
#   ---
#   the rows, one character a square
#   ---
#   commands: exit X Y MAP X Y [DIR], edge MAP X Y [DIR], comments
#
# This is the one place the editor reads and writes that layout.
module RpgEditor
  class MapText
    class Invalid < StandardError; end

    SEP = /\A---\s*\z/
    Exit = Struct.new(:line, :x, :y, :map, :tx, :ty, :dir, keyword_init: true)
    Edge = Struct.new(:line, :map, :tx, :ty, :dir, keyword_init: true)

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
      # make_maps drops empty lines among the rows; keep the ones before and
      # after them so the file comes back the same, and refuse gaps.
      first = body.index { |l| !l.empty? } || body.size
      last = body.rindex { |l| !l.empty? } || -1
      @rows_before = first
      @rows_after = body.size - 1 - last
      @rows = first <= last ? body[first..last] : []
      raise Invalid, "#{path}: an empty line among the rows" if @rows.any?(&:empty?)

      @cmds = lines[(seps[1] + 1)..]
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

    def exits
      @cmds.each_with_index.filter_map do |l, i|
        f = l.strip.split
        next unless f[0] == "exit" && !l.start_with?("#")

        Exit.new(line: i, x: f[1].to_i, y: f[2].to_i, map: f[3], tx: f[4].to_i, ty: f[5].to_i, dir: f[6])
      end
    end

    def edge
      @cmds.each_with_index do |l, i|
        f = l.strip.split
        return Edge.new(line: i, map: f[1], tx: f[2].to_i, ty: f[3].to_i, dir: f[4]) if f[0] == "edge"
      end
      nil
    end

    def to_h
      { name: File.basename(@path, ".txt"), tiles: tiles, border: border, width: width, height: height,
        rows: @rows, exits: exits.map(&:to_h), edge: edge&.to_h }
    end

    # The rows replaced (each the same length, as make_maps wants).
    def rows=(rows)
      rows = Array(rows).map(&:to_s)
      raise Invalid, "#{@path}: no rows" if rows.empty?
      raise Invalid, "#{@path}: rows differ in length" unless rows.all? { |r| r.size == rows[0].size }
      raise Invalid, "#{@path}: a row holds a space or a control character" if rows.any? { |r| r.match?(/[\s[:cntrl:]]/) }

      @rows = rows
    end

    # exits: [{line:, x:, y:, map:, tx:, ty:, dir:}]; an exit with the line it
    # was read from keeps that line when nothing in it changed, one without
    # (new) goes after the last exit. edge: the same for the one edge line,
    # or nil to drop it.
    def set_commands(exits, edge)
      exits = exits.map { |e| norm_exit(e) }
      old = self.exits.to_h { |e| [e.line, e] }
      keep = {}
      exits.each { |e| keep[e.line] = e if e.line && old[e.line] }
      out = []
      added = exits.reject { |e| e.line && old[e.line] }
      last_exit = old.keys.max
      old_edge = self.edge
      edge = edge && norm_edge(edge)
      @cmds.each_with_index do |l, i|
        if old[i]
          e = keep[i]
          out << (e.nil? ? nil : same_exit?(old[i], e) ? l : exit_line(e))
        elsif old_edge && old_edge.line == i
          out << (edge.nil? ? nil : same_edge?(old_edge, edge) ? l : edge_line(edge))
        else
          out << l
        end
        out.concat(added.map { |e| exit_line(e) }) if i == last_exit
      end
      out.concat(added.map { |e| exit_line(e) }) if last_exit.nil?
      out << edge_line(edge) if edge && old_edge.nil?
      @cmds = out.compact
    end

    def to_s
      body = [""] * @rows_before + @rows + [""] * @rows_after
      text = (@head + [@sep[0]] + body + [@sep[1]] + @cmds).join("\n")
      @final_newline ? "#{text}\n" : text
    end

    private

    def norm_exit(e)
      e = e.transform_keys(&:to_s)
      Exit.new(line: e["line"]&.to_i, x: Integer(e["x"]), y: Integer(e["y"]), map: e["map"].to_s,
               tx: Integer(e["tx"]), ty: Integer(e["ty"]), dir: blank(e["dir"]))
    end

    def norm_edge(e)
      e = e.transform_keys(&:to_s)
      Edge.new(line: e["line"]&.to_i, map: e["map"].to_s, tx: Integer(e["tx"]), ty: Integer(e["ty"]),
               dir: blank(e["dir"]))
    end

    def blank(v) = v.nil? || v.to_s.empty? ? nil : v.to_s

    def same_exit?(a, b) = %i[x y map tx ty dir].all? { |k| a[k] == b[k] }
    def same_edge?(a, b) = %i[map tx ty dir].all? { |k| a[k] == b[k] }

    def exit_line(e) = ["exit", e.x, e.y, e.map, e.tx, e.ty, e.dir].compact.join(" ")
    def edge_line(e) = ["edge", e.map, e.tx, e.ty, e.dir].compact.join(" ")
  end
end
