# frozen_string_literal: true

# A map's events file (scenario/events/<map>.rb, the scenario language of
# engine/event.rb) as things the editor can edit: the things placed on the
# map (person, chest, search, step), the map's own settings (music,
# outside, encounter, arrive), and the block of each as a list of commands.
#
#   es = RpgEditor::EventScript.new(text, methods: EventScript.methods_of(common_rb))
#   es.objects            # [{index:, kind:, line:, x:, y:, label:, model:}]
#   es.write(changes)     # the text with some objects replaced, added, dropped
#   EventScript.gen(model) / EventScript.gen_block(blocks, indent)
#
# Reading is Prism's. Each command a block can show is turned into a Hash
# (a "block"); a command it cannot show, or one whose source would not come
# back the same when written from the Hash (another layout, a comment at a
# line's end), is a "ruby" block holding its source as it is. So writing an
# object back from what was read gives its bytes again; the tests check this
# for every object of every file.
#
# A method defined at the top (`def name(params)` ... `end`, as
# scenario/events/common.rb holds them) is a thing too: {kind: "def", name,
# params (the text between the parentheses, or nil), body}. A call of one
# of them (methods:, what methods_of read from common.rb) with plain values
# is a "call" block.
#
# A person's keywords are read in any order; "order" (only when they are
# not in the editor's order) keeps the order written, so a save writes
# them back as they were.
#
# What is not one of the things above (a top-level line the editor does not
# know) stays where it is; only the objects the editor changed are written.
#
# Blocks (t:):
#   say      text                        ask/choose live in "if" and "choose"
#   say_arg  name                        say NAME in a def of common.rb, NAME one of
#                                        its parameters (not written to in it)
#   if       unless, cond: [terms], or: true (joined by ||, else &&), then: [blocks],
#            elifs: [{cond, or, body}], else: [blocks] or nil
#            terms (what engine/event.rb reads; op: == != >= <= > <):
#              {c: flag, name}           flags[:name]
#              {c: var, name, op, n}     vars[:name] op n
#              {c: self, name}           me.self[:name]
#              {c: first}                me.first_time?
#              {c: party, member}        party.include?(:member)
#              {c: size, op, n}          party.size op n
#              {c: member, who, stat, op, n}
#                                        party[:who].stat op n (who nil: party.leader)
#              {c: state, who, state}    party[:who].alive? / asleep? / poisoned?
#              {c: equipped, who, item}  party[:who].equipped?("item")
#              {c: knows, who, spell}    party[:who].knows?("spell")
#              {c: has, item}            bag.has?("item")
#              {c: count, item, op, n}   bag["item"] op n
#              {c: money, op, n}         money op n
#              {c: facing, op, dir}      player.facing == :dir (op == or !=)
#              {c: in, map}              player.in?(:map)
#              {c: pos, axis, op, n}     player.x op n / player.y op n
#              {c: region, op, n}        player.region op n (the leader's square's region, 0: none)
#              {c: stat, name, op, n}    stats.name op n
#              {c: battle, foes, boss}   {c: ask, text} (alone)
#            not: true for "!" (not on the comparisons: their op says it)
#   choose   var, text, labels, whens: [{n, body}], else: [blocks] or nil, inline
#   set/clear name   give/take item   gold n   join/leave id   inn price
#   var name, op (= += -=), n       vars[:name] op n
#   flagset name, value (true/false)  flags[:name] = value
#   selfset name, value (true/false)  me.self[:name] = value
#   number name, text, max          vars[:name] = number "text", max: n
#   wait ms   shake ms (nil: shake)   se name   bgm name (nil: bgm)
#   balloon id, kind   move id, dirs   turn id, dir   (id nil: me; balloon id player: :player)
#   heal/hurt/exp id, n   level_up id   (id "all": :all)   learn id, spell   equip id, item
#   face_player / fade_out / fade_in / flash / game_over / save_menu
#   condition term {c: pick, text, item}   pick_item("text") == "item"
#   warp map, x, y, dir (or map, place, dir: a named place of the map),
#            arrive: true when the map's arrive runs there (also outside's)
#   call     name, args: [{k: str|int|sym|bool, v}], paren: true for name(...)
#            (a method of common.rb, as many values as its def takes)
#   battle foes, boss   shop items
#   church / recover / ending
#   comment  text (a whole line "# ...")   blank (an empty line)
#   ruby     code (indented as the block it is in; fixed: true when it
#            cannot be moved to another depth)
require "prism"

