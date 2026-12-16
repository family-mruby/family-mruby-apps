# frozen_string_literal: true

# A new game on rd_engine: apps/<id> with the least that plays -- the
# manifest (rd_engine as its dependency, stage dev, the store's keys), an
# .app.rb that only starts the engine, and a scenario of one map with a
# named place, one member, a few things, two monsters, a spell, a person who
# talks, a chest and a sign. The template's text files are
# tools/rpg_editor/template/; the pictures (CC0) and the tunes are copied
# from apps/rpg_demo, so the new game stands on its own (its art/ is its
# own to add to, with art/CREDITS.md). The maps and the sheets are baked
# with the engine's tools, and the field drawn from them is the store's
# picture until a capture of the game replaces it.
require "json"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require "chunky_png"
require_relative "engine_dir"

module RpgEditor
  module NewGame
    class Refused < StandardError; end

    TEMPLATE = File.expand_path("../template", __dir__)
    ROOT = File.expand_path("../../..", __dir__)
    ENGINE_ID = "rd_engine"
    # From apps/rpg_demo (the pictures are CC0; the tunes are its own, MIT).
    COPIED = %w[
      art/world/punyworld-overworld-tileset.png
      art/characters/Warrior-Blue.png art/characters/Soldier-Blue.png
      art/monsters/m32.png art/monsters/m14.png art/monsters/Credits.txt
    ] + %w[title field battle win level inn ending].flat_map { |t| ["scenario/sounds/#{t}.fmsq", "scenario/src/music/#{t}.mml"] }
    PLACEHOLDER_AUTHOR = "your name"
    PLACEHOLDER_DESC = "An RPG made with the RPG editor"
    PLACEHOLDER_DESC_JA = "RPG エディタで作った RPG"
    ID = /\A[a-z0-9_]{1,31}\z/
    PICTURE_MAX = 65_536

    module_function

    # Makes parent/<id> and returns its path. parent defaults to apps/ of
    # this checkout; the engine is looked for beside it, then under apps/.
    # name: the English name (app_screen_name); nil or empty: one made from
    # the id (my_game -> My Game), to be put right in the settings.
    def create(id, title, name: nil, parent: File.join(ROOT, "apps"), source: File.join(ROOT, "apps", "rpg_demo"))
      id = id.to_s
      title = title.to_s.strip
      name = name.to_s.strip
      name = english_name(id) if name.empty?
      raise Refused, "the id is a-z, 0-9 and _, 1 to 31 characters (it is the app's directory and app_id)" unless id.match?(ID)
      raise Refused, "#{id} is the engine's own id" if id == ENGINE_ID
      raise Refused, "a title is needed (one line)" if title.empty? || title.match?(/[\t\r\n]/)
      raise Refused, "the English name is letters, digits, spaces and ASCII marks (one line)" unless ascii_name?(name)

      parent = File.expand_path(parent)
      dir = File.join(parent, id)
      raise Refused, "#{dir} is there already" if File.exist?(dir)
      raise Refused, "#{id} is an app in apps/ already" if File.exist?(File.join(ROOT, "apps", id))

      engine = [File.join(parent, ENGINE_ID), File.join(ROOT, "apps", ENGINE_ID)].find { |d| EngineDir.engine?(d) }
      raise Refused, "no #{ENGINE_ID} beside #{parent} or under apps/" unless engine
      missing = COPIED.reject { |f| File.file?(File.join(source, f)) }
      raise Refused, "the template copies these from #{source}, which are not there: #{missing.join(', ')}" unless missing.empty?

      eng = manifest_values(File.join(engine, "#{ENGINE_ID}.app.toml"))
      vars = { "ID" => id, "TITLE_JSON" => JSON.generate(title), "NAME_JSON" => JSON.generate(name), "CLASS" => class_name(id),
               "ENGINE_VERSION" => eng["app_version"], "MIN_OS" => eng["app_min_os"] }
      begin
        FileUtils.mkdir_p(dir)
        Dir.glob("**/*", File::FNM_DOTMATCH, base: TEMPLATE).sort.each do |rel|
          src = File.join(TEMPLATE, rel)
          next if File.directory?(src) || File.basename(rel).start_with?(".")

          dest = File.join(dir, rel)
          FileUtils.mkdir_p(File.dirname(dest))
          File.write(dest, fill(File.read(src, encoding: Encoding::UTF_8), vars))
        end
        COPIED.each do |rel|
          dest = File.join(dir, rel)
          FileUtils.mkdir_p(File.dirname(dest))
          FileUtils.cp(File.join(source, rel), dest)
        end
        File.write(File.join(dir, "#{id}.app.toml"), toml(vars))
        File.write(File.join(dir, "#{id}.app.rb"), app_rb(vars))
        bake(engine, dir)
        picture(engine, dir, id)
      rescue StandardError
        FileUtils.rm_rf(dir)
        raise
      end
      dir
    end

    def fill(text, vars) = text.gsub(/\{\{(\w+)\}\}/) { vars.fetch(Regexp.last_match(1)) }

    # my_game -> My Game: a stand-in English name.
    def english_name(id)
      id.split("_").reject(&:empty?).map { |w| w[0].upcase + w[1..] }.join(" ")
    end

    # Printable ASCII, one line, not empty: what the store's English list shows.
    def ascii_name?(name) = name.match?(/\A[\x20-\x7e]+\z/) && !name.strip.empty?

    # my_game -> MyGameApp (a leading digit gets Game in front).
    def class_name(id)
      base = id.split("_").reject(&:empty?).map { |w| w[0].upcase + w[1..] }.join
      base = "Game#{base}" unless base.match?(/\A[A-Z]/)
      "#{base}App"
    end

    # `key = "value"` lines of a manifest (enough for app_version, app_min_os).
    def manifest_values(path)
      File.readlines(path, encoding: Encoding::UTF_8).filter_map do |l|
        m = l.match(/\A(\w+)\s*=\s*"([^"]*)"/) and [m[1], m[2]]
      end.to_h
    end

    def toml(v)
      <<~TOML
        app_handle_name = "#{v['ID']}"
        app_screen_name = #{v['NAME_JSON']}
        app_screen_name_ja = #{v['TITLE_JSON']}
        default_window_mode = "fullscreen"
        large_memory = 1
        # Map events are compiled (eval) as the party enters a map: the compiler
        # recurses on the C stack, more than the default 16 KB holds.
        task_stack_kb = 32

        # Keys the store reads.
        app_id = "#{v['ID']}"
        app_version = "0.1.0"
        app_author = "#{PLACEHOLDER_AUTHOR}"
        app_description = "#{PLACEHOLDER_DESC}"
        app_description_ja = "#{PLACEHOLDER_DESC_JA}"
        app_category = "game"
        app_env = ["modern"]
        app_min_width = 426
        app_min_height = 240
        app_requires = ["#{ENGINE_ID}"]
        app_requires_min = { #{ENGINE_ID} = "#{v['ENGINE_VERSION']}" }
        app_min_os = "#{v['MIN_OS']}"
        app_license = "MIT"
        # Being made: a store lists it only with Show apps in development on. To offer
        # it, take this line out (and app_min_os as rd_engine's says).
        stage = "dev"
        # The engine is #{ENGINE_ID} (app_requires); scenario/src/ and art/ stay on the PC.
        app_files = ["scenario/game.json", "scenario/members.json", "scenario/monsters.json", "scenario/items.json", "scenario/spells.json", "scenario/maps/", "scenario/gfx/", "scenario/events/", "scenario/sounds/"]
      TOML
    end

    def app_rb(v)
      <<~RUBY
        # #{v['ID']}: an RPG on the RPG engine.
        #
        # The engine is the app #{ENGINE_ID} (installed with this one, app_requires);
        # this game is its story, maps and pictures, in scenario/.
        begin
          require "/app/usr/#{ENGINE_ID}/#{ENGINE_ID}"
        rescue LoadError
          raise "Needs the RPG engine (#{ENGINE_ID}). Install it from App Store."
        end

        class #{v['CLASS']} < RdGameApp
        end
      RUBY
    end

    def bake(engine, dir)
      %w[make_maps.rb bake_gfx.rb].each do |tool|
        out, st = Open3.capture2e(RbConfig.ruby, File.join(engine, "tools", tool), dir)
        raise Refused, "#{tool} failed on the template:\n#{out}" unless st.success?
      end
    end

    # The field as the bake draws it (make_maps.rb --preview), the store's
    # picture until a capture replaces it.
    def picture(engine, dir, id)
      Dir.mktmpdir("rpg_new_game") do |tmp|
        out, st = Open3.capture2e(RbConfig.ruby, File.join(engine, "tools", "make_maps.rb"), dir, "--preview", tmp)
        raise Refused, "make_maps.rb --preview failed:\n#{out}" unless st.success?

        img = ChunkyPNG::Image.from_file(File.join(tmp, "field.png"))
        path = File.join(dir, "#{id}.png")
        img.save(path, :best_compression)
        img.crop(0, 0, [img.width, 320].min, [img.height, 192].min).save(path, :best_compression) if File.size(path) > PICTURE_MAX
      end
    end
  end
end
