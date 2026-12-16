# frozen_string_literal: true

# The game's places and the ways between them: each map's named places
# (place NAME X Y [DIR] in scenario/src/maps/<map>.txt), and every
# destination that leads somewhere -- the exits and the edge of the maps,
# the warps in the events and each map's way outside -- with the square it
# lands on (a name looked up on its map).
#
#   pl = RpgEditor::Places.new(project, maps: {name => text}, events: {name => text})
#   pl.places      # {map => [{name, x, y, dir, line}]}
#   pl.links       # [{kind, from, x, y, label, index, line, map, place, tx, ty, dir, to: [x, y, dir] or nil}]
#   pl.check(map)  # {errors: [...], warnings: [...]} about that map's files
#
# maps / events: texts to use instead of the files (what is about to be
# written). The checks before a save:
#   stopped   a destination on no map, a name the map does not have, a
#             square outside the map
#   told      a destination one cannot stand on (an exit's or the edge's is
#             stopped by make_maps.rb), a chest tile with no `chest at:` on
#             it and a `chest at:` not on a chest tile, a person where one
#             cannot stand, a person or a search no one can reach (from a
#             square beside it, or across a shop counter), a step where one
#             cannot step, two people of one id on a map (they share the
#             event's records: me.self, me.first_time?), a step on an exit
#             (the exit goes first). A door or locked door that is an exit
#             counts as a square one stands on: what is put there, or a
#             way that lands there, is meant.
require "json"
require_relative "event_script"

