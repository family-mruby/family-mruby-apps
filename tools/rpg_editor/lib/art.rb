# frozen_string_literal: true

# The "tiles and pictures" tab's side of the server.
#
# Tiles: a tile set's lines (scenario/src/<set>.tiles) as a table, through
# TilesText (what was not changed keeps its bytes). A draft is drawn by the
# game's own make_maps.rb loaded from a scratch copy that holds it, so the
# table shows each character as the bake will draw it; a save is checked by
# make_maps.rb on a scratch copy of the whole game (as a map's save is).
#
# Pictures: the people are game.json "looks" (each the name of a sheet in
# art/characters/, cut by tools/bake_gfx.rb the same way for all); the
# monsters' pictures are monsters.json "pic" and "big" (the database
# writes those). bake_gfx.rb is loaded for its chars_sheet, so a look is
# shown cut as the game will see it.
#
# Art files: every PNG under art/, with whether art/CREDITS.md names it. A
# file is added with its credit line; only CC0 is taken (the game's art is
# CC0, its own drawings aside).
require "json"
require "base64"
require "fileutils"
require "tmpdir"
require "chunky_png"
require_relative "tiles_text"
require_relative "json_text"

module RpgEditor
  class Art
    # A credit's licence must read as CC0.
    CC0 = /\ACC0(?: 1\.0)?\z/i
    PNG_MAGIC = "\x89PNG\r\n\x1A\n".b

    def initialize(project)
      @p = project
    end

    def app = @p.app
    def tiles_path(set) = File.join(app, "scenario", "src", "#{set}.tiles")
    def art_dir = File.join(app, "art")
    def credits_path = File.join(art_dir, "CREDITS.md")

    # --- tiles ----------------------------------------------------------------

    def check_set(set)
      raise Project::Refused.new("no tile set #{set}", 404) unless @p.game["tilesets"].include?(set)
    end

    def tiles_read(set)
      check_set(set)
      text = File.read(tiles_path(set), encoding: Encoding::UTF_8)
      t = TilesText.new(text)
      ts = @p.tiles(set)
      pal = ts.palette.to_h { |e| [e[:char], e[:spots]] }
      used = used_chars(set)
      {
        set: set, file: @p.rel(tiles_path(set)), version: version(text), lines: t.lines,
        items: t.items.map { |x| x[:kind] == "entry" ? x.merge(spots: pal[x[:char]], used: used[x[:char]] || 0) : x },
        arts: ts.art_list.map { |a| a.merge(url: art_url(set, a[:name], ts)) },
        free: TilesText::CHARS - t.entries.map { |e| e[:char] }, chars: TilesText::CHARS,
        hows: TilesText::HOWS, walks: TilesText::WALKS, sheets: sheets
      }
    end

    # The draft drawn: { arts, palette, error }. make_maps.rb is loaded
    # afresh with its game pointed at a scratch one that holds the draft
    # (and the game's art/, linked).
    def tiles_preview(set, body)
      check_set(set)
      text = File.read(tiles_path(set), encoding: Encoding::UTF_8)
      draft = apply(TilesText.new(text), body)
      Dir.mktmpdir("rpg_editor_tiles") do |tmp|
        FileUtils.mkdir_p(File.join(tmp, "scenario", "src"))
        File.write(File.join(tmp, "scenario", "src", "#{set}.tiles"), draft)
        File.symlink(File.join(app, "art"), File.join(tmp, "art"))
        mm = Tiles.load_make_maps(@p.engine_tool("make_maps.rb"), tmp)
        ts = Tiles.new(app, set, mm)
        { arts: ts.art_list.map { |a| a.merge(url: art_url(set, a[:name], ts)) }, palette: ts.palette, error: nil }
      end
    rescue ToolAbort => e
      { arts: nil, palette: nil, error: e.message.gsub(%r{/\S*/rpg_editor_tiles[^/]*/(scenario/src/)?}, "scenario/src/") }
    end

    # body: {version, changes: [{line, fields | chars | drop}], adds: [...]}
    def tiles_save(set, body)
      check_set(set)
      @p.lock.synchronize do
        path = tiles_path(set)
        text = File.read(path, encoding: Encoding::UTF_8)
        if body["version"] && body["version"] != version(text)
          raise Project::Refused.new("#{set}.tiles was changed on disk since it was opened; open it again", 409)
        end

        t = TilesText.new(text)
        new_text = apply(t, body)
        problems = check_tiles(set, t, TilesText.new(new_text))
        raise Project::Refused, "nothing was written:\n#{problems.join("\n")}" unless problems.empty?

        files = new_text != text || body["force"] ? { path => new_text } : {}
        unless files.empty?
          check = @p.scratch_bake(files)
          raise Project::Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]
        end
        backup = @p.write_files(files)
        { written: files.keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), version: version(new_text) }
      end
    end

    # The new text: changes by line, adds after a line (or at the end).
    def apply(t, body)
      by_line = t.items.to_h { |x| [x[:line], x] }
      changes = {}
      Array(body["changes"]).each do |c|
        line = Integer(c["line"])
        it = by_line[line] or raise Project::Refused, "line #{line + 1} is not an entry or a kin line"
        changes[line] =
          if c["drop"] then nil
          elsif it[:kind] == "kin" then one_word(c["chars"], "kin")
          elsif it[:kind] == "entry" then fields(c["fields"])
          else raise Project::Refused, "line #{line + 1} (#{it[:kind]}) is not changed here"
          end
      end
      adds = Array(body["adds"]).map do |a|
        after = a["after"].nil? ? nil : Integer(a["after"])
        if a["art"]
          r = a["art"]
          name = r["name"].to_s
          raise Project::Refused, "an art's name is letters, digits and _" unless name.match?(/\A[A-Za-z]\w*\z/)

          rel = r["path"].to_s
          raise Project::Refused, "no picture art/#{rel}" unless sheets.any? { |s| s[:path] == rel }

          { after: after, text: "art #{name} #{rel} #{Integer(r['pitch'] || 16)}" }
        elsif a["kin"] then { after: after, text: "kin #{one_word(a['kin'], 'kin')}" }
        else { after: after, fields: fields(a["fields"]) }
        end
      end
      t.write(changes, adds)
    end

    # --- pictures -------------------------------------------------------------

    def gfx_module
      path = @p.engine_tool("bake_gfx.rb")
      stamp = File.mtime(path).to_f
      return @gfx if @gfx && @gfx_stamp == stamp

      mod = Module.new
      mod.module_eval { def abort(msg = nil) = raise(RpgEditor::ToolAbort, msg.to_s) }
      load(path, mod)
      defs = mod.private_instance_methods(false)
      raise Project::Refused, "#{path}: the editor needs chars_sheet and did not find it" unless defs.include?(:chars_sheet)

      mod.send(:public, *defs)
      mod.extend(mod)
      mod.use_game(app)
      @gfx_stamp = stamp
      @gfx = mod
    end

    def characters = Dir[File.join(art_dir, "characters", "*.png")].map { |f| File.basename(f, ".png") }.sort

    # The people and the monsters' pictures.
    def gfx_read
      text = File.read(@p.game_path, encoding: Encoding::UTF_8)
      looks = JSON.parse(text)["looks"]
      uses = look_uses
      { version: version(text), looks: looks.map { |n| { name: n, used: uses[n] || [] } },
        sheets: (characters - looks).select { |n| cuts?(n) }, not_people: (characters - looks).reject { |n| cuts?(n) },
        pics: @p.db.pics }
    end

    # Whether bake_gfx.rb can cut a person out of the sheet (a sheet laid out
    # as Puny Characters' are; Slime.png, a strip of 15, is not).
    def cuts?(name)
      gfx_module.chars_sheet([name])
      true
    rescue ChunkyPNG::Exception, ToolAbort
      false
    end

    # One look's row of chars.png: 8 cells of 16x24.
    def look_png(name)
      raise Project::Refused.new("no sheet art/characters/#{name}.png", 404) unless characters.include?(name)

      gfx_module.chars_sheet([name]).to_blob
    rescue ToolAbort, ChunkyPNG::Exception => e
      raise Project::Refused, "art/characters/#{name}.png cannot be cut as a person (#{e.message})"
    end

    # body: {version, looks: [names]}. A look still used is not dropped.
    def looks_save(body)
      @p.lock.synchronize do
        text = File.read(@p.game_path, encoding: Encoding::UTF_8)
        if body["version"] && body["version"] != version(text)
          raise Project::Refused.new("game.json was changed on disk since it was opened; open it again", 409)
        end

        looks = body["looks"]
        raise Project::Refused, "looks must be a list of names" unless looks.is_a?(Array) && looks.all?(String)

        bad = looks.reject { |n| characters.include?(n) }.map { |n| "no sheet art/characters/#{n}.png" }
        bad.concat(looks.select { |n| characters.include?(n) && !cuts?(n) }.map { |n| "art/characters/#{n}.png is not laid out as a person's sheet" })
        bad << "a look is listed twice" if looks.uniq.size != looks.size
        uses = look_uses
        (JSON.parse(text)["looks"] - looks).each do |n|
          bad << "#{n} is still used: #{uses[n].join(', ')}" if uses[n]
        end
        raise Project::Refused, "nothing was written:\n#{bad.join("\n")}" unless bad.empty?

        jt = JsonText.new(text)
        data = jt.data
        data["looks"] = looks
        new_text = jt.write(data)
        files = new_text != text ? { @p.game_path => new_text } : {}
        @p.db.engine_check(files)
        backup = @p.write_files(files)
        { written: files.keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), version: version(new_text) }
      end
    end

    # look name => ["members.json: yuu", "events/castle.rb:29", ...]
    def look_uses
      out = Hash.new { |h, k| h[k] = [] }
      JSON.parse(File.read(File.join(app, "scenario", "members.json")))["members"].each do |m|
        out[m["look"]] << "members.json: #{m['id']}" if m["look"]
      end
      @p.db.events_texts.each do |map, s|
        s.each_line.with_index(1) do |l, i|
          l.scan(/look:\s*"([^"]+)"/) { |(n)| out[n] << "events/#{map}.rb:#{i}" }
        end
      end
      out.to_h
    end

    # --- art files and their credits ------------------------------------------

    # Every PNG under art/: {path, w, h, bytes, credited, used}.
    def art_read
      credits = File.exist?(credits_path) ? File.read(credits_path, encoding: Encoding::UTF_8) : ""
      used = used_art
      files = sheets.map do |s|
        dir = s[:path].include?("/") ? s[:path].split("/")[0] + "/" : nil
        s.merge(credited: credited?(credits, s[:path], dir), used: used[s[:path]] || [])
      end
      { files: files, dirs: Dir.children(art_dir).select { |d| File.directory?(File.join(art_dir, d)) }.sort,
        credits: @p.rel(credits_path) }
    end

    # body: {path ("dir/name.png"), data (base64 PNG; left out for a file
    # already there), asset, author, source, license}, or several pictures
    # of one source at once: {files: [{path, data}], asset, author, ...}.
    # Writes the files (if given) and the credits' table: the pictures of
    # one directory from the same source are one row, `name.png` each in
    # it; a row already there for that source (directory, asset, author,
    # source and license the same) takes the new names.
    def art_add(body)
      @p.lock.synchronize do
        list = body["files"].is_a?(Array) ? body["files"] : [{ "path" => body["path"], "data" => body["data"] }]
        raise Project::Refused, "no picture" if list.empty?

        lic = body["license"].to_s.strip
        unless lic.match?(CC0)
          raise Project::Refused, "only CC0 pictures are added here (this one says #{lic.empty? ? 'nothing' : lic}): " \
                                  "the game's art is CC0 so anyone may take it"
        end
        %w[asset author source].each do |k|
          v = body[k].to_s.strip
          raise Project::Refused, "#{k} is needed" if v.empty?
          raise Project::Refused, "#{k}: one line without |" if v.match?(/[|\n\r]/)
        end
        pics = list.map { |f| picture(f["path"].to_s, f["data"]) }
        dup = pics.map { |q| q[:rel] }.tally.find { |_, n| n > 1 }
        raise Project::Refused, "art/#{dup[0]} is given twice" if dup

        credits = File.read(credits_path, encoding: Encoding::UTF_8)
        pics.group_by { |q| q[:rel].split("/", 2)[0] }.each do |dir, qs|
          credits = add_credit(credits, dir, qs.map { |q| q[:rel].split("/", 2)[1] }, body["asset"].strip,
                               body["author"].strip, body["source"].strip, lic)
        end
        files = { credits_path => credits }
        backup = @p.write_files(files)
        pics.each do |q|
          next unless q[:data]

          FileUtils.mkdir_p(File.dirname(q[:dest]))
          File.binwrite(q[:dest], q[:data])
        end
        { written: pics.select { |q| q[:data] }.map { |q| "art/#{q[:rel]}" } + files.keys.map { |f| @p.rel(f) },
          backup: backup && @p.rel(backup) }
      end
    end

    # One picture checked: {rel, dest, data (nil: the file is there)}.
    def picture(rel, b64)
      unless rel.match?(%r{\A[a-z0-9_]+/[A-Za-z0-9_.-]+\.png\z}) && !rel.include?("..")
        raise Project::Refused, "#{rel}: the path is DIR/NAME.png (DIR a-z, 0-9 and _)"
      end
      dest = File.join(art_dir, rel)
      data = b64 && Base64.decode64(b64.to_s)
      if data
        raise Project::Refused, "art/#{rel} is there already" if File.exist?(dest)
        raise Project::Refused, "#{rel}: not a PNG" unless data.b.start_with?(PNG_MAGIC)

        begin
          ChunkyPNG::Image.from_blob(data)
        rescue ChunkyPNG::Exception => e
          raise Project::Refused, "#{rel}: the PNG cannot be read: #{e.message}"
        end
      elsif !File.exist?(dest)
        raise Project::Refused, "no art/#{rel}: send the picture"
      end
      { rel: rel, dest: dest, data: data }
    end

    # The credits with the files (names in dir) in the table: in the row of
    # the same source when there is one, else in a new row after the last.
    def add_credit(text, dir, names, asset, author, source, lic)
      lines = text.split("\n", -1)
      last = lines.rindex { |l| l.start_with?("|") } or raise Project::Refused, "art/CREDITS.md has no table"
      head = "| `#{dir}/` | #{asset} ("
      tail = ") | #{author} | #{source} | #{lic} |"
      i = lines.index { |l| l.start_with?(head) && l.end_with?(tail) && l[head.size...-tail.size].match?(/\A`[^`|]+`(, `[^`|]+`)*\z/) }
      if i
        have = lines[i][head.size...-tail.size].scan(/`([^`]+)`/).flatten
        lines[i] = head + (have + (names - have)).map { |n| "`#{n}`" }.join(", ") + tail
      else
        lines.insert(last + 1, head + names.map { |n| "`#{n}`" }.join(", ") + tail)
      end
      lines.join("\n")
    end

    # Every PNG under art/ with its size (read from its header).
    def sheets
      Dir[File.join(art_dir, "**", "*.png")].sort.map do |f|
        w, h = Art.png_size(f)
        { path: f.delete_prefix("#{art_dir}/"), w: w, h: h, bytes: File.size(f) }
      end
    end

    # [width, height] from a PNG's IHDR, or nil if it is not a PNG.
    def self.png_size(path)
      head = File.open(path, "rb") { |io| io.read(24) }.to_s
      return nil unless head.start_with?(PNG_MAGIC) && head.byteslice(12, 4) == "IHDR"

      [head.byteslice(16, 4).unpack1("N"), head.byteslice(20, 4).unpack1("N")]
    end

    # A PNG under art/, as it is.
    def art_file(rel)
      raise Project::Refused.new("not found", 404) if rel.include?("..") || !rel.end_with?(".png")

      path = File.join(art_dir, rel)
      raise Project::Refused.new("no art/#{rel}", 404) unless File.file?(path)

      File.binread(path)
    end

    private

    def art_url(set, name, ts)
      return "/api/tilesets/#{set}/art/#{name}.png" if name.start_with?("@")

      "/api/artfile/#{ts.set[:arts][name][0]}"
    end

    def credited?(credits, rel, dir)
      credits.include?("`#{rel}`") || credits.include?("`#{File.basename(rel)}`") ||
        (dir && credits.each_line.any? { |l| l.start_with?("| `#{dir}`") })
    end

    # art path => what uses it (a tile set's art line, a look, a monster).
    def used_art
      out = Hash.new { |h, k| h[k] = [] }
      @p.game["tilesets"].each do |set|
        TilesText.new(File.read(tiles_path(set), encoding: Encoding::UTF_8)).items.each do |x|
          out[x[:path]] << "#{set}.tiles" if x[:kind] == "art"
        end
      end
      @p.game["looks"].each { |n| out["characters/#{n}.png"] << "look #{n}" }
      JSON.parse(File.read(File.join(app, "scenario", "monsters.json")))["monsters"].each do |m|
        out["monsters/#{m['pic']}.png"] << "monster #{m['id']}"
      end
      out.to_h
    end

    # char => how many squares of the set's maps are it (and their borders).
    def used_chars(set)
      out = Hash.new(0)
      @p.game["maps"].each do |m|
        t = RdMapText.read(@p.map_path(m))
        next unless t.tiles == set

        t.rows.each { |r| r.each_char { |c| out[c] += 1 } }
        out[t.border] += 1 if t.border
      end
      out
    end

    def fields(f)
      raise Project::Refused, "an entry is {char, layer, how, spot, on, walk}" unless f.is_a?(Hash)

      h = TilesText::FIELDS.to_h { |k| [k, f[k].to_s.strip] }
      h.each { |k, v| raise Project::Refused, "#{k} is empty" if v.empty? }
      h.each { |k, v| raise Project::Refused, "#{k} #{v.inspect}: one word" if v.match?(/\s/) }
      h
    end

    def one_word(v, what)
      s = v.to_s.strip
      raise Project::Refused, "#{what}: one word" if s.empty? || s.match?(/\s/)

      s
    end

    # What make_maps.rb would not say clearly: the character, the layer,
    # the way, what stands under, a character still on a map.
    def check_tiles(set, old, new)
      out = []
      chars = new.entries.map { |e| e[:char] }
      chars.tally.each { |c, n| out << "#{c}: the character is used by #{n} lines" if n > 1 }
      new.entries.each do |e|
        w = "line #{e[:line] + 1} (#{e[:char]})"
        out << "#{w}: the character must be printable ASCII but | and space" unless TilesText::CHARS.include?(e[:char])
        out << "#{w}: the way is one of #{TilesText::HOWS.join(', ')}" unless TilesText::HOWS.include?(e[:how])
        walk = e[:walk].split(":", 2)[0]
        out << "#{w}: WALK is one of #{TilesText::WALKS.join(', ')}" unless TilesText::WALKS.include?(walk)
        if e[:layer] == "o"
          out << "#{w}: an over tile stands on a ground character of the set" unless e[:on] != "-" && chars.include?(e[:on])
        elsif e[:on] != "-" && !chars.include?(e[:on])
          out << "#{w}: ON is - or a character of the set"
        end
      end
      used = used_chars(set)
      (old.entries.map { |e| e[:char] } - chars).each do |c|
        out << "#{c} is on the maps (#{used[c]} squares): it is not dropped" if used[c].positive?
      end
      out
    end

    def version(text) = Digest::SHA256.hexdigest(text)[0, 16]
  end
end
