# frozen_string_literal: true

# The database screen's side of the server: the game's tables
# (scenario/items.json, monsters.json, spells.json, members.json) read and
# written back through JsonText (what was not changed keeps its bytes), the
# names in them followed with Refs, and a rename carried to every place
# that names the thing.
#
# A save is refused (nothing written) when a row is malformed, when a name
# would point at nothing (a row still used was dropped), or when the game's
# engine cannot read the result (check_engine.rb on a scratch copy).
require "json"
require "digest"
require "fileutils"
require "open3"
require "tmpdir"
require_relative "json_text"
require_relative "refs"

module RpgEditor
  class Database
    TABLES = { "items" => "item", "monsters" => "monster", "spells" => "spell", "members" => "member" }.freeze
    STATS = %w[hp mp power armor speed].freeze
    ITEM_KINDS = %w[tool key weapon armor shield helmet].freeze
    WORN = %w[weapon armor shield helmet].freeze
    SPELL_KINDS = %w[hurt heal sleep cure poison exit home].freeze
    ID = /\A[a-z_][a-z0-9_]*\z/
    # Item and spell names go into the events as "..." strings.
    NAME = /\A[^"\\#\s\p{Cntrl}](?:[^"\\#\p{Cntrl}]*[^"\\#\s\p{Cntrl}])?\z/

    # What the engine reads, by table: the fields the screen shows (kinds:
    # only for those kinds; opt: may be left out; default: what leaving it
    # out means). Fields not listed are kept as they are.
    FIELDS = {
      "items" => [
        { key: "name", type: "name" },
        { key: "kind", type: "enum", values: ITEM_KINDS },
        { key: "price", type: "int", opt: true, not_kinds: ["key"] },
        { key: "heal", type: "int", opt: true, kinds: ["tool"] },
        { key: "cure", type: "enum", values: ["poison"], opt: true, kinds: ["tool"] },
        { key: "power", type: "int", opt: true, kinds: ["weapon"] },
        { key: "armor", type: "int", opt: true, kinds: %w[armor shield helmet] },
        { key: "who", type: "members", opt: true, kinds: WORN }
      ],
      "monsters" => [
        { key: "id", type: "id" },
        { key: "name", type: "text" },
        { key: "pic", type: "pic" },
        { key: "big", type: "bool", opt: true, default: false },
        *%w[hp power armor speed exp gold].map { |k| { key: k, type: "int" } },
        { key: "acts", type: "int", opt: true, default: 1 },
        { key: "skills", type: "skills", opt: true }
      ],
      "spells" => [
        { key: "name", type: "name" },
        { key: "who", type: "member", opt: true },
        { key: "level", type: "int", opt: true, needs: "who" },
        { key: "mp", type: "int", opt: true, needs: "who" },
        { key: "kind", type: "enum", values: SPELL_KINDS },
        { key: "all", type: "bool", opt: true, default: false },
        { key: "range", type: "range", opt: true, kinds: %w[hurt heal] },
        { key: "chance", type: "int", opt: true, kinds: %w[sleep poison] },
        { key: "field", type: "bool", opt: true, default: false },
        { key: "battle", type: "bool", opt: true, default: true },
        { key: "line", type: "text", opt: true }
      ],
      "members" => [
        { key: "id", type: "id" },
        { key: "name", type: "text" },
        { key: "look", type: "look" },
        *STATS.map { |k| { key: k, type: "int" } },
        { key: "equip", type: "equip" },
        { key: "grow", type: "grow" }
      ]
    }.freeze

    def initialize(project)
      @p = project
    end

    def app = @p.app
    def path(file) = File.join(app, "scenario", file)
    def file_of(table) = "#{table}.json"
    def read_text(file) = File.read(path(file), encoding: Encoding::UTF_8)

    # The tables, game.json, and the battle balance's expectations (they
    # name members and items too) when the game has them.
    def texts
      files = TABLES.keys.map { |t| file_of(t) } + ["game.json"]
      files << Refs::BALANCE if File.exist?(path(Refs::BALANCE))
      files.to_h { |f| [f, read_text(f)] }
    end

    def events_texts
      Dir[File.join(app, "scenario", "events", "*.rb")].sort.to_h do |p|
        [File.basename(p, ".rb"), File.read(p, encoding: Encoding::UTF_8)]
      end
    end

    # The tables, what the screen needs to edit them, and how often each
    # name is used.
    def read
      t = texts
      data = t.transform_values { |s| JsonText.new(s).data }
      refs = Refs.new(app, data: data, events: events_texts)
      counts = Hash.new(0)
      refs.uses.each { |u| counts["#{u.kind}\0#{u.name}"] += 1 if u.how == :ref }
      tables = TABLES.to_h do |table, kind|
        key = Refs::KINDS[kind][2]
        rows = data[file_of(table)][table]
        [table, { kind: kind, key: key, file: "scenario/#{file_of(table)}", fields: FIELDS[table], rows: rows,
                  used: rows.map { |r| counts["#{kind}\0#{r[key]}"] } }]
      end
      game = data["game.json"]
      { version: version(t), tables: tables, levels: data["members.json"]["levels"],
        looks: game["looks"], pics: pics, item_kinds: ITEM_KINDS, spell_kinds: SPELL_KINDS }
    rescue JsonText::Invalid => e
      raise Project::Refused, e.message
    end

    def pics = Dir[File.join(app, "art", "monsters", "*.png")].map { |f| File.basename(f, ".png") }.sort

    def pic_png(name)
      raise Project::Refused.new("no picture #{name}", 404) unless pics.include?(name)

      File.binread(File.join(app, "art", "monsters", "#{name}.png"))
    end

    # Every place a name is used (also the ones a rename leaves: mentions in
    # text, symbols spelt the same).
    def uses(kind, name)
      raise Project::Refused, "no kind #{kind}" unless Refs::KINDS.key?(kind)

      Refs.new(app).uses_of(kind, name).map { |u| use_h(u) }
    end

    # body: { version, items: [{orig, row}], ..., levels } (only the tables
    # sent change).
    def save(body)
      @p.lock.synchronize do
        t = texts
        if body["version"] && body["version"] != version(t)
          raise Project::Refused.new("the tables were changed on disk since they were opened; open them again", 409)
        end

        docs = t.to_h { |f, s| [f, JsonText.new(s)] }
        data = docs.transform_values(&:data)
        ids = {}
        TABLES.each_key do |table|
          next unless body.key?(table)

          list = Array(body[table])
          rows = list.map { |e| e.is_a?(Hash) && e["row"].is_a?(Hash) ? e["row"] : raise(ArgumentError, "#{table}: each entry is {orig, row}") }
          orig = list.map { |e| e["orig"].nil? ? nil : Integer(e["orig"]) }
          n = data[file_of(table)][table].size
          if orig.compact.uniq.size != orig.compact.size || orig.compact.any? { |o| !o.between?(0, n - 1) }
            raise ArgumentError, "#{table}: orig indexes are wrong"
          end

          data[file_of(table)][table] = rows
          ids[file_of(table)] = { [table] => orig }
        end
        data["members.json"]["levels"] = body["levels"] if body.key?("levels")

        problems = check(data)
        raise Project::Refused, "nothing was written:\n#{problems.join("\n")}" unless problems.empty?

        files = {}
        docs.each do |f, doc|
          next if f == "game.json" || f == Refs::BALANCE

          s = doc.write(data[f], ids[f] || {})
          files[path(f)] = s if s != t[f] || body["force"]
        end
        engine_check(files)
        backup = @p.write_files(files)
        gfx = files.key?(path("monsters.json")) && pictures_changed(JSON.parse(t["monsters.json"]), data["monsters.json"])
        { written: files.keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), version: version(texts),
          gfx: gfx }
      end
    rescue JsonText::Invalid => e
      raise Project::Refused, e.message
    end

    # What renaming kind's from to to would change, without changing it:
    # { edits: [{file, line, before, after, where}], left: [uses not
    # changed], notes: [...], version }
    def rename_plan(kind, from, to)
      plan = plan_rename(kind, from.to_s, to.to_s)
      { kind: kind, from: from, to: to, edits: plan[:edits], left: plan[:left], notes: plan[:notes],
        version: plan[:version] }
    end

    def rename(kind, from, to, version)
      @p.lock.synchronize do
        plan = plan_rename(kind, from.to_s, to.to_s)
        if version != plan[:version]
          raise Project::Refused.new("the files were changed on disk since the list was made; make it again", 409)
        end

        engine_check(plan[:files])
        backup = @p.write_files(plan[:files])
        { written: plan[:files].keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), edits: plan[:edits].size }
      end
    end

    # Problems with tables (data: {file => parsed}), as lines.
    def check(data)
      out = []
      game = data["game.json"]
      @check_items = Array(data["items.json"]["items"]).select { |r| r.is_a?(Hash) }.to_h { |r| [r["name"], r] }
      TABLES.each do |table, kind|
        key = Refs::KINDS[kind][2]
        rows = data[file_of(table)][table]
        next out << "#{table}: not a list" unless rows.is_a?(Array)

        seen = {}
        rows.each_with_index do |r, i|
          label = "#{table}[#{i}] #{r.is_a?(Hash) ? r[key].inspect : ''}"
          next out << "#{label}: not an object" unless r.is_a?(Hash)

          name = r[key]
          pattern = key == "id" ? ID : NAME
          out << "#{label}: #{key} must be #{key == 'id' ? 'a-z, 0-9 and _' : 'some text without " \\ # or control characters'}" unless name.is_a?(String) && name.match?(pattern)
          out << "#{label}: the #{key} is used twice" if seen[name]
          seen[name] = true
          out.concat(check_row(table, r, game).map { |m| "#{label}: #{m}" })
        end
      end
      lv = data["members.json"]["levels"]
      unless lv.is_a?(Array) && !lv.empty? && lv.all? { |x| x.is_a?(Integer) } && lv[0].zero? && lv.each_cons(2).all? { |a, b| a < b }
        out << "levels: a list of growing numbers starting at 0"
      end
      refs = Refs.new(app, data: data, events: events_texts)
      refs.dangling.each { |u| out << "#{u.file}:#{u.line}: #{u.where}: no #{u.kind} #{u.name.inspect}" }
      out
    end

    private

    def check_row(table, r, game)
      out = []
      kind = r["kind"]
      FIELDS[table].each do |f|
        k = f[:key]
        v = r[k]
        applies = (!f[:kinds] || f[:kinds].include?(kind)) && (!f[:not_kinds] || !f[:not_kinds].include?(kind)) &&
                  (!f[:needs] || r.key?(f[:needs]))
        if v.nil?
          out << "#{k} is missing" if !f[:opt] || (f[:needs] && applies)
          next
        end
        ok = case f[:type]
             when "int" then v.is_a?(Integer) && v >= 0
             when "text", "name", "id" then v.is_a?(String)
             when "enum" then f[:values].include?(v)
             when "bool" then v == true || v == false
             when "members" then v.is_a?(Array) && v.all? { |x| x.is_a?(String) }
             when "member" then v.is_a?(String)
             when "range" then v.is_a?(Array) && v.size == 2 && v.all? { |x| x.is_a?(Integer) && x >= 0 } && v[0] <= v[1]
             when "skills" then v.is_a?(Array) && v.all? { |s| s.is_a?(Array) && s.size == 2 && s[0].is_a?(String) && s[1].is_a?(Integer) && s[1].between?(0, 100) }
             when "pic" then v.is_a?(String) && pics.include?(v)
             when "look" then Array(game["looks"]).include?(v)
             when "equip" then v.is_a?(Array) && v.size == 4 && v.all? { |x| x.nil? || x.is_a?(String) }
             when "grow" then v.is_a?(Hash) && STATS.all? { |s| (g = v[s]).is_a?(Array) && g.size == 2 && g.all? { |x| x.is_a?(Integer) && x >= 0 } && g[0] <= g[1] }
             else true
             end
        out << "#{k} #{v.inspect} is not #{what(f)}" unless ok
      end
      out.concat(check_equip(r)) if table == "members" && r["equip"].is_a?(Array)
      out << "range is needed by #{kind}" if table == "spells" && %w[hurt heal].include?(kind) && !r.key?("range")
      out << "chance is needed by #{kind}" if table == "spells" && %w[sleep poison].include?(kind) && !r.key?("chance")
      out
    end

    def check_equip(m)
      items = @check_items
      out = []
      m["equip"].each_with_index do |n, i|
        next unless n

        e = items[n]
        next unless e   # a name of no item: Refs says so

        out << "equip[#{i}] #{n} is a #{e['kind']}, not a #{WORN[i]}" unless e["kind"] == WORN[i]
      end
      out
    end

    def what(f)
      case f[:type]
      when "int" then "a whole number, 0 or more"
      when "enum" then "one of #{f[:values].join(', ')}"
      when "range" then "[least, most]"
      when "skills" then "[[spell, percent], ...]"
      when "pic" then "a picture in art/monsters"
      when "look" then "one of game.json's looks"
      when "equip" then "[weapon, armor, shield, helmet] (null for none)"
      when "grow" then "{hp, mp, power, armor, speed: [least, most]}"
      else f[:type]
      end
    end

    def plan_rename(kind, from, to)
      raise Project::Refused, "no kind #{kind}" unless Refs::KINDS.key?(kind)

      file, table, key = Refs::KINDS[kind]
      pattern = key == "id" ? ID : NAME
      raise Project::Refused, "#{to.inspect}: a #{key} must be #{key == 'id' ? 'a-z, 0-9 and _' : 'some text without " \\ # or control characters'}" unless to.match?(pattern)
      raise Project::Refused, "the new #{key} is the same" if from == to

      t = texts
      ev = events_texts
      docs = t.to_h { |f, s| [f, JsonText.new(s)] }
      data = docs.transform_values(&:data)
      rows = data[file][table]
      i = rows.index { |r| r[key] == from } or raise Project::Refused.new("no #{kind} #{from}", 404)
      raise Project::Refused, "#{to} is already a #{kind}" if rows.any? { |r| r[key] == to }

      refs = Refs.new(app, data: data, events: ev)
      dyn = refs.dynamic
      unless dyn.empty?
        raise Project::Refused, "a name made at run time cannot be followed:\n" +
                                dyn.map { |u| "#{u.file}:#{u.line}: #{u.where}" }.join("\n")
      end

      uses = refs.uses_of(kind, from)
      rows[i][key] = to
      changed_json = { file => true }
      ev_changes = Hash.new { |h, k| h[k] = [] }
      uses.select { |u| u.how == :ref }.each do |u|
        if u.path
          f = u.file.delete_prefix("scenario/")
          set_in(data[f], u.path, to)
          changed_json[f] = true
        else
          ev_changes[u.file] << u
        end
      end
      files = {}
      changed_json.each_key do |f|
        # The expectations are written whole, one place a line, as the
        # balance tab writes them (a renamed key keeps its place).
        files[path(f)] = f == Refs::BALANCE ? @p.balance.render(data[f]) : docs[f].write(data[f])
      end
      ev.each do |map, text|
        list = ev_changes["scenario/events/#{map}.rb"]
        next if list.empty?

        b = text.b
        list.sort_by { |u| -u.from }.each { |u| b[u.from...u.to] = to.b }
        files[File.join(app, "scenario", "events", "#{map}.rb")] = b.force_encoding(Encoding::UTF_8)
      end
      # The edits, line by line, as the screen lists them.
      edits = []
      files.each do |p, new_text|
        old = p.end_with?(".json") ? t[p.delete_prefix("#{path("")}")] : ev[File.basename(p, ".rb")]
        old_lines = old.split("\n", -1)
        new_lines = new_text.split("\n", -1)
        old_lines.each_index do |n|
          next if old_lines[n] == new_lines[n]

          edits << { file: @p.rel(p), line: n + 1, before: old_lines[n].strip, after: new_lines[n].to_s.strip,
                     where: where_on(uses, p, n + 1, kind) }
        end
      end
      notes = []
      case kind
      when "item"
        notes << "old saves keep the old name: on Continue, #{from} is gone from their bag and what is worn"
      when "member"
        notes << "old saves keep the old id: on Continue, #{from} is not in the party " \
                 "(if no one is left, the party is the one a new game starts with)"
      end
      left = uses.reject { |u| u.how == :ref }.map { |u| use_h(u) }
      unless left.empty?
        notes << "#{left.size} place(s) mention #{from} but are not changed (text, or a symbol spelt the same): see the list"
      end
      vtext = version(t.merge(ev.transform_keys { |m| "events/#{m}" }))
      { files: files, edits: edits, left: left, notes: notes, version: vtext }
    end

    def where_on(uses, path, line, kind)
      rel = @p.rel(path).sub(%r{\A.*?scenario/}, "scenario/")
      u = uses.find { |x| x.file == rel && x.line == line && x.how == :ref }
      u ? u.where : "the #{kind} itself"
    end

    # A value at path set to v; at a path ending in :key, the key renamed
    # to v where it stands.
    def set_in(data, path, v)
      if path.last == :key
        *head, old, _ = path
        h = head.reduce(data) { |d, k| d[k] }
        pairs = h.map { |k, x| [k == old ? v : k, x] }
        h.clear
        pairs.each { |k, x| h[k] = x }
        return
      end
      *head, last = path
      head.reduce(data) { |d, k| d[k] }[last] = v
    end

    def use_h(u)
      h = u.to_h
      h.delete(:from)
      h.delete(:to)
      h
    end

    public

    # The engine reads the tables (and game.json) as they would be written
    # (a copy).
    def engine_check(files)
      return if files.none? { |f, _| f.end_with?(".json") }

      Dir.mktmpdir("rpg_editor_db") do |tmp|
        dir = File.join(tmp, "scenario")
        FileUtils.mkdir_p(dir)
        Dir[File.join(app, "scenario", "*.json")].each { |f| FileUtils.cp(f, dir) }
        files.each { |f, s| File.write(File.join(dir, File.basename(f)), s) if f.end_with?(".json") }
        out, st = Open3.capture2e(@p.ruby, File.join(__dir__, "check_engine.rb"), File.join(app, "engine"), dir)
        raise Project::Refused, "nothing was written: #{out.strip}" unless st.success?
      end
    end

    private

    # The monsters' sheets (tools/bake_gfx.rb) follow their order, pic and big.
    def pictures_changed(old, new)
      a = old["monsters"].map { |m| [m["pic"], m["big"]] }
      b = new["monsters"].map { |m| [m["pic"], m["big"]] }
      a != b
    end

    def version(texts) = Digest::SHA256.hexdigest(texts.sort.flatten.join("\0"))[0, 16]
  end
end
