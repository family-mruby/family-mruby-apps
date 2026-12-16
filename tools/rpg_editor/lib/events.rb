# frozen_string_literal: true

# The event screen's side of the server: a map's events file read as
# objects and blocks (EventScript), and written back with only the objects
# the screen changed rewritten.
#
# A save is refused (nothing written) when the text would not read back as
# what the screen sent, when a name would point at nothing (Refs, the same
# reading as the database's), when a map, look or tune it names is not the
# game's, or when the game's engine cannot read the file (check_engine.rb on
# a scratch copy, as the database does).
#
# scenario/events/common.rb opens the same way under the name "common": its
# methods (def, every event can call them) as things, and what else is at
# its top as Ruby. It need not be there yet: a save makes it. A call of one
# of its methods (in any events file, common.rb too) with plain values is a
# "call" block; which methods there are is read from common.rb as it is on
# disk (for common.rb itself, from the text being read or saved).
#
# Lines of text are measured as the game's message window measures them
# (engine/window.rb: its width, margins, lines and font, read from the
# file), so the screen can say which would wrap or push a line out.
require "json"
require "digest"
require "fileutils"
require "open3"
require "prism"
require "tmpdir"
require_relative "event_script"
require_relative "refs"
require_relative "places"
require_relative "near_miss"

