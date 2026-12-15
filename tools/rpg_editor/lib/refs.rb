# frozen_string_literal: true

# Where a game's things are named: the items and spells by their names, the
# monsters and members by their ids. Each table (scenario/items.json,
# spells.json, monsters.json, members.json) is pointed into from the other
# tables, game.json and the events (scenario/events/<map>.rb), and the
# engine looks them up by those names at run time, so a rename must reach
# every one and a thing still named somewhere must not go.
#
#   refs = RpgEditor::Refs.new(app_dir)          # or Refs.new(app_dir, data:, events:)
#   refs.uses                                   # every Use
#   refs.uses_of("item", name)
#   refs.dangling                               # uses of names no table has
#
# What counts (how: :ref, followed by a rename):
#   items.json   who: [member ids]              spells.json  who: member id
#   monsters.json skills: [[spell, percent]]    members.json equip: [items]
#   game.json    key_item: item, party: [member ids]
#   src/balance.json (the battle balance's expectations, the editor's own)
#                party: [member ids], equip: {member: [items]}, bag: {item: n}
#                (a name that is a key has :key at the end of its path)
#   events       give/take "item", bag.has?("item"), bag["item"], shop "item", ..,
#                chest item: "item", .equipped?("item"), .knows?("spell"),
#                battle :monster, .., encounter foes: [:monster, ..],
#                join :member, party.include?(:member), party[:member],
#                heal/hurt/exp/level_up/learn/equip :member (not :all),
#                learn :member, "spell", equip :member, "item",
#                person/leave :id when it is a member's,
#                and any other string that is exactly an item's or a spell's name
# Shown but not changed: a name inside a longer string (how: :mention, e.g.
# a line of talk), a symbol elsewhere spelt like a monster's or member's id
# (:maybe, e.g. a flag), a string elsewhere in the JSON that is a name
# (:maybe). A name made at run time in one of the places above (not a plain
# string or symbol) cannot be followed: how: :dynamic.
#
# The events' own records are listed too (refs.records): the flags, vars
# and me.self names, where each is written and where read. A name only
# ever read (refs.unwritten) is told about, not refused: it may be meant
# to stay false / 0.
#
# Run as a program it checks a game: ruby refs.rb APP_DIR (exit 1 when a
# name points at nothing or cannot be followed).
require "json"
require "prism"
require_relative "json_text"

