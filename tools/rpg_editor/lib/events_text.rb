# frozen_string_literal: true

# The things a map's events file (scenario/events/<map>.rb, the scenario
# language of engine/event.rb) places on squares: person, chest, search and
# step, each a line at the left margin with "at: [X, Y]". The editor shows
# them and moves them; only the two numbers of a moved line change, the rest
# of the file stays as it is. Their contents are edited elsewhere (E4).
module RpgEditor
  class EventsText
    PLACED = /\A(person|chest|search|step)\b(.*?)\bat:\s*\[\s*(\d+)\s*,\s*(\d+)\s*\]/

    attr_reader :path

    def self.read(path) = new(File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : nil, path)

    def initialize(text, path)
      @path = path
      @text = text
      @lines = text ? text.split("\n", -1) : []
    end

    def exist? = !@text.nil?

    def objects
      @lines.each_with_index.filter_map do |l, i|
        m = PLACED.match(l) or next
        { line: i, kind: m[1], label: label(m[1], l), x: m[3].to_i, y: m[4].to_i }
      end
    end

    # moves: [{line:, x:, y:, to_x:, to_y:}]; the line must still say x, y.
    def move(moves)
      moves.each do |mv|
        mv = mv.transform_keys(&:to_s)
        i = Integer(mv["line"])
        l = @lines[i] or raise ArgumentError, "#{@path}: no line #{i + 1}"
        m = PLACED.match(l)
        unless m && m[3].to_i == Integer(mv["x"]) && m[4].to_i == Integer(mv["y"])
          raise ArgumentError, "#{@path}:#{i + 1}: not the thing at (#{mv['x']}, #{mv['y']}) any more"
        end

        a, b = m.begin(3), m.end(4)
        seg = l[a...b].sub(/\A\d+/, Integer(mv["to_x"]).to_s).sub(/\d+\z/, Integer(mv["to_y"]).to_s)
        @lines[i] = l[0...a] + seg + l[b..]
      end
    end

    def to_s = @lines.join("\n")

    private

    def label(kind, line)
      case kind
      when "person" then line[/\Aperson\s+:(\w+)/, 1] || "person"
      when "chest"
        line[/item:\s*"([^"]*)"/, 1] || (g = line[/gold:\s*(\d+)/, 1]) && "#{g} G" || "chest"
      else kind
      end
    end
  end
end
