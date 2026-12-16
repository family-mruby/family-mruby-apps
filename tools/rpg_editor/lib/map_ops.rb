# frozen_string_literal: true

# A whole map deleted, renamed or resized, in the two steps of the other
# renames (a list first, then written when nothing changed on disk since):
#
#   ops = RpgEditor::MapOps.new(project)
#   ops.delete_plan(map)                       # {refs, blocked, removes, notes, version}
#   ops.delete(map, version, events: true)     # refused while anything leads to it
#   ops.rename_plan(map, to)                   # {edits, moves, notes, version}
#   ops.rename(map, to, version)
#   ops.resize_plan(map, w, h, fill)           # {blocked, notes, version}
#   ops.resize(map, w, h, fill, version)
#
# What names a map: an exit or the edge of any map's text, a warp or an
# outside of any events file (common.rb too), game.json's start, home and
# title_map. The editor's balance (src/balance.json) keys its places by
# the map's name ("field:0"): they follow a rename and go with a delete.
# A map is resized at its right and bottom only, so nothing on the squares
# kept moves; what is on a square cut off (a thing of its events, an exit,
# a named place, a way from elsewhere that lands there) stops it.
#
# After a change the game is baked (make_maps.rb, bake_gfx.rb): the baked
# maps go by the order and names of game.json.
require "digest"
require "json"
require "prism"
require_relative "json_text"
require_relative "places"