module RpgEditor
  class Refs
    # kind => [file, table, key]
    KINDS = {
      "item" => ["items.json", "items", "name"],
      "spell" => ["spells.json", "spells", "name"],
      "monster" => ["monsters.json", "monsters", "id"],
      "member" => ["members.json", "members", "id"]
    }.freeze
    FILES = %w[items.json spells.json monsters.json members.json game.json].freeze
    BALANCE = "src/balance.json"

    # file: relative to the app (scenario/...); from/to: byte offsets of the
    # name in an events file; path: where it is in a JSON file.
    Use = Struct.new(:kind, :name, :file, :line, :where, :how, :from, :to, :path, keyword_init: true) do
      def to_h = super.compact
    end

    attr_reader :app

    # data: { "items.json" => parsed, ... } (default: read the files);
    # events: { map name => text } (default: read scenario/events/*.rb).
    def initialize(app, data: nil, events: nil)
      @app = app
      @texts = {}
      @data = data || FILES.to_h { |f| [f, JSON.parse(read("scenario/#{f}"))] }.merge(balance_data)
      @events = events || Dir[File.join(@app, "scenario", "events", "*.rb")].sort.to_h do |p|
        [File.basename(p, ".rb"), File.read(p, encoding: Encoding::UTF_8)]
      end
    end

    def names(kind)
      _, table, key = KINDS.fetch(kind)
      file = KINDS[kind][0]
      Array(@data.dig(file, table)).map { |e| e[key] }
    end

    def uses = @uses ||= json_uses + events_uses

    def uses_of(kind, name) = uses.select { |u| u.kind == kind && u.name == name }

    # :ref uses whose name no table has.
    def dangling
      known = KINDS.keys.to_h { |k| [k, names(k)] }
      uses.select { |u| u.how == :ref && !known[u.kind].include?(u.name) }
    end

    def dynamic = uses.select { |u| u.how == :dynamic }

    # Record = a flag, var or me.self name of the events: where it is
    # written and read ([file, line] each). A me.self name belongs to its
    # object: its name is "<map>:<line of the object>:<name>".
    Record = Struct.new(:kind, :name, :writes, :reads, keyword_init: true) do
      def to_h = super
    end

    def records
      @records ||= begin
        all = {}
        @events.each do |map, text|
          res = Prism.parse(text)
          next unless res.success?

          v = RecordsVisitor.new(events_file(map), map)
          res.value.accept(v)
          v.found.each do |kind, name, rw, line|
            r = (all[[kind, name]] ||= Record.new(kind: kind, name: name, writes: [], reads: []))
            (rw == :w ? r.writes : r.reads) << [events_file(map), line]
          end
        end
        all.values.sort_by { |r| [r.kind, r.name] }
      end
    end

    def unwritten = records.select { |r| r.writes.empty? }

    def events = @events

    private

    def read(rel) = @texts[rel] ||= File.read(File.join(@app, rel), encoding: Encoding::UTF_8)

    def balance_data
      File.exist?(File.join(@app, "scenario", BALANCE)) ? { BALANCE => JSON.parse(read("scenario/#{BALANCE}")) } : {}
    end

    # --- the JSON files -------------------------------------------------------

    def json_uses
      out = []
      add = lambda do |kind, name, file, path, how = :ref, where = nil|
        out << Use.new(kind: kind, name: name, file: "scenario/#{file}", path: path, how: how,
                       where: where || path.map(&:to_s).join("."), line: json_line(file, path))
      end
      known = []
      d = @data
      Array(d.dig("items.json", "items")).each_with_index do |e, i|
        Array(e["who"]).each_with_index { |m, j| add.call("member", m, "items.json", ["items", i, "who", j], :ref, "#{e['name']}: who") }
      end
      Array(d.dig("spells.json", "spells")).each_with_index do |e, i|
        add.call("member", e["who"], "spells.json", ["spells", i, "who"], :ref, "#{e['name']}: who") if e["who"]
      end
      Array(d.dig("monsters.json", "monsters")).each_with_index do |e, i|
        Array(e["skills"]).each_with_index do |s, j|
          add.call("spell", s[0], "monsters.json", ["monsters", i, "skills", j, 0], :ref, "#{e['id']}: skills")
        end
      end
      Array(d.dig("members.json", "members")).each_with_index do |e, i|
        Array(e["equip"]).each_with_index do |n, j|
          add.call("item", n, "members.json", ["members", i, "equip", j], :ref, "#{e['id']}: equip") if n
        end
      end
      g = d["game.json"] || {}
      add.call("item", g["key_item"], "game.json", ["key_item"], :ref, "key_item") if g["key_item"]
      Array(g["party"]).each_with_index { |m, j| add.call("member", m, "game.json", ["party", j], :ref, "party") }
      balance_uses(d[BALANCE], add)
      known = out.map { |u| [u.file, u.path] }

      # Any other string in the files that is a name, or holds one.
      table_keys = KINDS.values.to_h { |f, t, k| [f, [t, k]] }
      FILES.each do |f|
        strings(d[f]).each do |path, s|
          next if known.include?(["scenario/#{f}", path])
          t, k = table_keys[f]
          next if t && path.size == 3 && path[0] == t && path[2] == k   # the entry's own name

          name_hits(s).each do |kind, name, exact|
            add.call(kind, name, f, path, exact ? :maybe : :mention, path.map(&:to_s).join("."))
          end
        end
      end
      out
    end

    # The expectations of the battle balance: who comes, what they wear,
    # what is in the bag. A name that is a key: path [..., name, :key].
    def balance_uses(b, add)
      return unless b.is_a?(Hash) && b["expect"].is_a?(Hash)

      b["expect"].each do |key, e|
        next unless e.is_a?(Hash)

        Array(e["party"]).each_with_index { |m, j| add.call("member", m, BALANCE, ["expect", key, "party", j], :ref, "#{key}: party") }
        (e["equip"].is_a?(Hash) ? e["equip"] : {}).each do |m, list|
          add.call("member", m, BALANCE, ["expect", key, "equip", m, :key], :ref, "#{key}: equip")
          Array(list).each_with_index do |n, j|
            add.call("item", n, BALANCE, ["expect", key, "equip", m, j], :ref, "#{key}: equip of #{m}") if n.is_a?(String) && !n.empty?
          end
        end
        (e["bag"].is_a?(Hash) ? e["bag"] : {}).each_key do |n|
          add.call("item", n, BALANCE, ["expect", key, "bag", n, :key], :ref, "#{key}: bag")
        end
      end
    end

    def strings(v, path = [], out = [])
      case v
      when Hash then v.each { |k, x| strings(x, path + [k], out) }
      when Array then v.each_with_index { |x, i| strings(x, path + [i], out) }
      when String then out << [path, v]
      end
      out
    end

    # [[kind, name, exact?]] for the item and spell names a string is or holds.
    def name_hits(s)
      %w[item spell].flat_map do |kind|
        names(kind).compact.filter_map do |n|
          next if n.empty?

          if s == n then [kind, n, true]
          elsif s.include?(n) then [kind, n, false]
          end
        end
      end
    end

    def json_line(file, path)
      text = @texts["scenario/#{file}"] || (File.exist?(File.join(@app, "scenario", file)) ? read("scenario/#{file}") : nil)
      return nil unless text

      jt = (@jts ||= {})[file] ||= JsonText.new(text)
      n = jt.at(path.last == :key ? path[0..-3] : path)
      n && jt.line_of(n)
    rescue JsonText::Invalid
      nil
    end

    # --- the events -----------------------------------------------------------

    def events_uses
      @events.flat_map do |map, text|
        res = Prism.parse(text)
        next [Use.new(kind: nil, name: nil, file: events_file(map), line: res.errors.first.location.start_line,
                      where: "syntax: #{res.errors.first.message}", how: :dynamic)] unless res.success?

        v = EventsVisitor.new(self, map, text)
        res.value.accept(v)
        v.found
      end
    end

    public

    def events_file(map) = "scenario/events/#{map}.rb"
    def item_or_spell(s) = name_hits(s)
    def member?(id) = names("member").include?(id)
    def monster_or_member(id) = (names("monster").include?(id) ? "monster" : member?(id) ? "member" : nil)

    # Walks an events file: the known commands first, then every other
    # string and symbol.
    # The flags, vars and me.self names of an events file: [kind, name,
    # :w or :r, line]; spots: where each name is written, [kind, name,
    # from, to (byte offsets of the symbol's name), line] (Rename).
    class RecordsVisitor < Prism::Visitor
      attr_reader :found, :spots

      def initialize(file, map)
        super()
        @map = map
        @found = []
        @spots = []
        @top = nil
      end

      def visit_program_node(node)
        node.statements.body.each do |st|
          @top = st.location.start_line
          st.accept(self)
        end
      end

      def visit_call_node(node)
        r = node.receiver
        a = (node.arguments&.arguments || [])
        if r.nil? && %i[set clear].include?(node.name) && a[0].is_a?(Prism::SymbolNode)
          add("flag", a[0].unescaped, :w, node, a[0])
        elsif r.nil? && node.name == :person
          kw = a.grep(Prism::KeywordHashNode).flat_map(&:elements)
          kw.each do |e|
            next unless e.key.is_a?(Prism::SymbolNode) && %w[gone appear].include?(e.key.unescaped)

            add("flag", e.value.unescaped, :r, e, e.value) if e.value.is_a?(Prism::SymbolNode)
          end
        elsif %i[[] []=].include?(node.name) && a[0].is_a?(Prism::SymbolNode) && (kind = record_kind(r))
          add(kind, record_name(kind, a[0].unescaped), node.name == :[]= ? :w : :r, node, a[0])
        end
        super
      end

      def visit_index_operator_write_node(node)
        a = node.arguments&.arguments || []
        if a[0].is_a?(Prism::SymbolNode) && (kind = record_kind(node.receiver))
          n = record_name(kind, a[0].unescaped)
          add(kind, n, :r, node, a[0])
          add(kind, n, :w, node)
        end
        super
      end
      alias visit_index_or_write_node visit_index_operator_write_node
      alias visit_index_and_write_node visit_index_operator_write_node

      private

      def bare?(n, name) = n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == name && n.arguments.nil?

      def record_kind(r)
        if bare?(r, :flags) then "flag"
        elsif bare?(r, :vars) then "var"
        elsif r.is_a?(Prism::CallNode) && r.name == :self && bare?(r.receiver, :me) then "self"
        end
      end

      def record_name(kind, name) = kind == "self" ? "#{@map}:#{@top}:#{name}" : name

      def add(kind, name, rw, node, sym = nil)
        @found << [kind, name, rw, node.location.start_line]
        return unless sym&.value_loc

        @spots << [kind, name, sym.value_loc.start_offset, sym.value_loc.end_offset, node.location.start_line]
      end
    end

    class EventsVisitor < Prism::Visitor
      ITEM1 = %i[give take].freeze
      MEMBER1 = %i[join heal hurt exp level_up learn equip].freeze
      PERSON1 = %i[person leave].freeze

      attr_reader :found

      def initialize(refs, map, text)
        super()
        @refs = refs
        @file = refs.events_file(map)
        @text = text
        @seen = {}.compare_by_identity
        @found = []
      end

      def visit_call_node(node)
        if node.receiver.nil?
          args = node.arguments&.arguments || []
          pos = args.reject { |a| a.is_a?(Prism::KeywordHashNode) }
          kw = args.grep(Prism::KeywordHashNode).flat_map(&:elements).to_h do |e|
            [e.key.is_a?(Prism::SymbolNode) ? e.key.unescaped.to_sym : nil, e.value]
          end
          w = node.name.to_s
          case node.name
          when *ITEM1 then pos.first(1).each { |a| literal(a, :string, "item", w) }
          when :shop then pos.each { |a| literal(a, :string, "item", w) }
          when :chest then literal(kw[:item], :string, "item", "chest item:") if kw[:item]
          when :battle then pos.each { |a| literal(a, :symbol, "monster", w) }
          when :encounter
            foes = kw[:foes]
            if foes.is_a?(Prism::ArrayNode)
              @seen[foes] = true
              foes.elements.each { |a| literal(a, :symbol, "monster", "encounter foes:") }
            elsif foes
              literal(foes, :symbol, "monster", "encounter foes:")
            end
          when *MEMBER1
            a = pos.first
            literal(a, :symbol, "member", w) unless a.is_a?(Prism::SymbolNode) && a.unescaped == "all" && node.name != :join
            literal(pos[1], :string, "spell", w) if node.name == :learn && pos[1]
            literal(pos[1], :string, "item", w) if node.name == :equip && pos[1]
          when *PERSON1
            a = pos.first
            if a.is_a?(Prism::SymbolNode)
              @seen[a] = true
              add("member", a.unescaped, a.value_loc, w, :ref) if @refs.member?(a.unescaped)
            elsif a && node.name == :leave
              add(nil, nil, a.location, "#{w}: not a plain symbol", :dynamic)
            end
          end
        else
          rcv_call(node)
        end
        super
      end

      # The names read through the views: bag.has?("x"), bag["x"],
      # party.include?(:id), party[:id], anything.equipped?("x"),
      # anything.knows?("spell").
      def rcv_call(node)
        r = node.receiver
        a = (node.arguments&.arguments || []).reject { |x| x.is_a?(Prism::KeywordHashNode) }
        bare = ->(name) { r.is_a?(Prism::CallNode) && r.receiver.nil? && r.name == name && r.arguments.nil? }
        w = "#{r.is_a?(Prism::CallNode) && r.receiver.nil? ? r.name : '...'}.#{node.name}"
        case node.name
        when :has? then literal(a[0], :string, "item", w) if bare.call(:bag)
        when :[]
          if bare.call(:bag) then literal(a[0], :string, "item", w)
          elsif bare.call(:party) then literal(a[0], :symbol, "member", w)
          end
        when :include? then literal(a[0], :symbol, "member", w) if bare.call(:party)
        when :equipped? then literal(a[0], :string, "item", w)
        when :knows? then literal(a[0], :string, "spell", w)
        end
      end

      def visit_string_node(node)
        return super if @seen[node]

        @refs.item_or_spell(node.unescaped).each do |kind, name, exact|
          add(kind, name, exact ? node.content_loc : node.location, exact ? "a string" : "in a text", exact ? :ref : :mention)
        end
        super
      end

      def visit_symbol_node(node)
        return super if @seen[node] || node.value_loc.nil?

        kind = @refs.monster_or_member(node.unescaped)
        add(kind, node.unescaped, node.value_loc, "a symbol", :maybe) if kind
        super
      end

      private

      # A name where one is expected: a plain string or symbol is followed;
      # anything else (made at run time) is not.
      def literal(a, type, kind, where)
        return unless a

        @seen[a] = true
        if type == :string && a.is_a?(Prism::StringNode)
          add(kind, a.unescaped, a.content_loc, where, :ref)
        elsif type == :symbol && a.is_a?(Prism::SymbolNode) && a.value_loc
          add(kind, a.unescaped, a.value_loc, where, :ref)
        else
          add(kind, nil, a.location, "#{where}: #{a.slice}", :dynamic)
        end
      end

      def add(kind, name, loc, where, how)
        @found << Use.new(kind: kind, name: name, file: @file, line: loc.start_line, where: where, how: how,
                          from: loc.start_offset, to: loc.end_offset)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  Encoding.default_external = Encoding::UTF_8
  app = ARGV[0] or abort "usage: ruby refs.rb APP_DIR"
  refs = RpgEditor::Refs.new(File.expand_path(app))
  bad = refs.dangling.map { |u| "#{u.file}:#{u.line}: #{u.where}: no #{u.kind} #{u.name.inspect}" } +
        refs.dynamic.map { |u| "#{u.file}:#{u.line}: #{u.where}: a name made at run time (cannot be followed)" }
  puts bad
  puts "refs: #{refs.uses.count { |u| u.how == :ref }} names followed, #{bad.size} problem(s)"
  exit(bad.empty? ? 0 : 1)
end