module RpgEditor
  class Places
    def initialize(project, maps: {}, events: {})
      @p = project
      @map_texts = maps
      @event_texts = events
      @maps = {}
      @events = {}
    end

    def names = @names ||= @p.game["maps"]

    def map(name)
      @maps[name] ||= begin
        text = @map_texts[name] || File.read(@p.map_path(name), encoding: Encoding::UTF_8)
        RdMapText.new(text, @p.map_path(name))
      end
    end

    # The events file's objects ([] when it has none or does not read).
    def objects(name)
      @events[name] ||= begin
        path = @p.events_path(name)
        text = @event_texts[name] || (File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : "")
        EventScript.new(text).objects
      rescue EventScript::Invalid
        []
      end
    end

    def places = @places ||= names.to_h { |m| [m, map(m).places.map(&:to_h)] }

    # Every map's size, tile set and places (for the screen's lists).
    def maps
      names.to_h do |m|
        t = map(m)
        [m, { width: t.width, height: t.height, tiles: t.tiles, places: places[m] }]
      end
    end

    def links
      @links ||= names.flat_map do |m|
        t = map(m)
        out = t.exits.map do |e|
          link("exit", m, e.x, e.y, "exit (#{e.x}, #{e.y})", e.map, e.place, e.tx, e.ty, e.dir, line: e.line)
        end
        if (e = t.edge)
          out << link("edge", m, nil, nil, "edge", e.map, e.place, e.tx, e.ty, e.dir, line: e.line)
        end
        objects(m).each do |o|
          md = o[:model]
          if md["kind"] == "outside"
            out << link("outside", m, nil, nil, "outside", md["map"], md["place"], md["x"], md["y"], md["dir"],
                        index: o[:index], line: o[:line])
          end
          each_block(md["body"]) do |b|
            next unless b["t"] == "warp"

            label = o[:label] == o[:kind] ? o[:kind] : "#{o[:kind]} #{o[:label]}"
            out << link("warp", m, o[:x], o[:y], "#{label} (#{o[:x]}, #{o[:y]}): warp", b["map"], b["place"], b["x"], b["y"],
                        b["dir"], index: o[:index], line: o[:line])
          end
        end
        out
      end
    end

    # What a save of map's files (its map text and its events) must not do,
    # and what it is told.
    def check(name)
      errors = []
      warnings = []
      links.each do |l|
        mine = l[:from] == name
        next unless mine || l[:map] == name

        where = "#{l[:from]}: #{l[:label]}"
        if !names.include?(l[:map])
          errors << "#{where}: no map #{l[:map]}" if mine
        elsif l[:place] && l[:to].nil?
          errors << "#{where}: #{l[:map]} has no place #{l[:place]}"
        elsif l[:to] && !inside?(l[:map], l[:to][0], l[:to][1])
          errors << "#{where}: #{l[:map]} (#{l[:to][0]}, #{l[:to][1]}) is outside the map" if mine
        elsif mine && l[:to] && !standable?(l[:map], l[:to][0], l[:to][1])
          warnings << "#{where}: #{dest_text(l)} cannot be stood on"
        end
      end
      warnings.concat(object_warnings(name))
      { errors: errors.uniq, warnings: warnings.uniq }
    end

    # Each place's uses: {"map:name" => [link, ...]}.
    def uses
      links.select { |l| l[:place] }.group_by { |l| "#{l[:map]}:#{l[:place]}" }
    end

    def walk_of(name, x, y)
      t = map(name)
      c = t.rows[y]&.[](x)
      return nil if c.nil? || x.negative? || y.negative?

      @p.tiles(t.tiles).set[:entries][c]&.walk
    end

    private

    def link(kind, from, x, y, label, to_map, place, tx, ty, dir, index: nil, line: nil)
      to = nil
      if names.include?(to_map)
        if place
          pl = places[to_map].find { |q| q[:name] == place }
          to = pl && [pl[:x], pl[:y], dir || pl[:dir]]
        elsif tx && ty
          to = [tx, ty, dir]
        end
      end
      { kind: kind, from: from, x: x, y: y, label: label, index: index, line: line,
        map: to_map, place: place, tx: tx, ty: ty, dir: dir, to: to }
    end

    def dest_text(l) = l[:place] ? "#{l[:map]} #{l[:place]} (#{l[:to][0]}, #{l[:to][1]})" : "#{l[:map]} (#{l[:to][0]}, #{l[:to][1]})"

    def inside?(name, x, y)
      t = map(name)
      x.between?(0, t.width - 1) && y.between?(0, t.height - 1)
    end

    def standable?(name, x, y) = walk_here(name, x, y) == "walk"

    # The square's walk as the checks see it: a door or a locked door that
    # is an exit of the map counts as walk (the party goes in through it;
    # one put there, or a way that lands there, is meant).
    def walk_here(name, x, y)
      w = walk_of(name, x, y)
      return "walk" if %w[door lock].include?(w) && exit_at?(name, x, y)

      w
    end

    def exit_at?(name, x, y) = map(name).exits.any? { |e| e.x == x && e.y == y }

    # Faced from a square beside it, or across a counter beside it.
    def reachable?(name, x, y)
      [[0, 1], [0, -1], [1, 0], [-1, 0]].any? do |dx, dy|
        w = walk_here(name, x + dx, y + dy)
        w == "walk" || (w == "counter" && walk_here(name, x + dx * 2, y + dy * 2) == "walk")
      end
    end

    def object_warnings(name)
      out = []
      chests = []
      objects(name).each do |o|
        next unless %w[person chest search step].include?(o[:kind]) && o[:x] && o[:y]

        x = o[:x]
        y = o[:y]
        where = "#{name}: #{o[:kind]} #{o[:label]} (#{x}, #{y})"
        w = walk_here(name, x, y)
        case o[:kind]
        when "chest"
          chests << [x, y]
          out << "#{where}: not on a chest tile" unless w == "chest"
        when "person"
          if w != "walk" then out << "#{where}: stands where one cannot stand"
          elsif !reachable?(name, x, y) then out << "#{where}: no one can come beside it to talk"
          end
        when "search"
          out << "#{where}: no one can come beside it to search" unless w == "walk" || reachable?(name, x, y)
        when "step"
          if w != "walk" then out << "#{where}: on a square one cannot step on"
          elsif exit_at?(name, x, y) then out << "#{where}: on an exit, which is taken first: the step never runs"
          end
        end
      end
      ids = objects(name).select { |o| o[:kind] == "person" }.map { |o| o[:label] }
      ids.tally.each do |id, n|
        next if n < 2

        out << "#{name}: #{n} people are person :#{id}: they share their records (me.self, me.first_time?); give each its own id"
      end
      t = map(name)
      t.rows.each_with_index do |row, y|
        row.each_char.with_index do |c, x|
          next unless walk_of(name, x, y) == "chest" && !chests.include?([x, y])

          out << "#{name}: the chest tile #{c} at (#{x}, #{y}) has no chest at: [#{x}, #{y}]"
        end
      end
      out
    end

    def each_block(list, &blk)
      Array(list).each do |b|
        blk.call(b)
        each_block(b["then"], &blk)
        each_block(b["else"], &blk)
        Array(b["elifs"]).each { |e| each_block(e["body"], &blk) }
        Array(b["whens"]).each { |w| each_block(w["body"], &blk) }
      end
    end
  end
end