module RpgEditor
  class EventScript
    class Invalid < StandardError; end

    PLACED = %w[person chest search step].freeze
    SETTINGS = %w[music outside encounter arrive].freeze
    KINDS = (PLACED + SETTINGS).freeze
    SIMPLE = %w[set clear give take gold join leave inn warp battle shop church recover ending
                wait shake se bgm balloon move turn heal hurt exp level_up learn equip
                face_player fade_out fade_in flash game_over save_menu].freeze
    BARE = %w[church recover ending face_player fade_out fade_in flash game_over save_menu].freeze
    DIRS = %w[down up left right].freeze
    OPS = %w[== != >= <= > <].freeze
    MEMBER_STATS = %w[level hp max_hp mp max_mp exp next_exp power armor speed].freeze
    MEMBER_STATES = %w[alive asleep poisoned].freeze
    STATS = %w[steps battles wins escapes play_time saves].freeze
    VAR_OPS = %w[= += -=].freeze
    DEF_NAME = /\A[a-z_][A-Za-z0-9_]*[?!]?\z/
    PERSON_KEYS = %w[look at dir walk gone appear voice].freeze
    # Words the editor reads as other blocks: a method of one of these
    # names is not called through a "call" block.
    WORDS = (SIMPLE + %w[say ask choose number pick_item me party bag money player stats flags vars]).freeze
    ARG_KINDS = %w[str int sym bool].freeze
    REGIONS = (1..9).freeze   # the numbers a map's squares are painted with

    # The methods defined at the top of a text (common.rb): {name =>
    # [least, most]} (most nil: any number). A def with a keyword it must
    # be given is left out (a call of it stays Ruby).
    def self.methods_of(text)
      res = Prism.parse(text.to_s)
      return {} unless res.success?

      (res.value.statements&.body || []).each_with_object({}) do |n, h|
        next unless n.is_a?(Prism::DefNode) && n.receiver.nil?

        pr = n.parameters
        if pr.nil?
          h[n.name.to_s] = [0, 0]
          next
        end
        next if pr.keywords.any?(Prism::RequiredKeywordParameterNode)

        least = pr.requireds.size + pr.posts.size
        h[n.name.to_s] = [least, pr.rest.is_a?(Prism::RestParameterNode) ? nil : least + pr.optionals.size]
      end
    end

    # The names a def's parameters text ("text, n = 1") gives, [] when none
    # (or it does not read).
    def self.params_of(params)
      res = Prism.parse("def m(#{params})\nend\n")
      pr = res.success? ? res.value.statements.body[0].parameters : nil
      return [] unless pr

      (pr.requireds + pr.optionals + pr.posts).filter_map { |x| x.respond_to?(:name) && x.name&.to_s }
    end

    attr_reader :text, :objects

    # methods: {name => [least, most]}, the methods a "call" block may call
    # (methods_of(common.rb)); without them a call stays Ruby.
    def initialize(text, methods: {})
      @text = text
      @methods = (methods || {}).reject { |k, _| WORDS.include?(k) }
      res = Prism.parse(text)
      unless res.success?
        e = res.errors.first
        raise Invalid, "line #{e.location.start_line}: #{e.message}"
      end

      @starts = line_starts(text)
      @objects = []
      (res.value.statements&.body || []).each_with_index do |node, i|
        a, b = full_lines(node)
        kind = node.is_a?(Prism::CallNode) && node.receiver.nil? ? node.name.to_s : nil
        kind = "def" if node.is_a?(Prism::DefNode)
        model = if kind == "def" then def_model(node)
                elsif KINDS.include?(kind) then object_model(kind, node)
                end
        model = nil if model && self.class.gen(model) != text[a...b]
        model ||= { "kind" => "ruby", "code" => text[a...b] }
        at = at_numbers(node)
        xy = at&.map { |f, t| Integer(text[f...t]) }
        @objects << { index: i, kind: model["kind"], call: kind, line: line_of(a), from: a, to: b, model: model,
                      x: model["x"] || xy&.first, y: model["y"] || xy&.last, at: at, label: label(model, kind) }
      end
    end

    # changes: [{"index" => i or nil, "model" => Hash or nil}]: a model for
    # object i (nil: drop it), or a new object (index nil). Objects not named
    # keep their bytes. New ones go after the last of their kind.
    def write(changes)
      repl = {}
      added = []
      changes.each do |c|
        i = c["index"]
        m = c["model"]
        if i.nil?
          raise ArgumentError, "a new object needs a model" unless m

          added << m
        else
          o = @objects[Integer(i)] or raise ArgumentError, "no object #{i}"
          repl[o[:index]] = m
        end
      end
      out = +""
      pos = 0
      @objects.each do |o|
        next unless repl.key?(o[:index])

        m = repl[o[:index]]
        if m
          out << @text[pos...o[:from]] << self.class.gen(m)
          pos = o[:to]
        else
          # Dropped: its lines, and one blank line of the two around it.
          a = o[:from]
          b = o[:to]
          b += 1 if @text[b] == "\n"
          if @text[b] == "\n" && (a < 2 || @text[a - 2, 2] == "\n\n")
            b += 1
          end
          out << @text[pos...a]
          pos = b
        end
      end
      out << @text[pos..]
      added.each { |m| out = insert(out, m) }
      out
    end

    # ---- writing a model ----------------------------------------------------

    def self.gen(m)
      case m["kind"]
      when "ruby" then m["code"].to_s
      when "music" then "music #{sym(m['name'])}"
      when "outside" then "outside #{dest_args(m)}"
      when "encounter"
        a = ["every: #{int(m['every'])}", "foes: [#{Array(m['foes']).map { |f| sym(f) }.join(', ')}]"]
        a << "most: #{int(m['most'])}" unless m["most"].nil?
        a << "area: [#{Array(m['area']).map { |n| int(n) }.join(', ')}]" unless m["area"].nil?
        a << "region: #{region(m['region'])}" unless m["region"].nil?
        "encounter #{a.join(', ')}"
      when "chest"
        a = ["at: [#{int(m['x'])}, #{int(m['y'])}]"]
        a << "item: #{str(m['item'])}" unless m["item"].nil?
        a << "gold: #{int(m['gold'])}" unless m["gold"].nil?
        "chest #{a.join(', ')}"
      when "person"
        kw = {
          "look" => "look: #{str(m['look'])}", "at" => "at: [#{int(m['x'])}, #{int(m['y'])}]",
          "dir" => m["dir"].nil? ? nil : "dir: #{sym(m['dir'])}",
          "walk" => m["walk"].nil? ? nil : "walk: #{int(m['walk'])}",
          "gone" => m["gone"].nil? ? nil : "gone: #{sym(m['gone'])}",
          "appear" => m["appear"].nil? ? nil : "appear: #{sym(m['appear'])}",
          "voice" => m["voice"].nil? ? nil : "voice: #{sym(m['voice'])}"
        }
        # The order written (a key added since goes where the editor puts it).
        order = Array(m["order"]).map(&:to_s) & PERSON_KEYS
        order += PERSON_KEYS - order
        with_body("person #{[sym(m['id']), *kw.values_at(*order).compact].join(', ')}", m["body"])
      when "search", "step"
        with_body("#{m['kind']} at: [#{int(m['x'])}, #{int(m['y'])}]", m["body"])
      when "arrive" then with_body("arrive", m["body"])
      when "def"
        name = m["name"].to_s
        raise ArgumentError, "a method's name: a-z, 0-9 and _ (#{name.inspect})" unless name.match?(DEF_NAME)

        params = m["params"].nil? ? "" : "(#{m['params']})"
        inner = gen_block(Array(m["body"]), "  ")
        "def #{name}#{params}\n#{inner.empty? ? '' : "#{inner}\n"}end"
      else raise ArgumentError, "no kind of object #{m['kind'].inspect}"
      end
    end

    def self.with_body(head, body)
      inner = gen_block(Array(body), "  ")
      "#{head} do\n#{inner.empty? ? '' : "#{inner}\n"}end"
    end

    # The lines of blocks at indent (no newline at the end).
    def self.gen_block(blocks, ind)
      blocks.map { |b| gen_stmt(b, ind) }.join("\n")
    end

    def self.gen_stmt(b, ind)
      case b["t"]
      when "blank" then ""
      when "comment" then "#{ind}#{b['text']}"
      when "ruby"
        code = b["code"].to_s
        b["fixed"] ? code : code.split("\n", -1).map { |l| l.empty? ? l : ind + l }.join("\n")
      when "say" then "#{ind}say #{str(b['text'])}"
      when "say_arg"
        raise ArgumentError, "say: #{b['name'].inspect} is not a parameter's name" unless b["name"].to_s.match?(/\A[a-z_][A-Za-z0-9_]*\z/)

        "#{ind}say #{b['name']}"
      when "set", "clear" then "#{ind}#{b['t']} #{sym(b['name'])}"
      when "give", "take" then "#{ind}#{b['t']} #{str(b['item'])}"
      when "gold" then "#{ind}gold #{int(b['n'])}"
      when "inn" then "#{ind}inn #{int(b['price'])}"
      when "join", "leave" then "#{ind}#{b['t']} #{sym(b['id'])}"
      when "warp" then "#{ind}warp #{dest_args(b)}"
      when "call" then "#{ind}#{call_text(b)}"
      when "battle" then "#{ind}battle #{battle_args(b)}"
      when "shop" then "#{ind}shop #{Array(b['items']).map { |s| str(s) }.join(', ')}"
      when *BARE then "#{ind}#{b['t']}"
      when "wait" then "#{ind}wait #{int(b['ms'])}"
      when "shake" then b["ms"].nil? ? "#{ind}shake" : "#{ind}shake #{int(b['ms'])}"
      when "se" then "#{ind}se #{sym(b['name'])}"
      when "bgm" then b["name"].nil? ? "#{ind}bgm" : "#{ind}bgm #{sym(b['name'])}"
      when "balloon" then "#{ind}balloon #{actor(b['id'])}, #{sym(b['kind'])}"
      when "move"
        dirs = Array(b["dirs"])
        raise ArgumentError, "move needs a direction" if dirs.empty?

        "#{ind}move #{actor(b['id'])}, #{dirs.map { |d| sym(d) }.join(', ')}"
      when "turn" then "#{ind}turn #{actor(b['id'])}, #{sym(b['dir'])}"
      when "heal", "hurt", "exp" then "#{ind}#{b['t']} #{sym(b['id'])}, #{int(b['n'])}"
      when "level_up" then "#{ind}level_up #{sym(b['id'])}"
      when "learn" then "#{ind}learn #{sym(b['id'])}, #{str(b['spell'])}"
      when "equip" then "#{ind}equip #{sym(b['id'])}, #{str(b['item'])}"
      when "number" then "#{ind}vars[#{sym(b['name'])}] = number #{str(b['text'])}, max: #{int(b['max'])}"
      when "var"
        raise ArgumentError, "no assignment #{b['op'].inspect}" unless VAR_OPS.include?(b["op"])

        "#{ind}vars[#{sym(b['name'])}] #{b['op']} #{int(b['n'])}"
      when "flagset" then "#{ind}flags[#{sym(b['name'])}] = #{bool(b['value'])}"
      when "selfset" then "#{ind}me.self[#{sym(b['name'])}] = #{bool(b['value'])}"
      when "if" then gen_if(b, ind)
      when "choose" then gen_choose(b, ind)
      else raise ArgumentError, "no kind of block #{b['t'].inspect}"
      end
    end

    def self.gen_if(b, ind)
      deeper = "#{ind}  "
      out = ["#{ind}#{b['unless'] ? 'unless' : 'if'} #{gen_cond(b['cond'], b['or'])}"]
      add = ->(body) { out << gen_block(body, deeper) unless Array(body).empty? }
      add.call(b["then"])
      Array(b["elifs"]).each do |e|
        out << "#{ind}elsif #{gen_cond(e['cond'], e['or'])}"
        add.call(e["body"])
      end
      unless b["else"].nil?
        out << "#{ind}else"
        add.call(b["else"])
      end
      out << "#{ind}end"
      out.join("\n")
    end

    def self.gen_choose(b, ind)
      deeper = "#{ind}  "
      out = ["#{ind}#{b['var']} = choose #{([b['text']] + Array(b['labels'])).map { |s| str(s) }.join(', ')}",
             "#{ind}case #{b['var']}"]
      Array(b["whens"]).each do |w|
        if b["inline"] && inline?(w["body"])
          out << "#{ind}when #{int(w['n'])} then #{gen_stmt(w['body'][0], '')}"
        else
          out << "#{ind}when #{int(w['n'])}"
          out << gen_block(w["body"], deeper) unless Array(w["body"]).empty?
        end
      end
      unless b["else"].nil?
        if b["inline"] && inline?(b["else"])
          out << "#{ind}else #{gen_stmt(b['else'][0], '')}"
        else
          out << "#{ind}else"
          out << gen_block(b["else"], deeper) unless b["else"].empty?
        end
      end
      out << "#{ind}end"
      out.join("\n")
    end

    # One plain command: it can stand after "then".
    def self.inline?(body)
      body = Array(body)
      body.size == 1 && !%w[if choose ruby comment blank].include?(body[0]["t"])
    end

    def self.gen_cond(terms, any = false)
      terms = Array(terms)
      raise ArgumentError, "a condition needs a term" if terms.empty?

      terms.map do |t|
        s = case t["c"]
            when "flag" then "flags[#{sym(t['name'])}]"
            when "var" then "vars[#{sym(t['name'])}] #{cmp(t)}"
            when "self" then "me.self[#{sym(t['name'])}]"
            when "first" then "me.first_time?"
            when "party" then "party.include?(#{sym(t['member'])})"
            when "size" then "party.size #{cmp(t)}"
            when "member"
              raise ArgumentError, "no member number #{t['stat'].inspect}" unless MEMBER_STATS.include?(t["stat"])

              "#{who(t['who'])}.#{t['stat']} #{cmp(t)}"
            when "state"
              raise ArgumentError, "no member state #{t['state'].inspect}" unless MEMBER_STATES.include?(t["state"])

              "#{who(t['who'])}.#{t['state']}?"
            when "equipped" then "#{who(t['who'])}.equipped?(#{str(t['item'])})"
            when "knows" then "#{who(t['who'])}.knows?(#{str(t['spell'])})"
            when "has" then "bag.has?(#{str(t['item'])})"
            when "count" then "bag[#{str(t['item'])}] #{cmp(t)}"
            when "money" then "money #{cmp(t)}"
            when "facing"
              raise ArgumentError, "facing compares with == or !=" unless %w[== !=].include?(t["op"])

              "player.facing #{t['op']} #{sym(t['dir'])}"
            when "in" then "player.in?(#{sym(t['map'])})"
            when "pos"
              raise ArgumentError, "player.x or player.y, not #{t['axis'].inspect}" unless %w[x y].include?(t["axis"])

              "player.#{t['axis']} #{cmp(t)}"
            when "region" then "player.region #{cmp(t)}"
            when "stat"
              raise ArgumentError, "no stats.#{t['name']}" unless STATS.include?(t["name"])

              "stats.#{t['name']} #{cmp(t)}"
            when "pick" then "pick_item(#{str(t['text'])}) == #{str(t['item'])}"
            when "battle" then "battle(#{battle_args(t)})"
            when "ask"
              raise ArgumentError, "ask stands alone in a condition" unless terms.size == 1

              next "ask #{str(t['text'])}"
            else raise ArgumentError, "no condition #{t['c'].inspect}"
            end
        if t["not"]
          raise ArgumentError, "a comparison is not negated with !" if COMPARED.include?(t["c"])

          "!#{s}"
        else
          s
        end
      end.join(any ? " || " : " && ")
    end

    COMPARED = %w[var size member count money facing stat pick pos region].freeze

    def self.cmp(t)
      raise ArgumentError, "no comparison #{t['op'].inspect}" unless OPS.include?(t["op"])

      "#{t['op']} #{int(t['n'])}"
    end

    def self.who(id) = id.nil? ? "party.leader" : "party[#{sym(id)}]"

    # Who a verb moves: a person's id, or me (nil).
    def self.actor(id) = id.nil? ? "me" : sym(id)

    def self.bool(v)
      raise ArgumentError, "true or false expected, got #{v.inspect}" unless [true, false].include?(v)

      v.to_s
    end

    def self.battle_args(b)
      a = Array(b["foes"]).map { |f| sym(f) }
      raise ArgumentError, "a battle needs a monster" if a.empty?

      a << "boss: true" if b["boss"]
      a.join(", ")
    end

    def self.str(s)
      raise ArgumentError, "text expected, got #{s.inspect}" unless s.is_a?(String)

      out = +'"'
      s.each_char do |c|
        out << case c
               when "\\" then "\\\\"
               when '"' then '\\"'
               when "\n" then "\\n"
               when "\t" then "\\t"
               when "#" then "#"
               else c.match?(/\p{Cntrl}/) ? format("\\u%04X", c.ord) : c
               end
      end
      out << '"'
      out.gsub(/#(?=[{$@])/, "\\#")
    end

    def self.sym(s)
      s = s.to_s
      raise ArgumentError, "a name is empty" if s.empty?

      s.match?(/\A[a-z_][A-Za-z0-9_]*[?!]?\z/) ? ":#{s}" : ":#{str(s)}"
    end

    # Where warp and outside lead: :map, x, y[, :dir] or :map, :place[, :dir],
    # and ", arrive: true" when the map's arrive runs there.
    def self.dest_args(m)
      at = m["place"].nil? ? [int(m["x"]), int(m["y"])] : [sym(m["place"])]
      [sym(m["map"]), *at, m["dir"] && sym(m["dir"]), m["arrive"] ? "arrive: true" : nil].compact.join(", ")
    end

    # A call of a method of common.rb: name, name args or name(args).
    def self.call_text(b)
      name = b["name"].to_s
      raise ArgumentError, "a method's name: a-z, 0-9 and _ (#{name.inspect})" unless name.match?(DEF_NAME)

      args = Array(b["args"]).map { |a| arg(a) }.join(", ")
      if b["paren"] then "#{name}(#{args})"
      elsif args.empty? then name
      else "#{name} #{args}"
      end
    end

    # One value given to a method: {k: str|int|sym|bool, v}.
    def self.arg(a)
      case a["k"]
      when "str" then str(a["v"])
      when "int" then int(a["v"])
      when "sym" then sym(a["v"])
      when "bool" then bool(a["v"])
      else raise ArgumentError, "no kind of value #{a['k'].inspect}"
      end
    end

    # A region's number for encounter region: (1 to 9).
    def self.region(n)
      raise ArgumentError, "a region is 1 to #{REGIONS.max}, not #{n.inspect}" unless n.is_a?(Integer) && REGIONS.cover?(n)

      n.to_s
    end

    def self.int(n)
      raise ArgumentError, "a number expected, got #{n.inspect}" unless n.is_a?(Integer)

      n.to_s
    end

    private

    # Where each line starts (characters).
    def line_starts(text)
      s = [0]
      off = 0
      text.each_line do |l|
        off += l.length
        s << off if l.end_with?("\n")
      end
      s
    end

    def line_of(off) = @starts.bsearch_index { |s| s > off }.then { |i| (i || @starts.size) - 1 }

    # Character offsets: Prism's are bytes.
    def coff(byte) = @text.byteslice(0, byte).length

    # [from, to): the lines a node is on, whole (no newline at the end).
    def full_lines(node)
      a = coff(node.location.start_offset)
      b = coff(node_end(node))
      a = @starts[line_of(a)]
      nl = @text.index("\n", b)
      b = nl || @text.length
      [a, b]
    end

    # Where a node ends, a heredoc's body (after the node's own line) included.
    def node_end(node)
      e = node.location.end_offset
      stack = [node]
      while (n = stack.pop)
        if n.respond_to?(:closing_loc) && n.respond_to?(:opening_loc) && n.opening_loc&.slice&.start_with?("<<")
          c = n.closing_loc
          e = [e, c.end_offset - (c.slice.end_with?("\n") ? 1 : 0)].max
        end
        stack.concat(n.compact_child_nodes)
      end
      e
    end

    def col(node) = coff(node.location.start_offset) - @starts[line_of(coff(node.location.start_offset))]

    def at_numbers(node)
      return nil unless node.is_a?(Prism::CallNode)

      at = kwargs(node)["at"]
      return nil unless at.is_a?(Prism::ArrayNode) && at.elements.size == 2 && at.elements.all?(Prism::IntegerNode)

      at.elements.map { |e| [coff(e.location.start_offset), coff(e.location.end_offset)] }
    end

    def label(m, call)
      case m["kind"]
      when "person" then m["id"]
      when "def" then m["name"]
      when "chest" then m["item"] || (m["gold"] && "#{m['gold']} G") || "chest"
      when "ruby" then call || m["code"].lines.first.to_s.strip[0, 40]
      else m["kind"]
      end
    end

    # ---- reading ------------------------------------------------------------

    def args(node) = (node.arguments&.arguments || []).reject { |a| a.is_a?(Prism::KeywordHashNode) }

    def kwargs(node)
      (node.arguments&.arguments || []).grep(Prism::KeywordHashNode).flat_map(&:elements).to_h do |e|
        [e.respond_to?(:key) && e.key.is_a?(Prism::SymbolNode) ? e.key.unescaped : nil, e.respond_to?(:value) ? e.value : nil]
      end
    end

    def body_of(node)
      blk = node.block
      return nil unless blk.is_a?(Prism::BlockNode) && blk.parameters.nil?

      stmts(blk.body, col(node) + 2, blk)
    end

    # Values: nil when the node is not that plain kind.
    def v_str(n) = n.is_a?(Prism::StringNode) && n.opening_loc&.slice == '"' ? n.unescaped : nil
    def v_sym(n) = n.is_a?(Prism::SymbolNode) && n.value_loc ? n.unescaped : nil
    def v_int(n) = n.is_a?(Prism::IntegerNode) ? n.value : nil
    def v_true(n) = n.is_a?(Prism::TrueNode)

    # warp's and outside's arguments: {map, x, y, dir} or {map, place, dir},
    # and arrive: true when it is written so (k: the keywords).
    def dest_model(a, k = {})
      return nil unless k.empty? || (k.keys == ["arrive"] && v_true(k["arrive"]))

      m = dest_at(a)
      m["arrive"] = true if m && !k.empty?
      m
    end

    def dest_at(a)
      if a[1].is_a?(Prism::SymbolNode)
        return nil unless (2..3).cover?(a.size)

        m = { "map" => v_sym(a[0]), "place" => v_sym(a[1]), "dir" => a[2] && v_sym(a[2]) }
        return m["map"] && m["place"] && (a.size == 2 || m["dir"]) ? m : nil
      end
      return nil unless (3..4).cover?(a.size)

      m = { "map" => v_sym(a[0]), "x" => v_int(a[1]), "y" => v_int(a[2]), "dir" => a[3] && v_sym(a[3]) }
      m.values_at("map", "x", "y").all? && (a.size == 3 || m["dir"]) ? m : nil
    end

    def v_at(n)
      return nil unless n.is_a?(Prism::ArrayNode) && n.elements.size == 2

      x, y = n.elements.map { |e| v_int(e) }
      x && y ? [x, y] : nil
    end

    def object_model(kind, node)
      a = args(node)
      k = kwargs(node)
      return nil if k.key?(nil)

      case kind
      when "music"
        n = v_sym(a[0])
        n && a.size == 1 && k.empty? && node.block.nil? ? { "kind" => kind, "name" => n } : nil
      when "outside"
        return nil unless node.block.nil?

        d = dest_model(a, k)
        d && { "kind" => kind }.merge(d)
      when "encounter"
        return nil unless a.empty? && node.block.nil? && (k.keys - %w[every foes most area region]).empty?

        foes = k["foes"].is_a?(Prism::ArrayNode) ? k["foes"].elements.map { |f| v_sym(f) } : nil
        area = k["area"] && (k["area"].is_a?(Prism::ArrayNode) ? k["area"].elements.map { |e| v_int(e) } : [nil])
        m = { "kind" => kind, "every" => v_int(k["every"]), "foes" => foes,
              "most" => k["most"] && v_int(k["most"]), "area" => area }
        m["region"] = v_int(k["region"]) if k.key?("region")
        ok = m["every"] && foes&.all? && (k["most"].nil? || m["most"]) && (area.nil? || (area.size == 4 && area.all?)) &&
             (!k.key?("region") || REGIONS.cover?(m["region"]))
        ok ? m : nil
      when "chest"
        return nil unless a.empty? && node.block.nil? && (k.keys - %w[at item gold]).empty?

        at = v_at(k["at"])
        m = { "kind" => kind, "x" => at&.first, "y" => at&.last,
              "item" => k["item"] && v_str(k["item"]), "gold" => k["gold"] && v_int(k["gold"]) }
        at && (k["item"].nil? || m["item"]) && (k["gold"].nil? || m["gold"]) ? m : nil
      when "person"
        return nil unless a.size == 1 && (k.keys - PERSON_KEYS).empty?

        at = v_at(k["at"])
        body = body_of(node)
        m = { "kind" => kind, "id" => v_sym(a[0]), "look" => v_str(k["look"]), "x" => at&.first, "y" => at&.last,
              "dir" => k["dir"] && v_sym(k["dir"]), "walk" => k["walk"] && v_int(k["walk"]),
              "gone" => k["gone"] && v_sym(k["gone"]), "body" => body }
        m = m.merge("appear" => v_sym(k["appear"]), "body" => m.delete("body")) if k["appear"]
        m = m.merge("voice" => v_sym(k["voice"]), "body" => m.delete("body")) if k["voice"]
        ok = m["id"] && m["look"] && at && body && %w[dir walk gone appear voice].all? { |f| k[f].nil? || !m[f].nil? }
        # Keywords in another order than the editor's: that order is kept.
        m = m.merge("order" => k.keys, "body" => m.delete("body")) if ok && k.keys != PERSON_KEYS & k.keys
        ok ? m : nil
      when "search", "step"
        return nil unless a.empty? && k.keys == ["at"]

        at = v_at(k["at"])
        body = body_of(node)
        at && body ? { "kind" => kind, "x" => at[0], "y" => at[1], "body" => body } : nil
      when "arrive"
        body = a.empty? && k.empty? ? body_of(node) : nil
        body ? { "kind" => kind, "body" => body } : nil
      end
    end

    # def name(params) ... end at the top: its body as blocks. nil for
    # another form (a receiver, no parentheses around the parameters, a
    # one-line def, rescue in it).
    def def_model(node)
      return nil unless node.receiver.nil? && node.end_keyword_loc && node.name.to_s.match?(DEF_NAME)
      return nil if node.parameters && node.lparen_loc.nil?
      return nil unless node.body.nil? || node.body.is_a?(Prism::StatementsNode)

      params = node.lparen_loc ? @text.byteslice(node.lparen_loc.end_offset...node.rparen_loc.start_offset).force_encoding(Encoding::UTF_8) : nil
      @args = param_names(node)
      body = stmts(node.body, col(node) + 2, node)
      { "kind" => "def", "name" => node.name.to_s, "params" => params, "body" => body }
    ensure
      @args = nil
    end

    # The names of a def's parameters (plain and optional) that its body
    # never writes to: `say NAME` of one of them is a say_arg block.
    def param_names(node)
      pr = node.parameters
      return [] unless pr

      names = (pr.requireds + pr.optionals + pr.posts).filter_map { |x| x.respond_to?(:name) && x.name&.to_s }
      written = []
      stack = [node.body].compact
      while (x = stack.pop)
        written << x.name.to_s if x.class.name.match?(/LocalVariable\w*(Write|Target)Node\z/)
        stack.concat(x.compact_child_nodes)
      end
      names - written
    end

    # say NAME, NAME a parameter of the def being read (param_names).
    def say_arg_model(n)
      return nil unless @args && n.name == :say && n.opening_loc.nil? && kwargs(n).empty?

      a = args(n)
      v = a[0]
      return nil unless a.size == 1 && v.is_a?(Prism::LocalVariableReadNode) && v.depth.zero? && @args.include?(v.name.to_s)

      { "t" => "say_arg", "name" => v.name.to_s }
    end

    # A body's statements (and the comments and blank lines between them)
    # as blocks; ind: the column they are written at.
    def stmts(node, ind, owner)
      list = node.is_a?(Prism::StatementsNode) ? node.body : []
      out = []
      # The lines between the opening line and the closing one.
      first_line = line_of(coff(owner.location.start_offset)) + 1
      last_line = line_of(coff(owner.location.end_offset)) - 1
      i = 0
      line = first_line
      while i < list.size
        n = list[i]
        group = [n]
        # choose: "v = choose ..." and the "case v" right after it.
        if choose_assign?(n) && list[i + 1].is_a?(Prism::CaseNode) &&
           list[i + 1].predicate.is_a?(Prism::LocalVariableReadNode) && list[i + 1].predicate.name == n.name
          group << list[i + 1]
        end
        a = full_lines(group.first)[0]
        b = full_lines(group.last)[1]
        # Statements sharing a line: one ruby block for all of them.
        while list[i + group.size] && line_of(coff(list[i + group.size].location.start_offset)) <= line_of(b)
          group << list[i + group.size]
          b = full_lines(group.last)[1]
        end
        out.concat(gap(line, line_of(a) - 1, ind))
        out << block_of(group, ind, a, b)
        line = line_of(b) + 1
        i += group.size
      end
      out.concat(gap(line, last_line, ind))
      join_ruby(out, ind)
    end

    # Ruby boxes one after another (no blank or comment line between) are
    # one box, as they were written: a box of several statements comes back
    # as one. Their lines are kept as they are, so writing gives the bytes
    # again.
    def join_ruby(list, ind)
      pre = " " * ind
      list.each_with_object([]) do |b, out|
        last = out.last
        if b["t"] == "ruby" && last && last["t"] == "ruby"
          if last["fixed"] || b["fixed"]
            raw = ->(x) { x["fixed"] ? x["code"] : x["code"].split("\n", -1).map { |l| l.empty? ? l : pre + l }.join("\n") }
            out[-1] = { "t" => "ruby", "code" => "#{raw.call(last)}\n#{raw.call(b)}", "fixed" => true }
          else
            out[-1] = { "t" => "ruby", "code" => "#{last['code']}\n#{b['code']}" }
          end
        else
          out << b
        end
      end
    end

    # Blank lines and comment lines from line a to b.
    def gap(a, b, ind)
      (a..b).map do |l|
        s = @text[@starts[l]...(@starts[l + 1] ? @starts[l + 1] - 1 : @text.length)]
        if s.empty? then { "t" => "blank" }
        elsif s.start_with?(" " * ind) && s[ind] == "#" then { "t" => "comment", "text" => s[ind..] }
        else ruby_block(s, ind)
        end
      end
    end

    def block_of(group, ind, a, b)
      src = @text[a...b]
      blk = (group.size == 1 || choose_group?(group) ? stmt_model(group, ind) : nil)
      blk = nil if blk && self.class.gen_stmt(blk, " " * ind) != src
      blk || ruby_block(src, ind)
    end

    def choose_group?(g) = g.size == 2 && choose_assign?(g[0]) && g[1].is_a?(Prism::CaseNode)

    def ruby_block(src, ind)
      pre = " " * ind
      lines = src.split("\n", -1)
      if lines.all? { |l| l.empty? || l.start_with?(pre) }
        { "t" => "ruby", "code" => lines.map { |l| l.delete_prefix(pre) }.join("\n") }
      else
        { "t" => "ruby", "code" => src, "fixed" => true }
      end
    end

    def choose_assign?(n)
      n.is_a?(Prism::LocalVariableWriteNode) && n.value.is_a?(Prism::CallNode) && n.value.receiver.nil? &&
        n.value.name == :choose
    end

    def stmt_model(group, ind)
      n = group.first
      return choose_model(group, ind) if group.size == 2

      case n
      when Prism::IfNode then if_model(n, ind, false)
      when Prism::UnlessNode then n.else_clause ? nil : if_model(n, ind, true)
      when Prism::CallNode
        if n.block
          nil
        elsif n.receiver.nil? then say_arg_model(n) || simple_model(n) || call_model(n)
        else index_write_model(n)
        end
      when Prism::IndexOperatorWriteNode then var_op_model(n)
      end
    end

    # vars[:v] = n, flags[:f] = true / false, me.self[:a] = true / false.
    def index_write_model(n)
      return nil unless n.name == :[]= && n.block.nil?

      a = args(n)
      return nil unless a.size == 2 && (name = v_sym(a[0]))

      r = n.receiver
      if plain?(r, :vars) && (nm = number_call(a[1]))
        { "t" => "number", "name" => name }.merge(nm)
      elsif plain?(r, :vars)
        (v = v_int(a[1])) ? { "t" => "var", "name" => name, "op" => "=", "n" => v } : nil
      elsif plain?(r, :flags) && (b = v_bool(a[1])) != nil
        { "t" => "flagset", "name" => name, "value" => b }
      elsif r.is_a?(Prism::CallNode) && r.name == :self && plain?(r.receiver, :me) && r.arguments.nil? && r.block.nil? &&
            (b = v_bool(a[1])) != nil
        { "t" => "selfset", "name" => name, "value" => b }
      end
    end

    # vars[:v] += n / -= n.
    def var_op_model(n)
      op = n.binary_operator.to_s
      a = n.arguments&.arguments || []
      return nil unless %w[+ -].include?(op) && plain?(n.receiver, :vars) && n.block.nil? && a.size == 1

      name = v_sym(a[0])
      v = v_int(n.value)
      name && v ? { "t" => "var", "name" => name, "op" => "#{op}=", "n" => v } : nil
    end

    # A bare call of name: `vars`, `party` (no receiver, arguments or block).
    def plain?(n, name)
      n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == name && n.arguments.nil? && n.block.nil?
    end

    # number "text", max: n
    def number_call(n)
      return nil unless n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == :number && n.block.nil?

      a = args(n)
      k = kwargs(n)
      return nil unless a.size == 1 && (t = v_str(a[0])) && k.keys == ["max"] && (m = v_int(k["max"]))

      { "text" => t, "max" => m }
    end

    # A verb's person: :id => [id], me => [nil].
    def v_actor(n)
      if n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == :me && n.arguments.nil? && n.block.nil? then [nil]
      elsif (s = v_sym(n)) then [s]
      end
    end

    def v_bool(n)
      if n.is_a?(Prism::TrueNode) then true
      elsif n.is_a?(Prism::FalseNode) then false
      end
    end

    def simple_model(n)
      name = n.name.to_s
      return nil unless SIMPLE.include?(name) || name == "say"

      a = args(n)
      k = kwargs(n)
      return nil if k.key?(nil) || (!k.empty? && !%w[battle warp].include?(name))

      m = case name
          when "say" then a.size == 1 && (t = v_str(a[0])) ? { "text" => t } : nil
          when "set", "clear" then a.size == 1 && (s = v_sym(a[0])) ? { "name" => s } : nil
          when "give", "take" then a.size == 1 && (s = v_str(a[0])) ? { "item" => s } : nil
          when "gold" then a.size == 1 && (v = v_int(a[0])) ? { "n" => v } : nil
          when "inn" then a.size == 1 && (v = v_int(a[0])) ? { "price" => v } : nil
          when "join", "leave" then a.size == 1 && (s = v_sym(a[0])) ? { "id" => s } : nil
          when "warp" then dest_model(a, k)
          when "battle" then battle_model(a, k)
          when "shop"
            items = a.map { |x| v_str(x) }
            !items.empty? && items.all? ? { "items" => items } : nil
          when *BARE then a.empty? ? {} : nil
          when "wait" then a.size == 1 && (v = v_int(a[0])) ? { "ms" => v } : nil
          when "shake"
            if a.empty? then { "ms" => nil }
            elsif a.size == 1 && (v = v_int(a[0])) then { "ms" => v }
            end
          when "se" then a.size == 1 && (s = v_sym(a[0])) ? { "name" => s } : nil
          when "bgm"
            if a.empty? then { "name" => nil }
            elsif a.size == 1 && (s = v_sym(a[0])) then { "name" => s }
            end
          when "balloon"
            w = v_actor(a[0])
            a.size == 2 && w && (s = v_sym(a[1])) ? { "id" => w[0], "kind" => s } : nil
          when "move"
            w = v_actor(a[0])
            dirs = a[1..].to_a.map { |x| v_sym(x) }
            w && !dirs.empty? && dirs.all? ? { "id" => w[0], "dirs" => dirs } : nil
          when "turn"
            w = v_actor(a[0])
            a.size == 2 && w && (s = v_sym(a[1])) ? { "id" => w[0], "dir" => s } : nil
          when "heal", "hurt", "exp"
            a.size == 2 && (s = v_sym(a[0])) && (v = v_int(a[1])) ? { "id" => s, "n" => v } : nil
          when "level_up" then a.size == 1 && (s = v_sym(a[0])) ? { "id" => s } : nil
          when "learn" then a.size == 2 && (s = v_sym(a[0])) && (t = v_str(a[1])) ? { "id" => s, "spell" => t } : nil
          when "equip" then a.size == 2 && (s = v_sym(a[0])) && (t = v_str(a[1])) ? { "id" => s, "item" => t } : nil
          end
      m && { "t" => name }.merge(m)
    end

    # name args / name(args): a method of common.rb (methods:) given as
    # many plain values (text, number, symbol, true / false) as its def takes.
    def call_model(n)
      name = n.name.to_s
      lim = @methods[name] or return nil
      return nil if n.block || !name.match?(DEF_NAME)

      list = n.arguments&.arguments || []
      return nil unless list.size >= lim[0] && (lim[1].nil? || list.size <= lim[1])

      args = list.map do |x|
        if (s = v_str(x)) then { "k" => "str", "v" => s }
        elsif (i = v_int(x)) then { "k" => "int", "v" => i }
        elsif (s = v_sym(x)) then { "k" => "sym", "v" => s }
        elsif !(b = v_bool(x)).nil? then { "k" => "bool", "v" => b }
        else return nil
        end
      end
      { "t" => "call", "name" => name, "args" => args, "paren" => !n.opening_loc.nil? }
    end

    def battle_model(a, k)
      return nil unless (k.keys - ["boss"]).empty? && (k["boss"].nil? || v_true(k["boss"]))

      foes = a.map { |x| v_sym(x) }
      !foes.empty? && foes.all? ? { "foes" => foes, "boss" => !k["boss"].nil? } : nil
    end

    # if / elsif / else (or unless): the branches' statements one deeper.
    def if_model(n, ind, neg)
      cond, any = cond_model(n.predicate)
      return nil unless cond

      m = { "t" => "if", "unless" => neg, "cond" => cond }
      m["or"] = true if any
      m.merge!("then" => stmts_between(n.statements, n, ind + 2), "elifs" => [], "else" => nil)
      e = neg ? nil : n.subsequent
      while e
        if e.is_a?(Prism::IfNode)
          c, any = cond_model(e.predicate)
          return nil unless c

          el = { "cond" => c }
          el["or"] = true if any
          el["body"] = stmts_between(e.statements, e, ind + 2)
          m["elifs"] << el
          e = e.subsequent
        else
          m["else"] = stmts_between(e.statements, e, ind + 2)
          e = nil
        end
      end
      m
    end

    # Statements of a branch: the comments and blank lines are those of the
    # lines the branch spans (from its keyword's line to the next keyword).
    def stmts_between(node, owner, ind)
      stmts(node, ind, owner_span(owner))
    end

    Span = Struct.new(:location)
    Loc = Struct.new(:start_offset, :end_offset)

    # The branch's own lines: after its keyword's line, before the line of
    # the keyword that ends it (elsif, else, end).
    def owner_span(owner)
      start = owner.location.start_offset
      stop = case owner
             when Prism::IfNode then (owner.subsequent&.location || owner.end_keyword_loc || owner.location).start_offset
             when Prism::UnlessNode then (owner.end_keyword_loc || owner.location).start_offset
             when Prism::ElseNode then (owner.end_keyword_loc || owner.location).start_offset
             when Prism::WhenNode then owner.location.end_offset + 1
             else owner.location.end_offset
             end
      Span.new(Loc.new(start, stop))
    end

    # [terms, or?]: the terms of a condition joined all by && or all by ||
    # (nil when they are mixed or a term is not one of the known forms).
    def cond_model(p)
      join = p.is_a?(Prism::OrNode) ? Prism::OrNode : Prism::AndNode
      terms = []
      stack = [p]
      while (x = stack.shift)
        if x.is_a?(join)
          stack.unshift(x.left, x.right)
          next
        end
        t = term_model(x) or return nil
        terms << t
      end
      return nil if terms.size > 1 && terms.any? { |t| t["c"] == "ask" }

      [terms, join == Prism::OrNode]
    end

    def term_model(x)
      neg = false
      if x.is_a?(Prism::CallNode) && x.name == :! && x.receiver && x.arguments.nil?
        neg = true
        x = x.receiver
      end
      return nil unless x.is_a?(Prism::CallNode) && x.block.nil?

      t = x.receiver.nil? ? bare_term(x, neg) : (neg ? bool_term(x) : compare_term(x) || bool_term(x))
      return nil unless t

      t["not"] = true if neg
      t
    end

    def bare_term(x, neg)
      a = args(x)
      case x.name
      when :battle then (b = battle_model(a, kwargs(x))) ? { "c" => "battle" }.merge(b) : nil
      when :ask then !neg && a.size == 1 && (s = v_str(a[0])) ? { "c" => "ask", "text" => s } : nil
      end
    end

    # A term that is true or false as it stands (it can take "!").
    def bool_term(x)
      r = x.receiver
      a = args(x)
      return nil unless kwargs(x).empty?

      case x.name
      when :[]
        return nil unless a.size == 1 && (s = v_sym(a[0]))

        if plain?(r, :flags) then { "c" => "flag", "name" => s }
        elsif self_call?(r) then { "c" => "self", "name" => s }
        end
      when :first_time? then a.empty? && plain?(r, :me) ? { "c" => "first" } : nil
      when :include? then a.size == 1 && plain?(r, :party) && (s = v_sym(a[0])) ? { "c" => "party", "member" => s } : nil
      when :has? then a.size == 1 && plain?(r, :bag) && (s = v_str(a[0])) ? { "c" => "has", "item" => s } : nil
      when :in? then a.size == 1 && plain?(r, :player) && (s = v_sym(a[0])) ? { "c" => "in", "map" => s } : nil
      when :alive?, :asleep?, :poisoned?
        w = who_of(r)
        a.empty? && w ? { "c" => "state", "who" => w[0], "state" => x.name.to_s.chomp("?") } : nil
      when :equipped?
        w = who_of(r)
        a.size == 1 && w && (s = v_str(a[0])) ? { "c" => "equipped", "who" => w[0], "item" => s } : nil
      when :knows?
        w = who_of(r)
        a.size == 1 && w && (s = v_str(a[0])) ? { "c" => "knows", "who" => w[0], "spell" => s } : nil
      end
    end

    # "thing op n": vars, the party's size, a member's number, the bag's
    # count, money, the stats, player.x / player.y; and player.facing == :dir.
    def compare_term(x)
      op = x.name.to_s
      a = args(x)
      return nil unless EventScript::OPS.include?(op) && a.size == 1 && kwargs(x).empty?

      l = x.receiver
      if op == "==" && l.is_a?(Prism::CallNode) && l.receiver.nil? && l.name == :pick_item && l.block.nil? &&
         args(l).size == 1 && (t = v_str(args(l)[0])) && l.opening_loc && (it = v_str(a[0]))
        return { "c" => "pick", "text" => t, "item" => it }
      end
      if l.is_a?(Prism::CallNode) && l.name == :facing && plain?(l.receiver, :player) && l.arguments.nil?
        return %w[== !=].include?(op) && (d = v_sym(a[0])) ? { "c" => "facing", "op" => op, "dir" => d } : nil
      end

      n = v_int(a[0])
      return nil unless n && l.is_a?(Prism::CallNode) && l.block.nil?

      t = if plain?(l, :money) then { "c" => "money" }
          elsif l.name == :[] && plain?(l.receiver, :vars) && args(l).size == 1 && (s = v_sym(args(l)[0]))
            { "c" => "var", "name" => s }
          elsif l.name == :[] && plain?(l.receiver, :bag) && args(l).size == 1 && (s = v_str(args(l)[0]))
            { "c" => "count", "item" => s }
          elsif l.arguments.nil? && l.name == :size && plain?(l.receiver, :party) then { "c" => "size" }
          elsif l.arguments.nil? && plain?(l.receiver, :stats) && EventScript::STATS.include?(l.name.to_s)
            { "c" => "stat", "name" => l.name.to_s }
          elsif l.arguments.nil? && %i[x y].include?(l.name) && plain?(l.receiver, :player)
            { "c" => "pos", "axis" => l.name.to_s }
          elsif l.arguments.nil? && l.name == :region && plain?(l.receiver, :player) then { "c" => "region" }
          elsif l.arguments.nil? && EventScript::MEMBER_STATS.include?(l.name.to_s) && (w = who_of(l.receiver))
            { "c" => "member", "who" => w[0], "stat" => l.name.to_s }
          end
      t&.merge("op" => op, "n" => n)
    end

    # party[:id] => [id], party.leader => [nil], else nil.
    def who_of(r)
      return nil unless r.is_a?(Prism::CallNode) && r.block.nil? && plain?(r.receiver, :party)

      if r.name == :leader && r.arguments.nil? then [nil]
      elsif r.name == :[] && args(r).size == 1 && (s = v_sym(args(r)[0])) then [s]
      end
    end

    def self_call?(r)
      r.is_a?(Prism::CallNode) && r.name == :self && plain?(r.receiver, :me) && r.arguments.nil? && r.block.nil?
    end

    def choose_model(group, ind)
      asg, cs = group
      call = asg.value
      a = args(call)
      return nil unless kwargs(call).empty? && a.size >= 2 && a.all? { |x| v_str(x) }

      whens = []
      inline = false
      cs.conditions.each do |w|
        return nil unless w.is_a?(Prism::WhenNode) && w.conditions.size == 1 && (n = v_int(w.conditions[0]))

        # "when 0 then say ...": the command on the keyword's line.
        if w.then_keyword_loc
          inline = true
          whens << { "n" => n, "body" => inline_body(w.statements) }
        else
          whens << { "n" => n, "body" => stmts(w.statements, ind + 2, when_span(w, cs)) }
        end
      end
      e = cs.else_clause
      els = nil
      if e
        body = e.statements
        same_line = body && line_of(coff(body.location.start_offset)) == line_of(coff(e.location.start_offset))
        els = same_line ? inline_body(body) : stmts(body, ind + 2, else_span(e, cs))
        inline ||= same_line
      end
      { "t" => "choose", "var" => asg.name.to_s, "text" => v_str(a[0]), "labels" => a[1..].map { |x| v_str(x) },
        "whens" => whens, "else" => els, "inline" => inline }
    end

    def inline_body(node)
      list = node.is_a?(Prism::StatementsNode) ? node.body : []
      return [] if list.empty?
      return [{ "t" => "ruby", "code" => "?" }] unless list.size == 1

      simple = list[0].is_a?(Prism::CallNode) && list[0].receiver.nil? && list[0].block.nil? ? simple_model(list[0]) || call_model(list[0]) : nil
      [simple || { "t" => "ruby", "code" => "?" }]
    end

    # A when's own lines: from its keyword's line to before the next one.
    def when_span(w, cs)
      i = cs.conditions.index(w)
      nxt = cs.conditions[i + 1] || cs.else_clause
      stop = nxt ? nxt.location.start_offset : cs.end_keyword_loc.start_offset
      Span.new(Loc.new(w.location.start_offset, stop))
    end

    def else_span(e, cs) = Span.new(Loc.new(e.location.start_offset, cs.end_keyword_loc.start_offset))

    # ---- adding -------------------------------------------------------------

    # A new object after the last one of its kind (one-line things after it,
    # things with a block a blank line below), or at the end.
    def insert(text, m)
      es = EventScript.new(text)
      same = es.objects.select { |o| o[:kind] == m["kind"] }.last
      src = self.class.gen(m)
      if same
        sep = src.include?("\n") || same[:model]["body"] ? "\n\n" : "\n"
        text[0...same[:to]] + sep + src + text[same[:to]..]
      else
        body = text.sub(/\n*\z/, "")
        "#{body}#{body.empty? ? '' : "\n\n"}#{src}\n"
      end
    end
  end
end
