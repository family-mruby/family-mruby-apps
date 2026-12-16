# frozen_string_literal: true

# The "game's settings" tab's side of the server.
#
# scenario/game.json: the title, the opening and the credits, where the game
# starts and where a party that falls wakes, the first party, the tile sets
# and the maps, the key item, the voice the talk ticks in. Read and written back through JsonText (what
# was not changed keeps its bytes); checked by the names (Refs), the
# engine (check_engine.rb) and make_maps.rb on scratch copies before it is
# written. The looks are the pictures tab's.
#
# <app_id>.app.toml: the keys the store shows (the names, the descriptions,
# app_images, app_version). A key's line is rewritten in place, a key not
# there is added after the store's other keys; nothing else in the file
# moves. app_min_os and stage are shown, not changed here.
#
# The opening's pages and the credits' lines are measured as the engine
# draws them (engine/panes.rb: RdPanes W and H, RdPaneCard LINE, the 12 px
# face; the title in the 16 px face at twice its size).
require "json"
require "digest"
require "prism"
require_relative "json_text"
require_relative "refs"
require_relative "art"

module RpgEditor
  class Settings
    STORE_KEYS = %w[app_screen_name app_screen_name_ja app_description app_description_ja app_author app_images app_version].freeze
    SHOWN_KEYS = %w[app_id app_min_os stage app_env app_category].freeze
    MAX_IMAGES = 4
    IMAGE_MAX_W = 640
    IMAGE_MAX_H = 480
    IMAGE_MAX_BYTES = 65_536
    VERSION = /\A(\d+)\.(\d+)\.(\d+)\z/
    DIRS = %w[down up left right].freeze

    def initialize(project)
      @p = project
    end

    def app = @p.app
    def toml_path = File.join(app, "#{@p.id}.app.toml")
    def game_text = File.read(@p.game_path, encoding: Encoding::UTF_8)
    def toml_text = File.read(toml_path, encoding: Encoding::UTF_8)

    def read
      g = game_text
      t = toml_text
      game = JSON.parse(g)
      db = @p.db.read
      {
        game_file: @p.rel(@p.game_path), toml_file: @p.rel(toml_path),
        version: version(g, t), game: game, toml: toml_values(t), toml_shown: toml_shown(t),
        maps_all: Dir[File.join(app, "scenario", "src", "maps", "*.txt")].map { |f| File.basename(f, ".txt") }.sort,
        tilesets_all: Dir[File.join(app, "scenario", "src", "*.tiles")].map { |f| File.basename(f, ".tiles") }.sort,
        members: db[:tables]["members"][:rows].map { |m| m.slice("id", "name") },
        items: db[:tables]["items"][:rows].map { |i| i.slice("name", "kind") },
        pictures: Dir[File.join(app, "*.png")].map { |f| File.basename(f) }.reject { |n| n.end_with?(".thumb.png") }.sort,
        screen: screen, warnings: warnings(game), voices: voices,
        uses_set_visible: set_visible_uses
      }
    end

    # body: {version, game}: the whole game.json as the screen has it.
    def save_game(body)
      @p.lock.synchronize do
        g = game_text
        check_version(body, g, toml_text)
        game = body["game"]
        raise Project::Refused, "game must be an object" unless game.is_a?(Hash)

        problems = check_game(game)
        raise Project::Refused, "nothing was written:\n#{problems.join("\n")}" unless problems.empty?

        new_text = JsonText.new(g).write(game)
        files = new_text != g || body["force"] ? { @p.game_path => new_text } : {}
        unless files.empty?
          @p.db.engine_check(files)
          check = @p.scratch_bake(files)
          raise Project::Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]
        end
        backup = @p.write_files(files)
        { written: files.keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), version: version(new_text, toml_text),
          warnings: warnings(game) }
      end
    end

    # body: {version, toml: {key => value}} (only the store's keys).
    def save_toml(body)
      @p.lock.synchronize do
        t = toml_text
        check_version(body, game_text, t)
        vals = body["toml"]
        raise Project::Refused, "toml must be an object" unless vals.is_a?(Hash)

        problems = check_toml(vals)
        raise Project::Refused, "nothing was written:\n#{problems.join("\n")}" unless problems.empty?

        new_text = write_toml(t, vals.slice(*STORE_KEYS))
        files = new_text != t || body["force"] ? { toml_path => new_text } : {}
        backup = @p.write_files(files)
        { written: files.keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), version: version(game_text, new_text) }
      end
    end

    # A PNG of the app's directory (a store picture), as it is.
    def picture(name)
      raise Project::Refused.new("not found", 404) unless name.match?(/\A[\w.-]+\.png\z/) && File.file?(File.join(app, name))

      File.binread(File.join(app, name))
    end

    # --- the opening, the credits, the title ----------------------------------

    # What does not show as written: [{where, text, why}].
    def warnings(game)
      s = screen
      out = []
      w = ->(t, size = 12, scale = 1) { t.to_s.each_char.sum { |c| c.ord < 0x80 || c.ord.between?(0xFF61, 0xFF9F) ? size / 2 : size } * scale }
      tw = w.call(game["title"], 16, 2)
      out << { where: "title", text: game["title"], why: "#{tw} px > #{s[:w]} px" } if tw > s[:w]
      sw = w.call(game["subtitle"]) + 8
      out << { where: "subtitle", text: game["subtitle"], why: "#{sw} px > #{s[:w]} px" } if sw > s[:w]
      Array(game["opening"]).each_with_index do |page, i|
        lines = Array(page)
        if lines.size > s[:lines]
          out << { where: "opening #{i + 1}", text: lines.join("\n"), why: "#{lines.size} lines > #{s[:lines]}" }
        end
        lines.each do |l|
          lw = w.call(l)
          out << { where: "opening #{i + 1}", text: l, why: "#{lw} px > #{s[:w]} px" } if lw > s[:w]
        end
      end
      Array(game["credits"]).each_with_index do |l, i|
        lw = w.call(l)
        out << { where: "credits #{i + 1}", text: l, why: "#{lw} px > #{s[:w]} px" } if lw > s[:w]
      end
      out
    end

    # The screen the cards are drawn on, from engine/panes.rb.
    def screen
      src = File.read(File.join(@p.engine_dir, "panes.rb"), encoding: Encoding::UTF_8)
      consts = {}
      walk = lambda do |node, klass|
        case node
        when Prism::ClassNode then klass = node.constant_path.slice
        when Prism::ConstantWriteNode
          consts["#{klass}::#{node.name}"] = node.value.value if node.value.is_a?(Prism::IntegerNode)
        end
        node.compact_child_nodes.each { |c| walk.call(c, klass) }
      end
      walk.call(Prism.parse(src).value, nil)
      w, h, line = consts.values_at("RdPanes::W", "RdPanes::H", "RdPaneCard::LINE")
      raise Project::Refused, "engine/panes.rb: no RdPanes W, H or RdPaneCard LINE" unless w && h && line

      { w: w, h: h, line: line, lines: h / line }
    end

    private

    def check_version(body, g, t)
      return unless body["version"] && body["version"] != version(g, t)

      raise Project::Refused.new("game.json or the .app.toml was changed on disk since it was opened; open it again", 409)
    end

    def check_game(game)
      out = []
      str = ->(v) { v.is_a?(String) }
      out << "title: some text" unless str.call(game["title"]) && !game["title"].empty?
      out << "subtitle: some text" unless game["subtitle"].nil? || str.call(game["subtitle"])
      unless game["opening"].is_a?(Array) && !game["opening"].empty? &&
             game["opening"].all? { |pg| pg.is_a?(Array) && !pg.empty? && pg.all?(&str) }
        out << "opening: pages, each a list of lines"
      end
      out << "credits: a list of lines" unless game["credits"].is_a?(Array) && game["credits"].all?(&str)
      sets = Dir[File.join(app, "scenario", "src", "*.tiles")].map { |f| File.basename(f, ".tiles") }
      maps = Dir[File.join(app, "scenario", "src", "maps", "*.txt")].map { |f| File.basename(f, ".txt") }
      ts = game["tilesets"]
      if ts.is_a?(Array) && !ts.empty? && ts.all?(&str) && ts.uniq.size == ts.size
        ts.each { |s| out << "tilesets: no scenario/src/#{s}.tiles" unless sets.include?(s) }
      else
        out << "tilesets: a list of tile sets, each once"
      end
      ms = game["maps"]
      if ms.is_a?(Array) && !ms.empty? && ms.all?(&str) && ms.uniq.size == ms.size
        ms.each do |m|
          next out << "maps: no scenario/src/maps/#{m}.txt" unless maps.include?(m)

          set = RdMapText.read(@p.map_path(m)).tiles
          out << "maps: #{m} is drawn with #{set}, which is not in tilesets" if ts.is_a?(Array) && !ts.include?(set)
        end
      else
        out << "maps: a list of maps, each once"
      end
      ms = Array(ms)
      out << "title_map: one of the maps" unless ms.include?(game["title_map"])
      %w[start home].each { |k| out.concat(check_place(k, game[k], ms)) }
      party = game["party"]
      members = @p.db.read[:tables]["members"][:rows].map { |m| m["id"] }
      unless party.is_a?(Array) && party.size.between?(1, 4) && party.uniq.size == party.size
        out << "party: 1 to 4 members, each once"
      end
      if game.key?("key_item") && !game["key_item"].nil?
        items = @p.db.read[:tables]["items"][:rows].map { |i| i["name"] }
        out << "key_item: no item #{game['key_item']}" unless items.include?(game["key_item"])
      end
      Array(party).each { |id| out << "party: no member #{id}" unless members.include?(id) }
      v = game["voice"]
      out << "voice: one of none, #{voices.join(', ')}" unless v.nil? || v == "none" || voices.include?(v)
      out
    end

    # The voices typed text can tick in (RdSound::VOICES of the engine).
    def voices = @p.events.engine_keys("sound.rb", "VOICES")

    # A place the party stands: on a map of the game, inside it, on a
    # square that can be walked on (as make_maps.rb draws it).
    def check_place(key, pl, maps)
      return ["#{key}: {map, x, y, dir}"] unless pl.is_a?(Hash)
      return ["#{key}: map #{pl['map']} is not in maps"] unless maps.include?(pl["map"])
      return ["#{key}: x and y are whole numbers"] unless pl["x"].is_a?(Integer) && pl["y"].is_a?(Integer)
      return ["#{key}: dir is one of #{DIRS.join(', ')}"] if pl["dir"] && !DIRS.include?(pl["dir"])

      m = RdMapText.read(@p.map_path(pl["map"]))
      x = pl["x"]
      y = pl["y"]
      return ["#{key}: (#{x}, #{y}) is outside #{pl['map']}"] unless x.between?(0, m.width - 1) && y.between?(0, m.height - 1)

      cells = @p.tiles(m.tiles).render(m.rows, m.border)[:cells]
      cells[y][x][2].nobits?(1) ? [] : ["#{key}: (#{x}, #{y}) of #{pl['map']} cannot be stood on"]
    end

    # --- the .app.toml ----------------------------------------------------------

    def toml_lines(t) = t.split("\n", -1)

    # key => [line index, value] for `key = value` lines.
    def toml_index(t)
      toml_lines(t).each_with_index.filter_map do |l, i|
        m = l.match(/\A(\w+)\s*=\s*(.+?)\s*\z/) or next
        [m[1], [i, m[2]]]
      end.to_h
    end

    def toml_value(raw)
      raw = raw.sub(/\s+#[^"\]]*\z/, "")
      JSON.parse(raw)
    rescue JSON::ParserError
      raw
    end

    def toml_values(t)
      idx = toml_index(t)
      STORE_KEYS.to_h { |k| [k, idx[k] ? toml_value(idx[k][1]) : nil] }
    end

    def toml_shown(t)
      idx = toml_index(t)
      SHOWN_KEYS.to_h { |k| [k, idx[k] ? toml_value(idx[k][1]) : nil] }
    end

    # The lines with the keys given set: a key's line replaced, a key not
    # there added after the last of the store's keys there are; a key set
    # to nil (app_images) taken out.
    def write_toml(t, vals)
      lines = toml_lines(t)
      idx = toml_index(t)
      adds = []
      drops = []
      vals.each do |k, v|
        old = idx[k] && toml_value(idx[k][1])
        next if old == v

        if v.nil?
          drops << idx[k][0] if idx[k]
        elsif idx[k]
          lines[idx[k][0]] = "#{k} = #{toml_literal(v)}"
        else
          adds << "#{k} = #{toml_literal(v)}"
        end
      end
      unless adds.empty?
        at = STORE_KEYS.filter_map { |k| idx[k]&.first }.max || lines.size - 1
        lines.insert(at + 1, *adds)
      end
      drops.sort.reverse_each { |i| lines.delete_at(i) }
      lines.join("\n")
    end

    # A TOML basic string or array of them (JSON writes the same escapes
    # for what these hold).
    def toml_literal(v)
      v.is_a?(Array) ? "[#{v.map { |x| JSON.generate(x) }.join(', ')}]" : JSON.generate(v)
    end

    def check_toml(vals)
      out = []
      (vals.keys - STORE_KEYS).each { |k| out << "#{k} is not changed here" }
      %w[app_screen_name app_screen_name_ja app_description app_description_ja app_author].each do |k|
        next unless vals.key?(k)

        v = vals[k]
        out << "#{k}: one line of text" unless v.is_a?(String) && !v.strip.empty? && !v.match?(/\p{Cntrl}/)
      end
      if vals.key?("app_version")
        v = vals["app_version"]
        out << "app_version: X.Y.Z" if !v.is_a?(String) || !v.match?(VERSION)
      end
      if vals.key?("app_images") && !vals["app_images"].nil?
        list = vals["app_images"]
        if !list.is_a?(Array) || list.empty? || list.size > MAX_IMAGES || !list.all?(String) || list.uniq.size != list.size
          out << "app_images: 1 to #{MAX_IMAGES} PNG files of the app's directory, each once"
        else
          list.each { |n| out.concat(check_image(n)) }
        end
      end
      out
    end

    def check_image(name)
      path = File.join(app, name)
      return ["app_images: #{name} is not a PNG of the app's directory"] unless name.match?(/\A[\w.-]+\.png\z/) && File.file?(path)

      w, h = Art.png_size(path)
      return ["app_images: #{name} is not a PNG"] unless w

      out = []
      out << "app_images: #{name} is #{w}x#{h}, more than #{IMAGE_MAX_W}x#{IMAGE_MAX_H}" if w > IMAGE_MAX_W || h > IMAGE_MAX_H
      out << "app_images: #{name} is #{File.size(path)} bytes, more than #{IMAGE_MAX_BYTES}" if File.size(path) > IMAGE_MAX_BYTES
      out
    end

    # Where the engine calls set_visible (a firmware API newer than the
    # last release): "file:line".
    def set_visible_uses
      Dir[File.join(@p.engine_dir, "*.rb")].sort.flat_map do |f|
        File.readlines(f).each_with_index.filter_map { |l, i| "#{@p.rel(f)}:#{i + 1}" if l.include?("set_visible") }
      end
    end

    def version(*texts) = Digest::SHA256.hexdigest(texts.join("\0"))[0, 16]
  end
end
