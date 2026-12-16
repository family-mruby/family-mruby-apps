# frozen_string_literal: true

# Renaming the events' own names everywhere they are written: a flag, a var
# (vars[:v]), a record of one event (me.self[:a]), and a named place of a
# map. The database's things (items, spells, monsters, members) are
# Database#rename's; this is the same two steps for the rest:
#
#   r = RpgEditor::Rename.new(project)
#   r.plan(kind, from, to)              # {edits: [{file, line, before, after, where}], notes, version}
#   r.run(kind, from, to, version)      # written, when nothing changed on disk since the plan
#
# kind and from:
#   flag   a flag's name            set/clear :f, flags[:f], person gone:/appear: :f
#   var    a var's name             vars[:v] (read, written, += -=, = number ...)
#   self   "<map>:<line>:<name>"    me.self[:a] inside that one thing (Refs::Record's name)
#   place  "<map>:<name>"           the place line of the map's text, every exit and
#                                   edge to it (any map's text), every warp and
#                                   outside to it (any events file)
#   method a method's name          its def in common.rb and every call of it
#                                   (name args, name(args), a bare name;
#                                   any events file, common.rb too)
# Only names written as plain symbols are found (a name made at run time,
# flags[x], is not a use and is not changed). A save keeps the old names:
# a flag, var or record of an old save under the old name reads as never
# set. A renamed place needs baking again (the baked maps keep the names
# that warp and outside look up).
require "digest"
require "prism"
require_relative "refs"
require_relative "event_script"

