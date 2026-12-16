# frozen_string_literal: true

# One game (apps/<id>) opened in the editor. Its source files are the truth:
# scenario/game.json, scenario/src/<set>.tiles, scenario/src/maps/<map>.txt
# and scenario/events/<map>.rb are read and written as they are; the editor
# keeps no files of its own beside them. Before a file is written the
# engine's tools/make_maps.rb is run on a scratch copy with the new text in
# it (the same checks the bake makes); a file is written only if that
# passes, and the version it replaces is kept under .work/rpg_editor/.
#
# The engine and its baking tools are the app the game's app_requires names
# (apps/rd_engine, EngineDir); the game holds its story only.
require "json"
require "digest"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "events_text"
require_relative "tiles"
require_relative "database"
require_relative "events"
require_relative "balance"
require_relative "art"
require_relative "settings"
require_relative "places"
require_relative "rename"
require_relative "engine_dir"
require_relative "map_ops"
require_relative "music"

module RpgEditor
  class Project
    class Refused < StandardError
      attr_reader :status

      def initialize(msg, status = 422)
        super(msg)
        @status = status
      end
    end

    DIRS = %w[down up left right].freeze

    attr_reader :app, :id, :root, :lock, :engine_app

    def initialize(app_dir)
      @app = File.expand_path(app_dir)
      @id = File.basename(@app)
      raise Refused, "#{@app}: no scenario/game.json" unless File.file?(game_path)

      # The checkout the editor lives in (the game is apps/<id> of it, or a
      # directory being made elsewhere); .work/ there is git-ignored.
      @root = File.expand_path("../../..", __dir__)
      @engine_app = EngineDir.of(@app)
      raise Refused, "#{@id}: app_requires names no engine (an app with engine/ and tools/, as rd_engine)" unless @engine_app

      # How a map's source is read (RdMapText): the engine's tools' reader.
      require engine_tool("map_text.rb")
      @lock = Mutex.new
      @tiles = {}
    end

    def ruby = RbConfig.ruby
    def game_path = File.join(@app, "scenario", "game.json")
    def game = JSON.parse(File.read(game_path, encoding: Encoding::UTF_8))
    def map_path(name) = File.join(@app, "scenario", "src", "maps", "#{name}.txt")
    def events_path(name) = File.join(@app, "scenario", "events", "#{name}.rb")
    def work = File.join(@root, ".work", "rpg_editor")
    def engine_dir = File.join(@engine_app, "engine")
    def engine_tool(name) = File.join(@engine_app, "tools", name)

    def summary
      g = game
      maps = g["maps"].map do |m|
        t = RdMapText.read(map_path(m))
        { name: m, tiles: t.tiles, width: t.width, height: t.height }
      end
      { id: @id, app: rel(@app), engine: rel(@engine_app), title: g["title"], tilesets: g["tilesets"], maps: maps,
        start: g["start"] }
    end

    def db = @db ||= Database.new(self)
    def events = @events ||= Events.new(self)
    def balance = @balance ||= Balance.new(self)
    def art = @art ||= Art.new(self)
    def settings = @settings ||= Settings.new(self)
    def renamer = @renamer ||= Rename.new(self)
    def map_ops = @map_ops ||= MapOps.new(self)
    def music = @music ||= Music.new(self)

    # The events' own names a rename can take: the flags, vars and records
    # (me.self, "<map>:<line>:<name>") written or read somewhere, every
    # named place ("<map>:<name>") and common.rb's methods (uses: the calls).
    def names_read
      evs = db.events_texts
      recs = Refs.new(@app, data: {}, events: evs).records
      by = ->(k) { recs.select { |r| r.kind == k }.map { |r| { name: r.name, uses: r.writes.size + r.reads.size } } }
      pl = Places.new(self).places.flat_map { |m, list| list.map { |q| { name: "#{m}:#{q[:name]}" } } }
      calls = Hash.new(0)
      evs.each_value do |t|
        res = Prism.parse(t)
        next unless res.success?

        stack = [res.value]
        while (n = stack.pop)
          calls[n.name.to_s] += 1 if n.is_a?(Prism::CallNode) && n.receiver.nil?
          stack.concat(n.compact_child_nodes)
        end
      end
      meths = EventScript.methods_of(evs["common"].to_s).keys.map { |n| { name: n, uses: calls[n] } }
      { flag: by.call("flag"), var: by.call("var"), self: by.call("self"), place: pl, method: meths }
    end

    # --- tiles ----------------------------------------------------------------

    def make_maps_module
      stamp = mtime(engine_tool("make_maps.rb"))
      if @mm_stamp != stamp
        @mm = Tiles.load_make_maps(engine_tool("make_maps.rb"), @app)
        @mm_stamp = stamp
        @tiles.clear
      end
      @mm
    end

    def tiles(name)
      raise Refused.new("no tile set #{name}", 404) unless game["tilesets"].include?(name)

      mm = make_maps_module
      path = File.join(@app, "scenario", "src", "#{name}.tiles")
      stamp = mtime(path)
      cached = @tiles[name]
      return cached[1] if cached && cached[0] == stamp

      t = Tiles.new(@app, name, mm)
      @tiles[name] = [stamp, t]
      t
    rescue ToolAbort => e
      raise Refused, e.message
    end

    def tileset(name)
      t = tiles(name)
      { name: name, arts: t.art_list, palette: t.palette }
    end

    # --- maps -----------------------------------------------------------------

    def check_map_name(name)
      raise Refused.new("no map #{name}", 404) unless game["maps"].include?(name)
    end

    def read_map(name)
      check_map_name(name)
      text = File.read(map_path(name), encoding: Encoding::UTF_8)
      m = RdMapText.new(text, map_path(name))
      ev = EventsText.read(events_path(name))
      ev_text = ev.exist? ? File.read(events_path(name), encoding: Encoding::UTF_8) : ""
      m.to_h.merge(objects: ev.objects, version: version(text, ev_text))
    rescue RdMapText::Invalid => e
      raise Refused, e.message
    end

    def render(name, rows, border = nil)
      check_map_name(name)
      m = RdMapText.read(map_path(name))
      tiles(m.tiles).render(rows, border || m.border)
    rescue ToolAbort => e
      raise Refused, e.message
    end

    MAP_NAME = /\A[a-z][a-z0-9_]{0,23}\z/
    MAP_SIZE = (8..96)

    # A new map: data {name, tiles, width, height, fill, border}. Its text
    # (src/maps/<name>.txt: every square the fill, nothing beyond the edge
    # but the border) and game.json's "maps" with it at the end; the events
    # file is made by the events tab when something is put on it. Both are
    # baked on a scratch copy before anything is written.
    def new_map(data)
      name = data["name"].to_s
      set = data["tiles"].to_s
      w = Integer(data["width"])
      h = Integer(data["height"])
      fill = data["fill"].to_s
      border = data["border"].to_s
      raise Refused, "a map's name is a-z, 0-9 and _, starting with a letter (24 at most)" unless name.match?(MAP_NAME)
      raise Refused, "the map #{name} is there already" if game["maps"].include?(name) || File.exist?(map_path(name))
      raise Refused, "the size is #{MAP_SIZE.min} to #{MAP_SIZE.max} squares each way" unless MAP_SIZE.cover?(w) && MAP_SIZE.cover?(h)

      entries = tiles(set).set[:entries]
      [["fill", fill], ["border", border]].each do |what, c|
        raise Refused, "#{what}: one character of the tile set #{set}" unless c.size == 1 && entries[c]
      end
      raise Refused, "fill: #{fill} is drawn over another tile; pick a ground tile" if entries[fill].layer == "o"

      @lock.synchronize do
        g_text = File.read(game_path, encoding: Encoding::UTF_8)
        g = JSON.parse(g_text)
        text = "# #{name}: made in the RPG editor (#{w}x#{h})\ntiles #{set}\nborder #{border}\n---\n" +
               "#{fill * w}\n" * h + "---\n"
        files = { map_path(name) => text, game_path => JsonText.new(g_text).write(g.merge("maps" => g["maps"] + [name])) }
        check = scratch_bake(files)
        raise Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]

        backup = write_files(files)
        { written: files.keys.map { |f| rel(f) }, backup: backup && rel(backup), map: name }
      end
    rescue ArgumentError, TypeError
      raise Refused, "width and height are whole numbers"
    end

    # data: {rows:, regions:, exits:, edge:, places:, moves: [{line, x, y, to_x, to_y}], version:}
    # (regions: a String a row of . and 1 to 9, or nil for none; left out: kept)
    # Returns what was written. Nothing is written if the checks fail.
    def save_map(name, data)
      check_map_name(name)
      @lock.synchronize do
        text = File.read(map_path(name), encoding: Encoding::UTF_8)
        ev = EventsText.read(events_path(name))
        ev_text = ev.exist? ? File.read(events_path(name), encoding: Encoding::UTF_8) : ""
        if data["version"] && data["version"] != version(text, ev_text)
          raise Refused.new("#{name} was changed on disk since it was opened; open it again", 409)
        end

        m = RdMapText.new(text, map_path(name))
        m.rows = data["rows"] if data["rows"]
        m.regions = data["regions"] if data.key?("regions")
        if data.key?("exits") || data.key?("edge") || data.key?("places")
          m.set_commands(data.key?("exits") ? data["exits"] : m.exits.map(&:to_h),
                         data.key?("edge") ? data["edge"] : m.edge&.to_h, data["places"])
        end
        moves = Array(data["moves"])
        check_moves(moves, m)
        ev.move(moves) unless moves.empty?
        new_text = m.to_s
        new_ev = ev.exist? ? ev.to_s : nil
        files = {}
        files[map_path(name)] = new_text if new_text != text || data["force"]
        files[events_path(name)] = new_ev if new_ev && (new_ev != ev_text || data["force"])
        found = Places.new(self, maps: { name => new_text }, events: new_ev ? { name => new_ev } : {}).check(name)
        raise Refused, "nothing was written:\n#{found[:errors].join("\n")}" unless found[:errors].empty?

        check = scratch_bake(files)
        raise Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]

        backup = write_files(files)
        { written: files.keys.map { |f| rel(f) }, backup: backup && rel(backup), warnings: found[:warnings],
          version: version(File.read(map_path(name), encoding: Encoding::UTF_8),
                           ev.exist? ? File.read(events_path(name), encoding: Encoding::UTF_8) : "") }
      end
    rescue RdMapText::Invalid, ArgumentError => e
      raise Refused, e.message
    end

    # A thing often made, made at once on square (x, y) of map name as plain
    # lines that can be changed one by one later. body: {kind, x, y, version}
    # and by kind:
    #   door   to: {map, place | tx, ty, dir}: an exit there; door: true puts
    #          the tile set's door tile on the square too
    #   chest  item: or gold:: the tile set's chest tile and `chest at:`
    #   move   to: {map, place | tx, ty, dir}: a `step at:` whose body warps
    #   inn    price:, look:: a person (innkeeper, innkeeper2, ..) who runs inn
    # The map's text and its events are checked as a save checks them and
    # written together, or neither.
    def quick(name, data)
      check_map_name(name)
      @lock.synchronize do
        text = File.read(map_path(name), encoding: Encoding::UTF_8)
        ev_path = events_path(name)
        ev_text = File.exist?(ev_path) ? File.read(ev_path, encoding: Encoding::UTF_8) : ""
        if data["version"] != version(text, ev_text)
          raise Refused.new("#{name} was changed on disk since it was opened; open it again", 409)
        end

        x = Integer(data["x"])
        y = Integer(data["y"])
        m = RdMapText.new(text, map_path(name))
        raise Refused, "(#{x}, #{y}) is outside the map" unless x.between?(0, m.width - 1) && y.between?(0, m.height - 1)

        set = tiles(m.tiles).set[:entries]
        es = EventScript.new(ev_text)
        dest = lambda do
          to = data["to"].is_a?(Hash) ? data["to"] : {}
          d = { "map" => to["map"].to_s, "place" => blank(to["place"]), "dir" => blank(to["dir"]) }
          d.merge!("x" => Integer(to["tx"]), "y" => Integer(to["ty"])) unless d["place"]
          d
        end
        models = []
        case data["kind"]
        when "door"
          raise Refused, "(#{x}, #{y}) has an exit already" if m.exits.any? { |e| e.x == x && e.y == y }

          d = dest.call
          m.set_commands(m.exits.map(&:to_h) + [{ x: x, y: y, map: d["map"], place: d["place"],
                                                  tx: d["x"], ty: d["y"], dir: d["dir"] }], m.edge&.to_h)
          put_char(m, x, y, walk_char(set, "door", m.rows[y][x])) if data["door"]
        when "chest"
          put_char(m, x, y, walk_char(set, "chest", m.rows[y][x]))
          item = blank(data["item"])
          models << { "kind" => "chest", "x" => x, "y" => y, "item" => item,
                      "gold" => item ? nil : Integer(data["gold"] || 0) }
        when "move"
          d = dest.call
          models << { "kind" => "step", "x" => x, "y" => y, "body" => [{ "t" => "warp" }.merge(d.compact.merge("dir" => d["dir"]))] }
        when "inn"
          ids = es.objects.filter_map { |o| o[:model]["id"] if o[:kind] == "person" }
          id = (["innkeeper"] + (2..99).map { |i| "innkeeper#{i}" }).find { |n| !ids.include?(n) }
          look = blank(data["look"]) || game["looks"].first
          models << { "kind" => "person", "id" => id, "look" => look, "x" => x, "y" => y, "dir" => nil, "walk" => nil,
                      "gone" => nil, "body" => [{ "t" => "inn", "price" => Integer(data["price"] || 10) }] }
        else raise Refused, "no kind #{data['kind'].inspect} (door, chest, move or inn)"
        end
        changes = models.map { |md| { "index" => nil, "model" => md } }
        new_text = m.to_s
        new_ev = changes.empty? ? ev_text : es.write(changes)
        files = {}
        files[map_path(name)] = new_text if new_text != text
        files[ev_path] = new_ev if new_ev != ev_text
        found = Places.new(self, maps: { name => new_text }, events: { name => new_ev }).check(name)
        raise Refused, "nothing was written:\n#{found[:errors].join("\n")}" unless found[:errors].empty?

        events.verify(name, new_ev, changes) unless changes.empty?
        check = scratch_bake(files)
        raise Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]

        backup = write_files(files)
        { written: files.keys.map { |f| rel(f) }, backup: backup && rel(backup), warnings: found[:warnings],
          version: version(new_text, new_ev) }
      end
    rescue RdMapText::Invalid, EventScript::Invalid, ArgumentError, TypeError => e
      raise Refused, e.message
    end

    # Every map's size and places, every way between the maps (Places).
    def places_read
      pl = Places.new(self)
      { maps: pl.maps, links: pl.links, start: game["start"], home: game["home"] }
    end

    # The engine's make_maps.rb run on a copy of scenario/ (art/ linked)
    # with some files replaced: { path => text }. Its own checks, nothing in
    # the game touched.
    def scratch_bake(files = {})
      Dir.mktmpdir("rpg_editor") do |tmp|
        copy = File.join(tmp, @id)
        FileUtils.mkdir_p(copy)
        FileUtils.cp_r(File.join(@app, "scenario"), copy)
        File.symlink(File.join(@app, "art"), File.join(copy, "art"))
        files.each do |path, text|
          dest = File.join(copy, path.delete_prefix("#{@app}/"))
          if text.nil?
            FileUtils.rm_f(dest)
          else
            FileUtils.mkdir_p(File.dirname(dest))
            File.write(dest, text)
          end
        end
        out, st = Open3.capture2e(ruby, engine_tool("make_maps.rb"), copy, chdir: tmp)
        { ok: st.success?, output: out.gsub(tmp, "(scratch)") }
      end
    end

    # --- bake and try ---------------------------------------------------------

    # The maps and tile sheets (make_maps.rb), then the people's and the
    # monsters' sheets (bake_gfx.rb: the monsters follow monsters.json).
    # Nothing is baked while a destination names no place or no square.
    def bake
      @lock.synchronize do
        # make_maps.rb stops on the exits' and edges' names; the events' (warp,
        # outside) are checked here, as a save checks them.
        pl = Places.new(self)
        errors = game["maps"].flat_map { |m| pl.check(m)[:errors] }.uniq
        return { ok: false, output: "not baked:\n#{errors.join("\n")}\n" } unless errors.empty?

        out = +""
        ok = %w[make_maps.rb bake_gfx.rb].all? do |tool|
          o, st = Open3.capture2e(ruby, engine_tool(tool), @app, chdir: @root)
          out << o.gsub("#{@app}/", "")   # paths from the game's directory, not the disk's root
          st.success?
        end
        { ok: ok, output: out }
      end
    end

    # A save that starts the game at map (x, y), put where the runtime's
    # /home is, then the app started there (tools/fmrb_dev.rb run).
    def try(params)
      map = params["map"].to_s
      check_map_name(map)
      x = Integer(params["x"])
      y = Integer(params["y"])
      dir = DIRS.include?(params["dir"]) ? params["dir"] : "down"
      level = Integer(params["level"] || 1).clamp(1, 99)
      require File.join(@root, "tools", "fmrb_dev", "runtime")
      rt = FmrbDev::Runtime.new(FmrbDev::Config.new(@root))
      @lock.synchronize do
        rt.require_up
        save, top = make_save(map, x, y, dir, level, params["flags"].to_s, params["items"].to_s)
        home = File.join(rt.user_dir, "home")
        FileUtils.mkdir_p(home)
        dest = File.join(home, "#{@id}.save.json")
        kept = nil
        if File.exist?(dest)
          kept = File.join(work, "saves", "#{stamp}-#{@id}.save.json")
          FileUtils.mkdir_p(File.dirname(kept))
          FileUtils.cp(dest, kept)
        end
        File.write(dest, save)
        r = rt.run_app(@app)
        r.merge(save: { map: map, x: x, y: y, dir: dir, level: top || level }, previous_save: kept && rel(kept),
                level_asked: top && level)
      end
    rescue FmrbDev::Error => e
      raise Refused, e.message
    end

    # A save for the browser build (WebTry#run's save:), from the same
    # params as try: {text, keep (where the page's old save goes), save
    # (what it is), level_asked}.
    def web_save(params)
      map = params["map"].to_s
      check_map_name(map)
      x = Integer(params["x"])
      y = Integer(params["y"])
      dir = DIRS.include?(params["dir"]) ? params["dir"] : "down"
      level = Integer(params["level"] || 1).clamp(1, 99)
      text, top = make_save(map, x, y, dir, level, params["flags"].to_s, params["items"].to_s)
      { text: text, keep: File.join(work, "saves", "#{stamp}-web-#{@id}.save.json"),
        save: { map: map, x: x, y: y, dir: dir, level: top || level }, level_asked: top && level }
    end

    # The save's text, and the level it was made at when the one asked for is
    # above the top of the levels table (nil otherwise).
    def make_save(map, x, y, dir, level, flags, items)
      args = [ruby, File.join(__dir__, "mksave.rb"), @app, map, x, y, dir, level, flags, items].map(&:to_s)
      out, err, st = Open3.capture3(*args)
      raise Refused, "making the save failed:\n#{err}" unless st.success?

      top = err[/^top (\d+)$/, 1]
      [out, top && Integer(top)]
    end

    def rel(path)
      path.start_with?("#{@root}/") ? path.delete_prefix("#{@root}/") : path
    end

    private

    def blank(v) = v.nil? || v.to_s.empty? ? nil : v.to_s

    # The tile set's single over tile of that walk (door, chest).
    # The tile of that kind for square char cur: cur itself when it is one
    # already, else the one drawn on cur's ground (a cave's chest in a cave),
    # else the first.
    def walk_char(set, walk, cur = nil)
      all = set.values.select { |t| t.walk == walk && t.layer == "o" && t.how == "tile" }
      raise Refused, "the tile set has no #{walk} tile" if all.empty?

      here = set[cur]
      return cur if here && all.include?(here)

      ground = here && here.layer == "o" ? here.on : cur
      (all.find { |t| t.on == ground } || all.first).char
    end

    def put_char(map, x, y, ch)
      rows = map.rows.dup
      rows[y] = rows[y].dup
      rows[y][x] = ch
      map.rows = rows
    end

    def check_moves(moves, map)
      moves.each do |mv|
        tx = Integer(mv["to_x"])
        ty = Integer(mv["to_y"])
        unless tx.between?(0, map.width - 1) && ty.between?(0, map.height - 1)
          raise Refused, "(#{tx}, #{ty}) is outside the map"
        end
      end
    end

    # files: {path => text}; a nil text removes the file. What is replaced or
    # removed is kept under .work/rpg_editor/backup/<stamp>/ first.
    def write_files(files)
      return nil if files.empty?

      dir = File.join(work, "backup", stamp)
      files.each do |path, text|
        keep = File.join(dir, path.delete_prefix("#{@app}/"))
        FileUtils.mkdir_p(File.dirname(keep))
        FileUtils.cp(path, keep) if File.exist?(path)
        if text.nil? # removed (kept in the backup)
          FileUtils.rm_f(path)
          next
        end

        FileUtils.mkdir_p(File.dirname(path))
        tmp = "#{path}.rpg_editor.tmp"
        File.write(tmp, text)
        File.rename(tmp, path)
      end
      dir
    end

    public :write_files

    def stamp = Time.now.strftime("%Y%m%d-%H%M%S-%L")
    def version(*texts) = Digest::SHA256.hexdigest(texts.join("\0"))[0, 16]
    def mtime(path) = File.exist?(path) ? File.mtime(path).to_f : 0
  end
end
