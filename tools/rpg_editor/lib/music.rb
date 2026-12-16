# frozen_string_literal: true

# The game's tunes: which tune each map plays (the `music` line of its
# events file), the tunes the engine plays by name (contract.md 2: title,
# battle, boss, win, level, inn, ending), and tunes copied in from another
# game of the same checkout (its scenario/sounds/<name>.fmsq and, when it
# has one, src/music/<name>.mml, so make_music.rb makes the same tune).
#
#   mu = RpgEditor::Music.new(project)
#   mu.read                                  # {tunes, scenes, maps, games, version}
#   mu.set_map(map, name, version)           # name nil: the map plays none
#   mu.copy(game, tune, to, version)         # game: an id beside this one, or this one;
#                                            # to: the name here (a scene's name puts it there)
#
# Nothing is played here (no preview).
require "digest"
require "json"
require_relative "event_script"

module RpgEditor
  class Music
    SCENES = %w[title battle boss win level inn ending].freeze
    NAME = /\A[a-z][a-z0-9_]{0,23}\z/

    def initialize(project)
      @p = project
    end

    def read
      ev = @p.db.events_texts
      maps = @p.game["maps"].map do |m|
        o = music_object(ev[m].to_s)
        { map: m, music: o && o[:model]["name"] }
      end
      { tunes: tunes(@p.app), scenes: SCENES.map { |s| { name: s, present: tunes(@p.app).include?(s) } },
        maps: maps, games: games, version: version }
    end

    def set_map(map, name, given)
      @p.check_map_name(map)
      name = name.to_s.empty? ? nil : name.to_s
      raise Project::Refused, "no tune scenario/sounds/#{name}.fmsq" if name && !tunes(@p.app).include?(name)

      @p.lock.synchronize do
        check_version(given)
        path = @p.events_path(map)
        text = File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : ""
        es = EventScript.new(text)
        o = music_object(text)
        return { written: [] } if (o && o[:model]["name"]) == name

        change = if o then { "index" => o[:index], "model" => name && { "kind" => "music", "name" => name } }
                 else { "index" => nil, "model" => { "kind" => "music", "name" => name } }
                 end
        new_text = es.write([change])
        @p.events.verify(map, new_text, [change].select { |c| c["model"] })
        backup = @p.write_files(path => new_text)
        { written: [@p.rel(path)], backup: backup && @p.rel(backup) }
      end
    end

    def copy(game, tune, to, given)
      src = game.to_s.empty? || game.to_s == @p.id ? @p.app : other(game.to_s)
      tune = tune.to_s
      to = to.to_s
      raise Project::Refused, "#{game} has no tune #{tune}" unless tunes(src).include?(tune)
      raise Project::Refused, "a tune's name is a-z, 0-9 and _, starting with a letter (24 at most)" unless to.match?(NAME)
      raise Project::Refused, "that is the same tune" if src == @p.app && tune == to

      @p.lock.synchronize do
        check_version(given)
        files = { sound(@p.app, to) => File.binread(sound(src, tune)) }
        mml = File.join(src, "scenario", "src", "music", "#{tune}.mml")
        dest_mml = File.join(@p.app, "scenario", "src", "music", "#{to}.mml")
        if File.exist?(mml)
          files[dest_mml] = File.binread(mml)
        elsif File.exist?(dest_mml)
          files[dest_mml] = nil # the old score would make the old tune again
        end
        replaced = tunes(@p.app).include?(to)
        backup = @p.write_files(files)
        { written: files.compact.keys.map { |f| @p.rel(f) }, removed: files.select { |_, v| v.nil? }.keys.map { |f| @p.rel(f) },
          replaced: replaced, backup: backup && @p.rel(backup) }
      end
    end

    private

    def sound(app, name) = File.join(app, "scenario", "sounds", "#{name}.fmsq")
    def tunes(app) = Dir[File.join(app, "scenario", "sounds", "*.fmsq")].map { |f| File.basename(f, ".fmsq") }.sort

    # The other games beside this one and under apps/ (an engine has no
    # scenario/): [{id, tunes}].
    def games
      dirs = [File.dirname(@p.app), File.join(@p.root, "apps")].uniq
      dirs.flat_map { |d| Dir[File.join(d, "*", "scenario", "sounds")] }
          .map { |s| File.expand_path("../..", s) }.uniq
          .reject { |a| a == @p.app }
          .map { |a| { id: File.basename(a), tunes: tunes(a) } }
          .reject { |g| g[:tunes].empty? }.uniq { |g| g[:id] }.sort_by { |g| g[:id] }
    end

    def other(id)
      raise Project::Refused, "a game's id is a-z, 0-9 and _" unless id.match?(/\A[a-z0-9_]+\z/)

      [File.dirname(@p.app), File.join(@p.root, "apps")].map { |d| File.join(d, id) }
                                                        .find { |a| File.directory?(File.join(a, "scenario", "sounds")) } ||
        raise(Project::Refused.new("no game #{id} with tunes beside this one or in apps/", 404))
    end

    def music_object(text)
      EventScript.new(text).objects.find { |o| o[:kind] == "music" }
    rescue EventScript::Invalid
      nil
    end

    def version
      parts = Dir[File.join(@p.app, "scenario", "sounds", "*.fmsq")].sort.map { |f| "#{File.basename(f)}:#{Digest::SHA256.file(f).hexdigest}" }
      parts += @p.db.events_texts.sort.flatten
      Digest::SHA256.hexdigest(parts.join("\0"))[0, 16]
    end

    def check_version(given)
      return if given == version

      raise Project::Refused.new("the tunes or the events changed on disk since they were read; read them again", 409)
    end
  end
end
