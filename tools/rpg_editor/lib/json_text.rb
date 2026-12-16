# frozen_string_literal: true

# A hand-written JSON file (scenario/*.json) read with where each value
# lies, and written back changing only what changed: a value equal to what
# was read keeps its bytes, so the file's own layout (one entry a line,
# empty lines between kinds, an entry over several lines) stays. A changed
# entry keeps the line breaks it had between its keys; what is new is
# written as one line: {"name": "x", "price": 8}. A key new to an object
# written one key a line goes on a line of its own.
#
#   t = JsonText.new(File.read(path))
#   data = t.data                          # plain Ruby values, as JSON.parse
#   t.write(new_data, ids)                 # the file's new text
#
# ids says which array entries are which, for the arrays whose entries move
# (a table's rows): { ["items"] => [orig index or nil, ...] }, by the path to
# the array. Other arrays match by position.
require "json"
require "strscan"

module RpgEditor
  class JsonText
    class Invalid < StandardError; end

    # kind: :object, :array or :scalar; from/to: byte offsets in the text;
    # keys: an object's keys; items: its values or an array's entries
    # (Nodes); seps: the text between one entry and the next; open/close:
    # what lies inside the brackets before the first and after the last;
    # key_from: where an object's entry starts (its key).
    Node = Struct.new(:kind, :value, :from, :to, :keys, :items, :seps, :open, :close, :key_from)

    attr_reader :root, :text

    def initialize(text)
      @text = text.b
      @s = StringScanner.new(@text)
      ws
      @root = value
      ws
      raise Invalid, "JSON: something after the end at byte #{@s.pos}" unless @s.eos?
    end

    def data = Marshal.load(Marshal.dump(@root.value))   # a copy: changing it changes nothing here

    # The node at a path of keys and indexes, or nil.
    def at(path)
      path.reduce(@root) do |n, k|
        break nil unless n
        case n.kind
        when :object then (i = n.keys.index(k)) && n.items[i]
        when :array then k.is_a?(Integer) ? n.items[k] : nil
        end
      end
    end

    # The 1-based line a node starts on.
    def line_of(node) = @text.byteslice(0, node.from).count("\n") + 1

    def write(data, ids = {})
      out = emit(@root, data, [], ids)
      out = out.b
      (@text.byteslice(0, @root.from) + out + @text.byteslice(@root.to..)).force_encoding(Encoding::UTF_8)
    end

    # One value written fresh: {"a": 1, "b": [1, 2]}.
    def self.compact(v)
      case v
      when Hash then "{" + v.map { |k, x| "#{JSON.generate(k.to_s)}: #{compact(x)}" }.join(", ") + "}"
      when Array then "[" + v.map { |x| compact(x) }.join(", ") + "]"
      else JSON.generate(v)
      end
    end

    private

    def src(n) = @text.byteslice(n.from...n.to)

    def emit(node, v, path, ids)
      return src(node) if node.value == v && same_types?(node.value, v)

      if node.kind == :object && v.is_a?(Hash) && !node.keys.empty?
        emit_object(node, v, path, ids)
      elsif node.kind == :array && v.is_a?(Array) && !node.items.empty? &&
            (ids.key?(path) || multiline?(node))
        emit_array(node, v, path, ids)
      else
        JsonText.compact(v).b
      end
    end

    # 1 and 1.0 are == in Ruby but not the same text.
    def same_types?(a, b)
      case a
      when Hash then b.is_a?(Hash) && a.all? { |k, x| same_types?(x, b[k]) }
      when Array then b.is_a?(Array) && a.zip(b).all? { |x, y| same_types?(x, y) }
      else a.class == b.class
      end
    end

    def multiline?(node) = src(node).include?("\n")

    def emit_object(node, v, path, ids)
      keys = node.keys.select { |k| v.key?(k) } + (v.keys - node.keys)
      parts = keys.map do |k|
        i = node.keys.index(k)
        if i
          n = node.items[i]
          key_text = @text.byteslice(n.key_from...n.from)
          [i, key_text + emit(n, v[k], path + [k], ids)]
        else
          [nil, "#{JSON.generate(k)}: ".b + JsonText.compact(v[k]).b]
        end
      end
      # Between two that were not neighbours (one between them dropped):
      # the line break before the second, else the one after the first.
      join(node, parts) do |a, b|
        if b&.positive? then node.seps[b - 1]
        elsif a && a < node.seps.size then node.seps[a]
        else new_key_sep(node)
        end
      end
    end

    # Before a key that is new at the end: in an object written one key a
    # line, a line break as its own (the last one without an empty line);
    # else ", ".
    def new_key_sep(node)
      sep = node.seps.reverse.find { |x| x.include?("\n") && !blank?(x) }
      return sep if sep

      ind = node.open[/\n([ \t]*)\z/, 1]
      ind ? ",\n#{ind}".b : ", ".b
    end

    def emit_array(node, v, path, ids)
      orig = ids[path] || v.each_index.map { |i| i < node.items.size ? i : nil }
      raise Invalid, "#{path.inspect}: ids and entries differ in number" unless orig.size == v.size

      group = groups(node)
      plain = node.seps.find { |s| !blank?(s) } || (multiline?(node) ? ",\n#{indent(node)}".b : ", ".b)
      gap = node.seps.find { |s| blank?(s) } || plain
      last = nil
      gid = v.each_index.map do |k|
        o = orig[k]
        last = o ? group[o] : (last || 0)
      end
      parts = v.each_with_index.map do |x, k|
        o = orig[k]
        [o, o ? emit(node.items[o], x, path + [o], ids) : JsonText.compact(x).b, gid[k]]
      end
      join(node, parts) { |_a, _b, ga, gb| ga == gb ? plain : gap }
    end

    # parts: [[orig index or nil, text, group]]; the separator between two
    # is the one read when they were neighbours, else the block's.
    def join(node, parts)
      return (@text.byteslice(node.from, 1) + @text.byteslice(node.to - 1, 1)) if parts.empty?

      out = @text.byteslice(node.from, 1) + node.open
      parts.each_with_index do |(o, t, g), k|
        if k.positive?
          po, _, pg = parts[k - 1]
          out << (po && o && o == po + 1 ? node.seps[po] : yield(po, o, pg, g))
        end
        out << t
      end
      out << node.close << @text.byteslice(node.to - 1, 1)
    end

    def blank?(sep) = sep.count("\n") >= 2

    # Entries between empty lines are a group (the kinds of items.json).
    def groups(node)
      g = 0
      node.items.each_index.map do |i|
        g += 1 if i.positive? && blank?(node.seps[i - 1])
        g
      end
    end

    def indent(node)
      first = node.items[0]
      line_start = @text.rindex("\n", first.from) || -1
      @text.byteslice((line_start + 1)...first.from)[/\A[ \t]*/]
    end

    # --- reading ------------------------------------------------------------

    def ws = @s.skip(/[ \t\r\n]*/)

    def fail!(what) = raise(Invalid, "JSON: #{what} at byte #{@s.pos}")

    def value
      from = @s.pos
      case @s.peek(1)
      when "{" then object(from)
      when "[" then array(from)
      when '"' then Node.new(:scalar, string, from, @s.pos)
      else
        t = @s.scan(/-?\d+(\.\d+)?([eE][+-]?\d+)?|true|false|null/) or fail!("a value expected")
        Node.new(:scalar, JSON.parse(t), from, @s.pos)
      end
    end

    def string
      t = @s.scan(/"(?:[^"\\]|\\.)*"/) or fail!("a string expected")
      JSON.parse(t.force_encoding(Encoding::UTF_8))
    end

    def object(from)
      @s.pos += 1
      keys = []
      items = []
      seps = []
      open_from = @s.pos
      ws
      open = nil
      if @s.skip(/\}/)
        return Node.new(:object, {}, from, @s.pos, [], [], [], @text.byteslice(open_from...(@s.pos - 1)), "".b)
      end

      loop do
        key_from = @s.pos
        open ||= @text.byteslice(open_from...key_from)
        k = string
        ws
        @s.skip(/:/) or fail!("':' expected")
        ws
        n = value
        n.key_from = key_from
        keys << k
        items << n
        sep_from = @s.pos
        ws
        if @s.skip(/,/)
          ws
          seps << @text.byteslice(sep_from...@s.pos)
        elsif @s.skip(/\}/)
          close = @text.byteslice(sep_from...(@s.pos - 1))
          return Node.new(:object, keys.zip(items.map(&:value)).to_h, from, @s.pos, keys, items, seps, open, close)
        else
          fail!("',' or '}' expected")
        end
      end
    end

    def array(from)
      @s.pos += 1
      items = []
      seps = []
      open_from = @s.pos
      ws
      if @s.skip(/\]/)
        return Node.new(:array, [], from, @s.pos, nil, [], [], @text.byteslice(open_from...(@s.pos - 1)), "".b)
      end

      open = @text.byteslice(open_from...@s.pos)
      loop do
        items << value
        sep_from = @s.pos
        ws
        if @s.skip(/,/)
          ws
          seps << @text.byteslice(sep_from...@s.pos)
        elsif @s.skip(/\]/)
          close = @text.byteslice(sep_from...(@s.pos - 1))
          return Node.new(:array, items.map(&:value), from, @s.pos, nil, items, seps, open, close)
        else
          fail!("',' or ']' expected")
        end
      end
    end
  end
end
