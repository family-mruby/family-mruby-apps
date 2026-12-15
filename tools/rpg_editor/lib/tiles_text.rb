# frozen_string_literal: true

# A tile set's source, scenario/src/<set>.tiles, read line by line and
# written back keeping every line that was not changed byte for byte (the
# format is the one make_maps.rb reads; it is written out in world.tiles).
#
#   t = TilesText.new(File.read(path))
#   t.items                     # [{line:, kind:, ...}] each line that says something
#   t.write(changes, adds)      # the new text
#
# What a line is, as make_maps.rb's read_tiles tells them apart:
#   entry   CHAR LAYER HOW SPOT ON WALK (six fields, CHAR one character,
#           LAYER g or o; a line starting with # is a comment unless it is one)
#   art     art PATH | art NAME PATH PITCH
#   kin     kin CHARS
#   prefab  prefab NAME, then its rows (| ...): kept as they are
# Anything else (comments, empty lines) is kept as it is.
module RpgEditor
  class TilesText
    class Invalid < StandardError; end

    HOWS = %w[tile vary ends auto blob3 forest wall kwall kpath stamp].freeze
    WALKS = %w[walk block counter door lock chest].freeze
    FIELDS = %w[char layer how spot on walk].freeze
    # A map character: printable ASCII but space; | starts a prefab's row.
    # Letters and digits first: the free ones are offered in this order.
    CHARS = (("A".."Z").to_a + ("a".."z").to_a + ("0".."9").to_a +
             ((0x21..0x7E).map(&:chr).grep_v(/[A-Za-z0-9|]/))).freeze

    attr_reader :lines

    def initialize(text)
      @final_newline = text.end_with?("\n")
      @lines = text.split("\n", -1)
      @lines.pop if @final_newline
    end

    def self.entry?(fields) = fields.size == 6 && fields[0].size == 1 && %w[g o].include?(fields[1])

    # Each line that says something: entries with their fields, art and kin
    # lines, prefabs (with the line their rows end on).
    def items
      out = []
      prefab = nil
      @lines.each_with_index do |l, i|
        f = l.split
        if f[0] == "|" && prefab
          prefab[:last] = i
          next
        end
        prefab = nil
        next if f.empty?

        if TilesText.entry?(f)
          out << { line: i, kind: "entry" }.merge(FIELDS.zip(f).to_h.transform_keys(&:to_sym))
        elsif l.start_with?("#")
          next
        elsif f[0] == "art"
          out << (f.size == 2 ? { line: i, kind: "art", name: "", path: f[1], pitch: 16 }
                              : { line: i, kind: "art", name: f[1], path: f[2], pitch: f[3].to_i })
        elsif f[0] == "kin"
          out << { line: i, kind: "kin", chars: f[1].to_s }
        elsif f[0] == "prefab"
          prefab = { line: i, kind: "prefab", name: f[1], last: i }
          out << prefab
        end
      end
      out
    end

    def entries = items.select { |x| x[:kind] == "entry" }

    # changes: { line => fields hash (an entry's), "CHARS" (a kin line), or
    # nil (the line dropped) }; adds: [{after: line or nil, text or fields}]
    # (after nil: at the end). Returns the new text.
    def write(changes = {}, adds = [])
      by_after = adds.group_by { |a| a[:after] }
      out = []
      @lines.each_with_index do |l, i|
        if changes.key?(i)
          c = changes[i]
          out << changed_line(l, c) unless c.nil?
        else
          out << l
        end
        Array(by_after[i]).each { |a| out << new_line(a, i) }
      end
      Array(by_after[nil]).each { |a| out << new_line(a, @lines.size - 1) }
      out.join("\n") + (@final_newline ? "\n" : "")
    end

    def to_s = write

    # The columns the fields of an entry line start at.
    def self.columns(line)
      cols = []
      line.scan(/\S+/) { cols << Regexp.last_match.begin(0) }
      cols
    end

    # Fields written at the columns given: spaces up to each column, or two
    # when the field before runs past it.
    def self.format(fields, cols)
      s = +""
      FIELDS.each_with_index do |k, i|
        v = fields[k].to_s
        col = cols[i] || 0
        if i.positive?
          gap = col - s.size
          s << " " * (gap >= 1 ? gap : 2)
        end
        s << v
      end
      s
    end

    private

    def changed_line(line, c)
      if c.is_a?(String)   # a kin line
        "#{line[/\A\s*kin\s+/] || 'kin '}#{c}"
      else
        f = line.split
        old = FIELDS.zip(f).to_h
        new = FIELDS.to_h { |k| [k, (c[k] || c[k.to_sym]).to_s] }
        return line if old == new

        TilesText.format(new, TilesText.columns(line))
      end
    end

    # A new line: written like the entry line nearest above it.
    def new_line(a, at)
      return a[:text] if a[:text]

      fields = FIELDS.to_h { |k| [k, (a[:fields][k] || a[:fields][k.to_sym]).to_s] }
      model = at.downto(0).map { |j| @lines[j] }.find { |l| l && TilesText.entry?(l.split) }
      model ||= @lines.find { |l| TilesText.entry?(l.split) }
      cols = model ? TilesText.columns(model) : [0, 3, 6, 13, 26, 29]
      TilesText.format(fields, cols)
    end
  end
end
