# frozen_string_literal: true

# Ruby boxes one small change away from a block: the forms that mean the
# same as a block's but are written another way. One list, used twice:
#
#   - the event screen shows a hint beside such a box (NearMiss.hint);
#     it only tells, the author rewrites (or not)
#   - the guide (apps/rd_engine/doc/events.md, section 5) has one table row
#     per entry, its example and the form it becomes; rake rpg_editor
#     checks that the table and this list are the same, that each
#     example's hint is that form and that the form is a block
#
# A rule rewrites the box's text line by line; the hint is given only
# when the rewritten text reads as blocks with no Ruby box left, so a rule
# may be loose: a rewrite that does not read as a block shows nothing.
require_relative "event_script"

module RpgEditor
  module NearMiss
    WORD_CALLS = %w[set clear give take gold join leave inn shop wait shake se bgm say].freeze
    INVERT = { "==" => "!=", "!=" => "==", ">=" => "<", "<=" => ">", ">" => "<=", "<" => ">=" }.freeze

    # [id, example, block form, why (Japanese, for the guide and the hint), rule]
    RULES = [
      ["party_value", "if party[:seri]", "if party.include?(:seri)",
       "値の真偽 (`party[:id]` は、いなければ nil)",
       ->(l) { l.gsub(/party\[:(\w+)\](?![.\w\[])/) { "party.include?(:#{Regexp.last_match(1)})" } }],
      ["eq_true", "if flags[:asked] == true", "if flags[:asked]", "`== true` を付けない",
       ->(l) { l.gsub(/((?:flags|me\.self)\[:\w+\]) == true\b/, '\1') }],
      ["not_compare", "if !(money > 3)", "if money <= 3", "比べる形に `!` を付けず、比べ方を変える",
       lambda do |l|
         l.gsub(/!\(([^()]+?) (==|!=|>=|<=|>|<) (-?\d+)\)/) do
           "#{Regexp.last_match(1)} #{INVERT[Regexp.last_match(2)]} #{Regexp.last_match(3)}"
         end
       end],
      ["var_add", "vars[:coins] = vars[:coins] + 1", "vars[:coins] += 1", "足す・引くは `+=` `-=` で",
       lambda do |l|
         l.sub(/\A(\s*)vars\[:(\w+)\] = vars\[:(\w+)\] ([+-]) (\d+)\s*\z/) do
           m = Regexp.last_match
           m[2] == m[3] ? "#{m[1]}vars[:#{m[2]}] #{m[4]}= #{m[5]}" : m[0]
         end
       end],
      ["paren_word", "gold(50)", "gold 50", "命令は括弧なし (メソッドを呼ぶときは括弧があってもよい)",
       ->(l) { l.sub(/\A(\s*)(#{WORD_CALLS.join('|')})\((.+)\)\s*\z/) { "#{Regexp.last_match(1)}#{Regexp.last_match(2)} #{Regexp.last_match(3)}" } }],
      ["single_quote", "say 'やあ'", "say \"やあ\"", "文字列は `\"` で",
       ->(l) { l.gsub(/'([^'"\\#]*)'/) { "\"#{Regexp.last_match(1)}\"" } }],
      ["arrive_false", "warp :village, :plaza, arrive: false", "warp :village, :plaza", "`arrive:` は `true` のときだけ書く",
       ->(l) { l.sub(/\A(\s*warp .*), arrive: false\s*\z/, '\1') }],
      ["boss_false", "battle :akarikui, boss: false", "battle :akarikui", "`boss:` も同じ",
       ->(l) { l.gsub(/(battle[ (][^\n]*?), boss: false/, '\1') }],
      ["flag_one", "flags[:asked] = 1", "flags[:asked] = true", "フラグは `true`/`false`",
       ->(l) { l.sub(/\A(\s*flags\[:\w+\]) = 1\s*\z/, '\1 = true') }]
    ].freeze

    module_function

    def rules = RULES.map { |id, ex, to, why, _| { id: id, example: ex, block: to, why: why } }

    # The box's text rewritten so that it reads as blocks, or nil. methods:
    # common.rb's methods (a box that calls one may become a call block).
    def hint(code, methods: {})
      lines = code.to_s.split("\n", -1)
      used = []
      out = lines.map do |l|
        RULES.reduce(l) do |s, (id, _, _, _, rule)|
          n = rule.call(s)
          used << id if n != s
          n
        end
      end
      return nil if used.empty?

      to = out.join("\n")
      return nil unless blocks?(to, methods)

      { to: to, lines: out.each_index.reject { |i| out[i] == lines[i] }.map { |i| out[i].strip }, rules: used.uniq }
    end

    # The text as the body of an event: every statement a block.
    def blocks?(code, methods = {})
      body = code.split("\n", -1).map { |l| l.empty? ? l : "  #{l}" }.join("\n")
      es = EventScript.new("arrive do\n#{body}\nend\n", methods: methods)
      m = es.objects.size == 1 ? es.objects[0][:model] : nil
      return false unless m && m["kind"] == "arrive"

      walk = lambda do |list|
        Array(list).all? do |b|
          b["t"] != "ruby" && walk.call(b["then"]) && walk.call(b["else"]) &&
            Array(b["elifs"]).all? { |e| walk.call(e["body"]) } && Array(b["whens"]).all? { |w| walk.call(w["body"]) }
        end
      end
      walk.call(m["body"])
    rescue EventScript::Invalid
      false
    end
  end
end