module RpgEditor
  class Events
    # Glyph widths of the firmware's Japanese fonts by size: [full, half]
    # (FmrbGfx::FONT_METRICS in Family mruby; half-width kana are full in
    # these sizes but :ja 8). The window's font and size come from the engine.
    JA_FONTS = { 8 => [8, 4], 10 => [10, 5], 12 => [12, 6], 16 => [16, 8] }.freeze
    COMMON = "common"

    def initialize(project)
      @p = project
    end

    def app = @p.app
    def path(map) = @p.events_path(map)
    def text(map) = File.exist?(path(map)) ? File.read(path(map), encoding: Encoding::UTF_8) : ""

    def read(map)
      check_name(map)
      t = text(map)
      es = script(t, map)
      { map: map, version: version(t), objects: es.objects.map { |o| o.except(:from, :to, :at) },
        names: names(map), window: window, unwritten: unwritten, hints: hints(es, methods_for(map, t)) }
    end

    # The Ruby boxes one small change away from blocks (NearMiss): {code =>
    # {to, lines, rules}}. Told on the screen beside the box, never written.
    def hints(es, meths)
      out = {}
      es.objects.each do |o|
        each_block(o[:model]) do |b|
          next unless b["t"] == "ruby" && !out.key?(b["code"])

          h = NearMiss.hint(b["code"], methods: meths)
          out[b["code"]] = h if h
        end
      end
      out
    end

    # body: { version, changes: [{index (nil: new), model (nil: drop)}] }
    def save(map, body)
      check_name(map)
      @p.lock.synchronize do
        t = text(map)
        if body["version"] != version(t)
          raise Project::Refused.new("events/#{map}.rb was changed on disk since it was opened; open it again", 409)
        end

        changes = Array(body["changes"])
        es = script(t, map)
        begin
          new_text = es.write(changes)
        rescue ArgumentError => e
          raise Project::Refused, "nothing was written: #{e.message}"
        end
        check(map, new_text, changes)
        written = new_text != t || body["force"] ? @p.write_files({ path(map) => new_text }) : nil
        out = text(map)
        { written: written ? [@p.rel(path(map))] : [], backup: written && @p.rel(written), version: version(out),
          warnings: warnings(EventScript.new(out)), checks: map == COMMON ? [] : Places.new(@p).check(map)[:warnings] }
      end
    end

    # The checks of a save (raises Project::Refused), for a text another
    # screen is about to write.
    def verify(map, new_text, changes) = check(map, new_text, changes)

    # The lines of every say / ask / choose that the window would break or
    # push out: [{index, text, why}].
    def warnings(es)
      w = window
      out = []
      es.objects.each do |o|
        each_text(o[:model]) do |s|
          why = overflow(s, w)
          out << { index: o[:index], label: o[:label], text: s, why: why } if why
        end
      end
      out
    end

    # Why text would not show as written: a line wider than the window (it
    # wraps there), or more lines than the window holds (the first scroll
    # off). nil when it fits.
    def overflow(s, w = window)
      lines = s.split("\n", -1)
      wide = lines.find { |l| text_width(l, w) > w[:text_w] }
      return "#{text_width(wide, w)} px > #{w[:text_w]} px: 「#{wide}」" if wide
      return "#{lines.size} lines > #{w[:lines]}" if lines.size > w[:lines]

      nil
    end

    def text_width(s, w)
      s.each_char.sum do |c|
        if c.ord < 0x80 then w[:half]
        elsif c.ord.between?(0xFF61, 0xFF9F) then w[:kana]
        else w[:full]
        end
      end
    end

    # The message window, from engine/window.rb: W, TEXT_X (TEXT_W is
    # W - TEXT_X * 2), LINES, and the font of its set_font call.
    def window
      src = File.read(File.join(@p.engine_dir, "window.rb"), encoding: Encoding::UTF_8)
      res = Prism.parse(src)
      consts = {}
      font = nil
      stack = [res.value]
      while (n = stack.pop)
        if n.is_a?(Prism::ConstantWriteNode) && n.value.is_a?(Prism::IntegerNode)
          consts[n.name.to_s] = n.value.value
        elsif n.is_a?(Prism::CallNode) && n.name == :set_font && font.nil?
          a = n.arguments&.arguments || []
          font = [a[0].unescaped, a[1].value] if a[0].is_a?(Prism::SymbolNode) && a[1].is_a?(Prism::IntegerNode)
        end
        stack.concat(n.compact_child_nodes)
      end
      w, x, lines = consts.values_at("W", "TEXT_X", "LINES")
      raise Project::Refused, "engine/window.rb: no W, TEXT_X or LINES" unless w && x && lines
      raise Project::Refused, "engine/window.rb: the font #{font.inspect} is not known" unless font && font[0] == "ja" && JA_FONTS[font[1]]

      full, half = JA_FONTS[font[1]]
      { text_w: w - x * 2, lines: lines, full: full, half: half, kana: font[1] == 8 ? half : full,
        font: "#{font[0]} #{font[1]}" }
    end

    # The Symbol keys of a Hash constant of an engine file (the sound
    # effects, the voices, the balloons), read with Prism.
    def engine_keys(file, const)
      res = Prism.parse(File.read(File.join(@p.engine_dir, file), encoding: Encoding::UTF_8))
      stack = [res.value]
      while (n = stack.pop)
        if n.is_a?(Prism::ConstantWriteNode) && n.name.to_s == const && n.value.is_a?(Prism::HashNode)
          return n.value.elements.filter_map { |e| e.key.is_a?(Prism::SymbolNode) ? e.key.unescaped : nil }
        end

        stack.concat(n.compact_child_nodes)
      end
      []
    end

    # The methods a "call" block may call while map's text t is read.
    def methods_for(map, t)
      EventScript.methods_of(map == COMMON ? t : text(COMMON))
    end

    private

    # A map of the game, or common (common.rb).
    def check_name(map)
      @p.check_map_name(map) unless map == COMMON
    end

    def script(t, map)
      EventScript.new(t, methods: methods_for(map, t))
    rescue EventScript::Invalid => e
      raise Project::Refused, "events/#{map}.rb: #{e.message}"
    end

    # What the screen offers to pick from.
    def names(map)
      db = @p.db
      data = db.texts.transform_values { |s| JSON.parse(s) }
      refs = Refs.new(app, data: data, events: db.events_texts)
      g = data["game.json"]
      flags = []
      vars = []
      selfs = []
      db.events_texts.each_value do |s|
        EventScript.new(s).objects.each do |o|
          m = o[:model]
          flags << m["gone"] if m["gone"]
          flags << m["appear"] if m["appear"]
          each_block(m) do |b|
            flags << b["name"] if %w[set clear flagset].include?(b["t"])
            vars << b["name"] if %w[var number].include?(b["t"])
            selfs << b["name"] if b["t"] == "selfset"
            (Array(b["cond"]) + Array(b["elifs"]).flat_map { |e| Array(e["cond"]) }).each do |c|
              flags << c["name"] if c["c"] == "flag"
              vars << c["name"] if c["c"] == "var"
              selfs << c["name"] if c["c"] == "self"
            end
          end
        end
      rescue EventScript::Invalid
        next
      end
      people = EventsText.new(text(map), path(map)).objects.select { |o| o[:kind] == "person" }.map { |o| o[:label] }
      { items: refs.names("item"), monsters: data["monsters.json"]["monsters"].map { |m| [m["id"], m["name"]] },
        members: data["members.json"]["members"].map { |m| [m["id"], m["name"]] },
        maps: g["maps"], looks: g["looks"], tunes: tunes, flags: flags.uniq.sort, people: people,
        vars: vars.uniq.sort, selfs: selfs.uniq.sort, spells: refs.names("spell"),
        member_stats: EventScript::MEMBER_STATS, member_states: EventScript::MEMBER_STATES, stats: EventScript::STATS,
        sounds: engine_keys("sound.rb", "SE"), balloons: engine_keys("effects.rb", "BALLOONS"),
        voices: engine_keys("sound.rb", "VOICES"), methods: method_list(map) }
    end

    # common.rb's methods a "call" block offers: [{name, least, most, params}]
    # (for common.rb itself, as the file is on disk).
    def method_list(_map)
      t = text(COMMON)
      res = Prism.parse(t)
      params = {}
      if res.success?
        (res.value.statements&.body || []).each do |n|
          next unless n.is_a?(Prism::DefNode) && n.receiver.nil?

          params[n.name.to_s] = n.parameters ? n.parameters.slice : ""
        end
      end
      EventScript.methods_of(t).map { |name, (least, most)| { name: name, least: least, most: most, params: params[name].to_s } }
    end

    # The flags, vars and me.self names read somewhere but written nowhere
    # (told, not refused): [{kind, name, reads: [[file, line]]}].
    def unwritten
      db = @p.db
      Refs.new(app, data: db.texts.transform_values { |s| JSON.parse(s) }, events: db.events_texts)
          .unwritten.map { |r| { kind: r.kind, name: r.name, reads: r.reads } }
    end

    def tunes = Dir[File.join(app, "scenario", "sounds", "*.fmsq")].map { |f| File.basename(f, ".fmsq") }.sort

    def check(map, new_text, changes)
      meths = methods_for(map, new_text)
      es = begin
        EventScript.new(new_text, methods: meths)
      rescue EventScript::Invalid => e
        raise Project::Refused, "nothing was written: the text would not read: #{e.message}"
      end
      sent = changes.filter_map { |c| c["model"] }
      back = es.objects.map { |o| o[:model] }
      sent.each do |m|
        each_block(m) do |b|
          next unless b["t"] == "call"

          bad = call_problems("#{m['kind']} #{m['id'] || m['name']}".strip, b, meths)
          raise Project::Refused, "nothing was written:\n#{bad.join("\n")}" unless bad.empty?
        end
      end
      # say NAME (say_arg) says a parameter of the def it is in.
      sent.each do |m|
        own = m["kind"] == "def" ? EventScript.params_of(m["params"]) : []
        each_block(m) do |b|
          next unless b["t"] == "say_arg" && !own.include?(b["name"])

          raise Project::Refused, "nothing was written: say #{b['name']} in #{m['kind']} #{m['name'] || m['id']}: " \
                                  "#{m['kind'] == 'def' ? 'not one of its parameters' : 'only a method of common.rb says its parameter'}"
        end
      end
      lost = sent.reject { |m| back.include?(normal(m, meths)) }
      unless lost.empty?
        raise Project::Refused, "nothing was written: #{lost.size} object(s) would not read back as sent " \
                                "(#{lost.map { |m| m['kind'] }.join(', ')})"
      end

      problems = []
      g = @p.game
      es.objects.each do |o|
        m = o[:model]
        where = "#{o[:call] || m['kind']} #{o[:label]}"
        case m["kind"]
        when "person"
          problems << "#{where}: no look #{m['look']}" unless g["looks"].include?(m["look"])
          if m["voice"] && !(engine_keys("sound.rb", "VOICES") + ["none"]).include?(m["voice"])
            problems << "#{where}: no voice #{m['voice']}"
          end
        when "outside" then problems << "#{where}: no map #{m['map']}" unless g["maps"].include?(m["map"])
        when "music" then problems << "#{where}: no tune scenario/sounds/#{m['name']}.fmsq" unless tunes.include?(m["name"])
        end
        %w[dir].each { |f| problems << "#{where}: no direction #{m[f]}" if m[f] && !EventScript::DIRS.include?(m[f]) }
        sounds = engine_keys("sound.rb", "SE")
        balloons = engine_keys("effects.rb", "BALLOONS")
        each_block(m) do |b|
          case b["t"]
          when "warp"
            problems << "#{where}: warp to no map #{b['map']}" unless g["maps"].include?(b["map"])
            problems << "#{where}: warp: no direction #{b['dir']}" if b["dir"] && !EventScript::DIRS.include?(b["dir"])
          when "se" then problems << "#{where}: no sound effect #{b['name']}" unless sounds.include?(b["name"])
          when "bgm" then problems << "#{where}: no tune scenario/sounds/#{b['name']}.fmsq" if b["name"] && !tunes.include?(b["name"])
          when "balloon" then problems << "#{where}: no balloon #{b['kind']}" unless balloons.include?(b["kind"])
          when "call" then problems.concat(call_problems(where, b, meths))
          when "move", "turn"
            (b["dirs"] || [b["dir"]]).each do |d|
              problems << "#{where}: #{b['t']}: no direction #{d}" unless EventScript::DIRS.include?(d)
            end
          end
        end
      end
      db = @p.db
      evs = db.events_texts.merge(map => new_text)
      refs = Refs.new(app, data: db.texts.transform_values { |s| JSON.parse(s) }, events: evs)
      file = refs.events_file(map)
      refs.dangling.select { |u| u.file == file }.each { |u| problems << "line #{u.line}: #{u.where}: no #{u.kind} #{u.name}" }
      refs.dynamic.select { |u| u.file == file }.each { |u| problems << "line #{u.line}: #{u.where}: a name made at run time" }
      problems.concat(Places.new(@p, events: { map => new_text }).check(map)[:errors]) unless map == COMMON
      raise Project::Refused, "nothing was written:\n#{problems.uniq.join("\n")}" unless problems.empty?

      engine_check(map, new_text)
    end

    # A call block's method must be one of common.rb's, given as many
    # values as its def takes.
    def call_problems(where, b, meths)
      lim = meths[b["name"].to_s]
      return ["#{where}: common.rb has no method #{b['name']}"] unless lim

      n = Array(b["args"]).size
      return [] if n >= lim[0] && (lim[1].nil? || n <= lim[1])

      want = lim[1].nil? ? "#{lim[0]} or more" : lim[0] == lim[1] ? lim[0].to_s : "#{lim[0]} to #{lim[1]}"
      ["#{where}: #{b['name']} takes #{want} value(s), not #{n}"]
    end

    # The model as the reader gives it back (a "ruby" block that is a plain
    # command comes back as that command).
    def normal(m, meths = {})
      JSON.parse(JSON.generate(EventScript.new(EventScript.gen(m), methods: meths).objects.first[:model]))
    rescue EventScript::Invalid, ArgumentError, NoMethodError
      m
    end

    def each_block(m, &blk)
      walk = lambda do |list|
        Array(list).each do |b|
          blk.call(b)
          walk.call(b["then"])
          walk.call(b["else"])
          Array(b["elifs"]).each { |e| walk.call(e["body"]) }
          Array(b["whens"]).each { |w| walk.call(w["body"]) }
        end
      end
      walk.call(m["body"])
    end

    def each_text(m, &blk)
      each_block(m) do |b|
        blk.call(b["text"]) if %w[say choose number].include?(b["t"])
        conds = Array(b["cond"]) + Array(b["elifs"]).flat_map { |e| Array(e["cond"]) }
        conds.each { |c| blk.call(c["text"]) if %w[ask pick].include?(c["c"]) }
      end
    end

    # The game's engine reads the file as the board does (RdMapDsl), with the
    # scenario's looks, maps and tunes (a copy of scenario/, this file in it).
    def engine_check(map, new_text)
      Dir.mktmpdir("rpg_editor_ev") do |tmp|
        dir = File.join(tmp, "scenario")
        FileUtils.mkdir_p(File.join(dir, "events"))
        Dir[File.join(app, "scenario", "*.json")].each { |f| FileUtils.cp(f, dir) }
        Dir[File.join(app, "scenario", "events", "*.rb")].each { |f| FileUtils.cp(f, File.join(dir, "events")) }
        File.write(File.join(dir, "events", "#{map}.rb"), new_text)
        args = map == COMMON ? [] : [map]
        out, st = Open3.capture2e(@p.ruby, File.join(__dir__, "check_engine.rb"), @p.engine_dir, dir, *args)
        raise Project::Refused, "nothing was written: #{out.strip}" unless st.success?
      end
    end

    def version(t) = Digest::SHA256.hexdigest(t)[0, 16]
  end
end