module RpgEditor
  class Rename
    KINDS = %w[flag var self place method].freeze
    NAME = /\A[a-z_][a-z0-9_]*\z/

    def initialize(project)
      @p = project
    end

    def plan(kind, from, to)
      pl = make(kind.to_s, from.to_s, to.to_s)
      { kind: kind, from: from, to: to, edits: pl[:edits], notes: pl[:notes], version: pl[:version] }
    end

    def run(kind, from, to, version)
      @p.lock.synchronize do
        pl = make(kind.to_s, from.to_s, to.to_s)
        if version != pl[:version]
          raise Project::Refused.new("the files were changed on disk since the list was made; make it again", 409)
        end

        evdir = File.join(@p.app, "scenario", "events")
        if kind.to_s == "place"
          # The maps' texts and the events change together: every way to a
          # place must still find it, with both as they would be written.
          ev = pl[:files].select { |f, _| f.start_with?(evdir) }.transform_keys { |f| File.basename(f, ".rb") }
          mp = pl[:files].reject { |f, _| f.start_with?(evdir) }.transform_keys { |f| File.basename(f, ".txt") }
          places = Places.new(@p, maps: mp, events: ev)
          bad = places.names.flat_map { |m| places.check(m)[:errors] }.uniq
          raise Project::Refused, "nothing was written:\n#{bad.join("\n")}" unless bad.empty?
        else
          pl[:files].each do |path, text|
            @p.events.verify(File.basename(path, ".rb"), text, [])
          end
        end
        backup = @p.write_files(pl[:files])
        { written: pl[:files].keys.map { |f| @p.rel(f) }, backup: backup && @p.rel(backup), edits: pl[:edits].size }
      end
    end

    private

    def events_texts = @p.db.events_texts

    def map_texts
      Dir[File.join(@p.app, "scenario", "src", "maps", "*.txt")].sort.to_h do |f|
        [File.basename(f, ".txt"), File.read(f, encoding: Encoding::UTF_8)]
      end
    end

    def make(kind, from, to)
      raise Project::Refused, "no kind #{kind} (one of #{KINDS.join(', ')})" unless KINDS.include?(kind)
      ok = kind == "method" ? to.match?(EventScript::DEF_NAME) : to.match?(NAME)
      raise Project::Refused, "#{to.inspect}: a name is a-z, 0-9 and _ (not a digit first)" unless ok

      ev = events_texts
      maps = map_texts
      edits = Hash.new { |h, k| h[k] = [] } # path => [[from, to, where]] (byte offsets)
      notes = []
      case kind
      when "flag", "var", "self" then records(kind, from, to, ev, edits, notes)
      when "place" then place(from, to, ev, maps, edits, notes)
      when "method" then rename_method(from, to, ev, edits, notes)
      end
      raise Project::Refused.new("#{kind} #{from} is used nowhere", 404) if edits.empty?

      old = {}
      ev.each { |m, t| old[@p.events_path(m)] = t }
      maps.each { |m, t| old[@p.map_path(m)] = t }
      files = {}
      list = []
      edits.each do |path, spans|
        b = old[path].b
        spans.sort_by { |s| -s[0] }.each { |a, z, _| b[a...z] = to.b }
        text = b.force_encoding(Encoding::UTF_8)
        files[path] = text
        before = old[path].split("\n", -1)
        after = text.split("\n", -1)
        before.each_index do |n|
          next if before[n] == after[n]

          where = spans.find { |a, _, _| old[path].byteslice(0, a).count("\n") == n }&.last
          list << { file: @p.rel(path), line: n + 1, before: before[n].strip, after: after[n].to_s.strip, where: where.to_s }
        end
      end
      vtext = ev.sort.flatten.join("\0") + "\0\0" + maps.sort.flatten.join("\0")
      { files: files, edits: list.sort_by { |e| [e[:file], e[:line]] }, notes: notes,
        version: Digest::SHA256.hexdigest(vtext)[0, 16] }
    end

    # --- flags, vars, me.self -------------------------------------------------

    def records(kind, from, to, ev, edits, notes)
      all = Refs.new(@p.app, data: {}, events: ev).records
      names = all.select { |r| r.kind == kind }.map(&:name)
      if kind == "self"
        map, line, name = from.split(":", 3)
        raise Project::Refused, "a record is <map>:<line>:<name>, not #{from.inspect}" unless map && line && name
        raise Project::Refused, "#{to} is already a record of that thing" if names.include?("#{map}:#{line}:#{to}")
        raise Project::Refused, "the new name is the same" if name == to

        list = { map => ev[map] }.compact
      else
        raise Project::Refused, "#{to} is already a #{kind}" if names.include?(to)
        raise Project::Refused, "the new name is the same" if from == to

        list = ev
      end
      list.each do |m, text|
        res = Prism.parse(text)
        raise Project::Refused, "events/#{m}.rb does not read: #{res.errors.first.message}" unless res.success?

        v = Refs::RecordsVisitor.new(@p.events_path(m), m)
        res.value.accept(v)
        v.spots.each do |k, n, sym_from, sym_to, line|
          next unless k == kind && n == from

          edits[@p.events_path(m)] << [sym_from, sym_to, "#{kind} line #{line}"]
        end
      end
      notes << "old saves keep the old name: there #{to} starts unset (false / 0 / nil)"
    end

    # --- common.rb's methods --------------------------------------------------

    def rename_method(from, to, ev, edits, notes)
      defs = EventScript.methods_of(ev["common"].to_s)
      raise Project::Refused.new("common.rb has no method #{from}", 404) unless defs.key?(from)
      raise Project::Refused, "the new name is the same" if from == to
      raise Project::Refused, "common.rb has a method #{to} already" if defs.key?(to)
      raise Project::Refused, "#{to} is a word of the events (#{to} ...)" if EventScript::WORDS.include?(to)

      ev.each do |m, text|
        res = Prism.parse(text)
        raise Project::Refused, "events/#{m}.rb does not read: #{res.errors.first.message}" unless res.success?

        stack = [res.value]
        while (n = stack.pop)
          if m == "common" && n.is_a?(Prism::DefNode) && n.receiver.nil? && n.name.to_s == from
            loc = n.name_loc
            edits[@p.events_path(m)] << [loc.start_offset, loc.end_offset, "def (line #{loc.start_line})"]
          elsif n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name.to_s == from && n.message_loc
            loc = n.message_loc
            edits[@p.events_path(m)] << [loc.start_offset, loc.end_offset, "call (line #{loc.start_line})"]
          end
          stack.concat(n.compact_child_nodes)
        end
      end
      notes << "a call written another way (send(:#{from}), a name made at run time) is not found"
    end

    # --- named places --------------------------------------------------------

    def place(from, to, ev, maps, edits, notes)
      map, name = from.split(":", 2)
      raise Project::Refused, "a place is <map>:<name>, not #{from.inspect}" unless map && name && maps[map]
      raise Project::Refused, "the new name is the same" if name == to

      own = RdMapText.new(maps[map], @p.map_path(map)).places.map(&:name)
      raise Project::Refused.new("#{map} has no place #{name}", 404) unless own.include?(name)
      raise Project::Refused, "#{map} has a place #{to} already" if own.include?(to)

      maps.each do |m, text|
        off = 0
        text.each_line do |l|
          w = l.chomp.split(/(\s+)/)  # words and the spaces between, so offsets stay
          toks = w.reject { |x| x.match?(/\A\s*\z/) }
          at = nil
          if m == map && toks[0] == "place" && toks[1] == name then at = 1
          elsif toks[0] == "exit" && toks[3] == map && toks[4] == name then at = 4
          elsif toks[0] == "edge" && toks[1] == map && toks[2] == name then at = 2
          end
          if at
            pos = 0
            k = -1
            w.each do |x|
              k += 1 unless x.match?(/\A\s*\z/)
              break if k == at && !x.match?(/\A\s*\z/)

              pos += x.bytesize
            end
            edits[@p.map_path(m)] << [off + pos, off + pos + name.bytesize, "#{toks[0]} (#{m}.txt)"]
          end
          off += l.bytesize
        end
      end
      ev.each do |m, text|
        res = Prism.parse(text)
        raise Project::Refused, "events/#{m}.rb does not read: #{res.errors.first.message}" unless res.success?

        stack = [res.value]
        while (n = stack.pop)
          if n.is_a?(Prism::CallNode) && n.receiver.nil? && %i[warp outside].include?(n.name)
            a = n.arguments&.arguments || []
            if a[0].is_a?(Prism::SymbolNode) && a[0].unescaped == map && a[1].is_a?(Prism::SymbolNode) &&
               a[1].unescaped == name && a[1].value_loc
              loc = a[1].value_loc
              edits[@p.events_path(m)] << [loc.start_offset, loc.end_offset, "#{n.name} (line #{loc.start_line})"]
            end
          end
          stack.concat(n.compact_child_nodes)
        end
      end
      notes << "bake again (焼く) afterwards: the baked maps keep the names warp and outside look up"
    end
  end
end
