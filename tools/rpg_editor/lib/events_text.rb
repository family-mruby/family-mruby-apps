# frozen_string_literal: true

# The things a map's events file places on squares (person, chest, search,
# step: their "at: [X, Y]"), for the map screen: it shows them and moves
# them. Read with EventScript (Prism), the one reader of the events; a move
# changes the two numbers and nothing else of the file.
require_relative "event_script"

module RpgEditor
  class EventsText
    attr_reader :path

    def self.read(path) = new(File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : nil, path)

    def initialize(text, path)
      @path = path
      @text = text
      @script = text && EventScript.new(text)
    rescue EventScript::Invalid => e
      raise ArgumentError, "#{path}: #{e.message}"
    end

    def exist? = !@text.nil?

    # line: the object's first line (0-based), what a move names it by.
    def objects
      return [] unless @script

      @script.objects.filter_map do |o|
        next unless EventScript::PLACED.include?(o[:call]) && o[:at]

        { line: o[:line], index: o[:index], kind: o[:call], label: o[:label], x: o[:x], y: o[:y] }
      end
    end

    # moves: [{line:, x:, y:, to_x:, to_y:}]; the thing must still be at x, y.
    def move(moves)
      edits = moves.map do |mv|
        mv = mv.transform_keys(&:to_s)
        i = Integer(mv["line"])
        o = @script&.objects&.find { |x| x[:line] == i && x[:at] }
        raise ArgumentError, "#{@path}: nothing placed on line #{i + 1}" unless o
        unless o[:x] == Integer(mv["x"]) && o[:y] == Integer(mv["y"])
          raise ArgumentError, "#{@path}:#{i + 1}: not the thing at (#{mv['x']}, #{mv['y']}) any more"
        end

        [[o[:at][0], Integer(mv["to_x"])], [o[:at][1], Integer(mv["to_y"])]]
      end
      text = @text.dup
      edits.flatten(1).sort_by { |(f, _), _| -f }.each { |(f, t), n| text[f...t] = n.to_s }
      @text = text
      @script = EventScript.new(text)
    end

    def to_s = @text.to_s
  end
end