module RpgEditor
  class MapOps
    def initialize(project)
      @p = project
    end

    # --- delete ----------------------------------------------------------------

    def delete_plan(name)
      st = state(name)
      refs = refs_to(name, st).reject { |r| r[:own] }
      notes = []
      notes << "#{name} is the only map" if st[:game]["maps"].size == 1
      later = st[:game]["maps"].drop(st[:game]["maps"].index(name) + 1)
      unless later.empty?
        notes << "old saves: the doors and chests opened on the maps after it (#{later.join(', ')}) are kept " \
                 "by the map's number and read as another map's"
      end
      notes << "old saves made on #{name} do not continue"
      { refs: refs.map { |r| r.except(:own, :span) }, blocked: !refs.empty? || st[:game]["maps"].size == 1,
        removes: removes(name).map { |f| @p.rel(f) }, events: File.exist?(@p.events_path(name)),
        notes: notes, version: st[:version] }
    end

    def delete(name, version, events: true)
      @p.lock.synchronize do
        pl = delete_plan(name)
        check_version(version, pl[:version])
        raise Project::Refused, "#{name} is still named:\n#{pl[:refs].map { |r| "#{r[:file]}:#{r[:line]} #{r[:text]}" }.join("\n")}" if pl[:blocked]

        g_text = File.read(@p.game_path, encoding: Encoding::UTF_8)
        g = JSON.parse(g_text)
        files = { @p.game_path => JsonText.new(g_text).write(g.merge("maps" => g["maps"] - [name])) }
        bal = balance_edit(name, nil)
        files[bal[0]] = bal[1] if bal
        gone = removes(name)
        gone.delete(@p.events_path(name)) unless events
        gone.each { |f| files[f] = nil }
        check = @p.scratch_bake(files)
        raise Project::Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]

        backup = @p.write_files(files)
        { written: files.compact.keys.map { |f| @p.rel(f) }, removed: gone.map { |f| @p.rel(f) },
          backup: backup && @p.rel(backup) }
      end.merge(bake: @p.bake)
    end

    # --- rename ----------------------------------------------------------------

    def rename_plan(from, to)
      st = state(from)
      raise Project::Refused, "a map's name is a-z, 0-9 and _, starting with a letter (24 at most)" unless to.match?(Project::MAP_NAME)
      raise Project::Refused, "the new name is the same" if from == to
      raise Project::Refused, "the map #{to} is there already" if st[:game]["maps"].include?(to) || File.exist?(@p.map_path(to))

      files = edited_files(from, to, st)
      edits = []
      files.each do |path, text|
        before = (st[:texts][path] || "").split("\n", -1)
        after = text.split("\n", -1)
        before.each_index do |n|
          next if before[n] == after[n]

          edits << { file: @p.rel(path), line: n + 1, before: before[n].strip, after: after[n].to_s.strip }
        end
      end
      moves = [[@p.map_path(from), @p.map_path(to)]]
      moves << [@p.events_path(from), @p.events_path(to)] if File.exist?(@p.events_path(from))
      { edits: edits.sort_by { |e| [e[:file], e[:line]] }, moves: moves.map { |a, b| [@p.rel(a), @p.rel(b)] },
        notes: ["old saves made on #{from} do not continue (they name the map)",
                "old saves keep their first-time marks (me.first_time?) under the old name"],
        version: st[:version] }
    end

    def rename(from, to, version)
      @p.lock.synchronize do
        st = state(from)
        check_version(version, rename_plan(from, to)[:version])
        files = edited_files(from, to, st)
        # The texts move to the new names (an edited one with its edits).
        [[@p.map_path(from), @p.map_path(to)], [@p.events_path(from), @p.events_path(to)]].each do |a, b|
          next unless File.exist?(a)

          files[b] = files.delete(a) || File.read(a, encoding: Encoding::UTF_8)
          files[a] = nil
        end
        rdb = baked(from)
        files[rdb] = nil if File.exist?(rdb)
        check = @p.scratch_bake(files)
        raise Project::Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]

        backup = @p.write_files(files)
        { written: files.compact.keys.map { |f| @p.rel(f) }, removed: files.select { |_, t| t.nil? }.keys.map { |f| @p.rel(f) },
          backup: backup && @p.rel(backup), map: to }
      end.merge(bake: @p.bake)
    end

    # --- resize ----------------------------------------------------------------

    def resize_plan(name, width, height, fill)
      st = state(name)
      w = Integer(width)
      h = Integer(height)
      raise Project::Refused, "the size is #{Project::MAP_SIZE.min} to #{Project::MAP_SIZE.max} squares each way" unless Project::MAP_SIZE.cover?(w) && Project::MAP_SIZE.cover?(h)

      m = RdMapText.new(st[:texts][@p.map_path(name)], @p.map_path(name))
      raise Project::Refused, "the size is the same" if w == m.width && h == m.height
      if w > m.width || h > m.height
        entries = @p.tiles(m.tiles).set[:entries]
        raise Project::Refused, "fill: one character of the tile set #{m.tiles}" unless fill.to_s.size == 1 && entries[fill.to_s]
        raise Project::Refused, "fill: #{fill} is drawn over another tile; pick a ground tile" if entries[fill.to_s].layer == "o"
      end
      cut = ->(x, y) { x && y && (x >= w || y >= h) }
      blocked = []
      pl = Places.new(@p)
      pl.objects(name).each do |o|
        blocked << "#{o[:kind]} #{o[:label]} (#{o[:x]}, #{o[:y]}), events/#{name}.rb line #{o[:line]}" if cut.call(o[:x], o[:y])
      end
      m.exits.each { |e| blocked << "exit (#{e.x}, #{e.y}) to #{e.map}" if cut.call(e.x, e.y) }
      m.places.each { |q| blocked << "place #{q.name} (#{q.x}, #{q.y})" if cut.call(q.x, q.y) }
      pl.links.each do |l|
        next unless l[:map] == name && l[:to] && !l[:place] && cut.call(l[:to][0], l[:to][1])

        blocked << "#{l[:from]}: #{l[:label]} lands on (#{l[:to][0]}, #{l[:to][1]})"
      end
      %w[start home].each do |k|
        s = st[:game][k]
        blocked << "game.json #{k} (#{s['x']}, #{s['y']})" if s.is_a?(Hash) && s["map"] == name && cut.call(s["x"], s["y"])
      end
      { width: m.width, height: m.height, to: [w, h], blocked: blocked, notes: [], version: st[:version] }
    end

    def resize(name, width, height, fill, version)
      @p.lock.synchronize do
        pl = resize_plan(name, width, height, fill)
        check_version(version, pl[:version])
        raise Project::Refused, "on the squares cut off:\n#{pl[:blocked].join("\n")}" unless pl[:blocked].empty?

        w, h = pl[:to]
        path = @p.map_path(name)
        m = RdMapText.new(File.read(path, encoding: Encoding::UTF_8), path)
        rows = m.rows.first(h).map { |r| r.size >= w ? r[0, w] : r + fill.to_s * (w - r.size) }
        rows += [fill.to_s * w] * (h - rows.size)
        m.rows = rows
        files = { path => m.to_s }
        check = @p.scratch_bake(files)
        raise Project::Refused, "make_maps.rb refused it, nothing was written:\n#{check[:output]}" unless check[:ok]

        backup = @p.write_files(files)
        { written: [@p.rel(path)], backup: backup && @p.rel(backup), width: w, height: h }
      end.merge(bake: @p.bake)
    end

    private

    def check_version(given, now)
      return if given == now

      raise Project::Refused.new("the files were changed on disk since the list was made; make it again", 409)
    end

    def baked(name) = File.join(@p.app, "scenario", "maps", "#{name}.rdb")
    def balance_path = File.join(@p.app, "scenario", "src", "balance.json")

    def removes(name)
      [@p.map_path(name), @p.events_path(name), baked(name)].select { |f| File.exist?(f) }
    end

    # Every text a map's name can be in, and a version of them all.
    def state(name)
      g = @p.game
      raise Project::Refused.new("no map #{name}", 404) unless g["maps"].include?(name)

      texts = {}
      g["maps"].each { |m| texts[@p.map_path(m)] = File.read(@p.map_path(m), encoding: Encoding::UTF_8) }
      @p.db.events_texts.each { |m, t| texts[@p.events_path(m)] = t }
      texts[@p.game_path] = File.read(@p.game_path, encoding: Encoding::UTF_8)
      texts[balance_path] = File.read(balance_path, encoding: Encoding::UTF_8) if File.exist?(balance_path)
      { game: g, texts: texts, version: Digest::SHA256.hexdigest(texts.sort.flatten.join("\0"))[0, 16] }
    end

    # Where name is written: [{file, line, text, what, own, span: [path, from, to]}];
    # own: in name's own map text or events file (gone with it).
    def refs_to(name, st)
      out = []
      st[:game]["maps"].each do |m|
        path = @p.map_path(m)
        off = 0
        st[:texts][path].each_line.with_index(1) do |l, n|
          w = l.chomp.split(/(\s+)/)
          toks = w.reject { |x| x.match?(/\A\s*\z/) }
          at = if toks[0] == "exit" && toks[3] == name then 3
               elsif toks[0] == "edge" && toks[1] == name then 1
               end
          if at
            pos = 0
            k = -1
            w.each do |x|
              k += 1 unless x.match?(/\A\s*\z/)
              break if k == at && !x.match?(/\A\s*\z/)

              pos += x.bytesize
            end
            out << { file: @p.rel(path), line: n, text: l.strip, what: toks[0], own: m == name,
                     span: [path, off + pos, off + pos + name.bytesize] }
          end
          off += l.bytesize
        end
      end
      st[:texts].each do |path, text|
        next unless path.start_with?(File.join(@p.app, "scenario", "events", ""))

        res = Prism.parse(text)
        raise Project::Refused, "#{@p.rel(path)} does not read: #{res.errors.first.message}" unless res.success?

        lines = text.split("\n", -1)
        stack = [res.value]
        while (nd = stack.pop)
          if nd.is_a?(Prism::CallNode) && nd.receiver.nil? && %i[warp outside].include?(nd.name)
            a = nd.arguments&.arguments || []
            if a[0].is_a?(Prism::SymbolNode) && a[0].unescaped == name && a[0].value_loc
              loc = a[0].value_loc
              out << { file: @p.rel(path), line: loc.start_line, text: lines[loc.start_line - 1].to_s.strip, what: nd.name.to_s,
                       own: path == @p.events_path(name), span: [path, loc.start_offset, loc.end_offset] }
            end
          end
          stack.concat(nd.compact_child_nodes)
        end
      end
      jt = JsonText.new(st[:texts][@p.game_path])
      [%w[start map], %w[home map], %w[title_map]].each do |keys|
        node = jt.at(keys)
        next unless node && node.value == name

        out << { file: @p.rel(@p.game_path), line: jt.line_of(node), text: "#{keys.join('.')}: #{name}", what: keys[0], own: false,
                 span: [@p.game_path, node.from + 1, node.to - 1] }
      end
      out.sort_by { |r| [r[:file], r[:line]] }
    end

    # The texts with name changed to `to` everywhere it is written (the map's
    # own files under their old paths), game.json's maps and balance.json too.
    def edited_files(from, to, st)
      spans = Hash.new { |h, k| h[k] = [] }
      refs_to(from, st).each { |r| spans[r[:span][0]] << r[:span][1, 2] }
      jt = JsonText.new(st[:texts][@p.game_path])
      i = st[:game]["maps"].index(from)
      node = jt.at(["maps", i])
      spans[@p.game_path] << [node.from + 1, node.to - 1]
      files = {}
      spans.each do |path, list|
        b = st[:texts][path].b
        list.uniq.sort_by { |s| -s[0] }.each { |a, z| b[a...z] = to.b }
        files[path] = b.force_encoding(Encoding::UTF_8)
      end
      bal = balance_edit(from, to)
      files[bal[0]] = bal[1] if bal
      files
    end

    # balance.json with the keys of map's places renamed to `to` (nil:
    # dropped), or nil when it has none.
    def balance_edit(map, to)
      return nil unless File.exist?(balance_path)

      text = File.read(balance_path, encoding: Encoding::UTF_8)
      jt = JsonText.new(text)
      ex = jt.at(["expect"])
      return nil unless ex && ex.kind == :object

      mine = ex.keys.select { |k| k.start_with?("#{map}:") }
      return nil if mine.empty?

      if to
        b = text.b
        mine.map { |k| ex.items[ex.keys.index(k)].key_from }.sort.reverse_each do |at|
          b[(at + 1)...(at + 1 + map.bytesize)] = to.b
        end
        [balance_path, b.force_encoding(Encoding::UTF_8)]
      else
        d = jt.data
        mine.each { |k| d["expect"].delete(k) }
        [balance_path, jt.write(d)]
      end
    end
  end
end
