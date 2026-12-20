# Copies the apps that left the firmware image back out of the firmware's own
# tree (fmruby-core flash/, the copy the browser build and the simulator
# still carry) into apps/<id>/, the way the store installs them.
#
# The firmware's tree is the original: fix an app there, then run
#
#   FMRB_CORE=/path/to/fmruby-core rake from_core          # rewrite apps/<id>/
#   FMRB_CORE=/path/to/fmruby-core rake from_core:check    # say what would change
#
# or `ruby tools/from_core.rb [--check] [--core DIR] [id ...]`.
#
# What it does to each app (the table below says which files and paths):
#
# - The main script and its .app.toml are renamed to <id>.app.<ext>; the rest
#   of the app's folder, and the shared files it takes along (MIDI songs,
#   sprites, voices), go under apps/<id>/.
# - Every path that names where an app lived on the firmware's tree
#   (/app/game/rpg_demo, /app/demo/piano.app.rb, ...) becomes the place the
#   store installs it, /app/usr/<id>/, in all text files; then the app's own
#   replacements (`subst`) are applied first, for the shared files.
# - A launcher icon is renamed to <id>_icon.icon/.png: the store uses <id>.png
#   for the shop picture.
# - The .app.toml keeps the store's keys: everything from the line
#   "# Keys the store reads." on in the existing apps/<id>/<id>.app.toml stays
#   as it is (version, description, app_files, ...). A new app needs that
#   block written by hand once.
# - Files only the store has (the shop picture, a README, the
#   `keep` list) are left alone. A file the copy does not produce and nobody
#   listed is reported, not deleted.
#
# Comments must be ASCII in this public repository. The copy does not
# translate: it stops when a comment it would write is not ASCII, and the
# comment is to be fixed in the firmware's tree.

require "fileutils"
require "optparse"
require "tmpdir"

module FromCore
  STORE_MARK = "# Keys the store reads."

  # id => where it lives under flash/app and what goes with it.
  #   script: the main script (an app of one file), relative to flash/app
  #   dir:    the app's folder, relative to flash/app; the main script in it
  #           is <basename of dir>.app.<ext>
  #   files:  [source relative to flash/, destination in the app]; a source
  #           ending in / is a folder (its files, recursively), a destination
  #           "" puts them at the top of the app
  #   skip:   files of `dir` not to copy (globs, relative to dir)
  #   icon:   the launcher icon without .icon/.png, relative to flash/app
  #   subst:  [from, to] replacements, applied before the common ones
  #   keep:   files only the store has, besides <id>.png
  # Apps that left the firmware's tree altogether (body_sound, stackchan,
  # stackchan_remote, walk_scroller) are not here: apps/<id>/ is the original.
  # rpg_demo is not here either: apps/rpg_demo/ is the original now (its
  # story only, on the rd_engine app), a game other than the firmware's own
  # game/rpg_demo, and a copy from there would overwrite it.
  APPS = {
    "smf_player" => { script: "tool/smf_player.app.rb",
                      files: [["usr/share/sounds/midi/", "midi"]], keep: ["midi/CREDITS.md"],
                      subst: [["/usr/share/sounds/midi", "/app/usr/smf_player/midi"]] },
    "midi_apu" => { script: "demo/midi_apu.app.rb",
                    files: [["app/game/rpg_demo/bgm.fmsq", "bgm.fmsq"],
                            ["usr/share/sounds/midi/joplin_entertainer.mid", "joplin_entertainer.mid"],
                            ["usr/share/sounds/midi/scale.mid", "scale.mid"]],
                    keep: ["CREDITS.md"],
                    subst: [["/app/game/rpg_demo/bgm.fmsq", "/app/usr/midi_apu/bgm.fmsq"],
                            ["(/app/tool/smf_player)", "(smf_player in the store)"],
                            ["/usr/share/sounds/midi", "/app/usr/midi_apu"]] },
    "piano" => { script: "demo/piano.app.rb" },
    "weather" => { script: "demo/weather.app.rb" },
    "i2c_kbd" => { script: "demo/i2c_kbd.app.rb" },
    "led_matrix" => { script: "demo/led_matrix.app.rb" },
    # Body Sound left the firmware's tree (it is the store's own now); its
    # sample settings stay here beside IMU Graph, which reads them too.
    "imu_graph" => { script: "demo/imu_graph.app.rb", keep: ["body_sound.toml"],
                     subst: [["#   /home/body_sound.toml (Body Sound's settings; a sample comes with both\n" \
                              "#   apps in the store) names them",
                              "#   /home/body_sound.toml (else /app/usr/imu_graph/body_sound.toml, shared with Body\n" \
                              "#   Sound) names them"],
                             ['CONF_FILES = ["/home/body_sound.toml"]',
                              'CONF_FILES = ["/home/body_sound.toml", "/app/usr/imu_graph/body_sound.toml"]']] },
    "shooter" => { script: "game/shooter.app.rb",
                   files: [["usr/share/sprites/shooter/", "sprites"]],
                   subst: [["/usr/share/sprites/shooter", "/app/usr/shooter/sprites"]] },
    "raycaster" => { script: "game/raycaster.app.rb" },
    "robo_explorer" => { dir: "game/robo_explorer" },
    "othello" => { dir: "game/othello", icon: "test/othello" },
    "board" => { dir: "game/board", icon: "game/board/board" },
    # The 1280x720 table's sheets are not read on a board; the 640x360
    # spectators' rotated river (large/tiles_river_r*) is.
    "mahjong" => { dir: "game/mahjong", icon: "game/mahjong/mahjong",
                   skip: ["large/README.md", "large/tiles_hand2_*", "large/tiles_river2_*",
                          "large/tiles_side.png"],
                   files: [["usr/share/sounds/voice/mahjong/default/", "voice"]],
                   subst: [["/usr/share/sounds/voice/mahjong/default", "/app/usr/mahjong/voice"]] },
    "basic_shoot" => { script: "basic/sample_11_shoot.app.bas" },
    "basic_music" => { script: "basic/sample_13_music.app.bas" },
    "ai_helper" => { script: "modern/ai_helper.app.rb", files: [["app/modern/ai_helper/", ""]] },
    "chat" => { script: "modern/chat.app.rb", files: [["app/modern/chat/", ""]], icon: "modern/chat" },
    "kamon" => { script: "demo/kamon.app.rb" },
    # The two talk samples keep their keys in a fence; it becomes the sidecar.
    "talk_board" => { script: "demo/talk_board.app.rb" },
    "talk_client" => { script: "demo/talk_client.app.rb" },
    "imu" => { script: "modern/imu.app.rb" },
    "mic_spectrum" => { script: "modern/mic_spectrum.app.rb" },
    "video_play" => { script: "modern/video_play.app.rb" },
  }.freeze

  TEXT_EXTS = %w[.rb .py .toml .json .md .bas .lua .txt].freeze
  COMMENTED = %w[.rb .py .toml].freeze

  class Error < StandardError; end

  # The places the apps had on the firmware's tree, longest first, so that
  # /app/modern/ai_helper.app.rb is replaced before /app/modern/ai_helper.
  def self.common_subst
    APPS.flat_map do |id, a|
      if a[:script]
        ext = File.extname(a[:script])
        # A folder of its parts next to the script (modern/chat/) is the
        # app's folder now.
        parts = (a[:files] || []).select { |from, to| to.empty? && from =~ %r{\Aapp/.+/\z} }
        [["/app/#{a[:script]}", "/app/usr/#{id}/#{id}.app#{ext}"]] +
          parts.map { |from, _| ["/#{from.chomp('/')}", "/app/usr/#{id}"] }
      else
        [["/app/#{a[:dir]}", "/app/usr/#{id}"]]
      end
    end.sort_by { |from, _| -from.size }
  end

  # { destination in the app => [source path, text?] } for one app.
  def self.plan(core, id)
    a = APPS.fetch(id) { raise Error, "#{id}: not in the table (tools/from_core.rb)" }
    app = File.join(core, "flash", "app")
    out = {}
    icon_files = a[:icon] ? %w[.icon .png].map { |e| File.join(app, a[:icon] + e) } : []

    if a[:script]
      src = File.join(app, a[:script])
      ext = File.extname(src)
      out["#{id}.app#{ext}"] = src
      toml = src.sub(/#{Regexp.escape(ext)}\z/, ".toml")
      # No sidecar: the keys are in a fence at the top of the script, which
      # convert turns into the sidecar (the store wants the keys there only).
      out["#{id}.app.toml"] = File.file?(toml) ? toml : src
    else
      dir = File.join(app, a[:dir])
      raise Error, "#{id}: #{dir} is not a folder" unless File.directory?(dir)
      base = File.basename(dir)
      Dir.glob("**/*", base: dir).sort.each do |rel|
        path = File.join(dir, rel)
        next unless File.file?(path)
        next if (a[:skip] || []).any? { |g| File.fnmatch?(g, rel, File::FNM_PATHNAME) }
        next if icon_files.include?(path)
        dest = rel.sub(/\A#{Regexp.escape(base)}\.app\./, "#{id}.app.")
        out[dest] = path
      end
    end

    (a[:files] || []).each do |from, to|
      src = File.join(core, "flash", from)
      if from.end_with?("/")
        raise Error, "#{id}: #{src} is not a folder" unless File.directory?(src)
        Dir.glob("**/*", base: src).sort.each do |rel|
          path = File.join(src, rel)
          out[to.empty? ? rel : File.join(to, rel)] = path if File.file?(path)
        end
      else
        out[to] = src
      end
    end

    icon_files.each { |path| out["#{id}_icon#{File.extname(path)}"] = path }
    out.each { |dest, src| raise Error, "#{id}: #{src} does not exist (for #{dest})" unless File.file?(src) }
    out
  end

  def self.convert(id, dest, src, store_dir)
    data = File.binread(src)
    return data unless TEXT_EXTS.include?(File.extname(dest))

    text = data.dup.force_encoding(Encoding::UTF_8)
    raise Error, "#{src}: not UTF-8" unless text.valid_encoding?
    a = APPS[id]
    ((a[:subst] || []) + common_subst).each { |from, to| text = text.gsub(from, to) }
    if a[:icon] && dest == "#{id}.app.toml"
      text = text.sub(/^icon = ".*"$/, %(icon = "app/usr/#{id}/#{id}_icon.icon"))
    end
    if dest == "#{id}.app.toml"
      text = fence_keys(text) if src.end_with?(".rb")
      text = with_store_keys(id, text, store_dir)
    elsif dest.start_with?("#{id}.app.") && dest.end_with?(".rb")
      text = without_fence(text)
    end
    text
  end

  FENCE = /\A#---fmrb\n(.*?)^#---\n/m

  # The keys of a script's fence, as a sidecar's lines.
  def self.fence_keys(text)
    m = text.match(FENCE) or raise Error, "a script with neither an .app.toml nor a #---fmrb fence"
    m[1].each_line.map { |l| l.sub(/\A# ?/, "") }.join
  end

  def self.without_fence(text)
    text.sub(FENCE, "")
  end

  # The firmware's .app.toml, then the store's block from the one in apps/.
  # A key the block sets (app_category, which the firmware's own files carry
  # too) is left out of the firmware's part: TOML takes a key once.
  def self.with_store_keys(id, text, store_dir)
    old = File.join(store_dir, "#{id}.app.toml")
    block = File.file?(old) ? File.read(old)[/^#{Regexp.escape(STORE_MARK)}\n.*/m] : nil
    unless block
      raise Error, "apps/#{id}/#{id}.app.toml has no \"#{STORE_MARK}\" block: write the " \
                   "store's keys (app_id, app_version, ...) under that line once by hand"
    end
    keys = block.each_line.take_while { |l| !l.start_with?("[") }
                .filter_map { |l| l[/\A([A-Za-z0-9_]+)\s*=/, 1] }
    top = true
    text = text.each_line.reject do |l|
      top = false if l.start_with?("[")
      top && (k = l[/\A([A-Za-z0-9_]+)\s*=/, 1]) && keys.include?(k)
    end.join
    text = text.end_with?("\n") ? text : "#{text}\n"
    "#{text}\n#{block}"
  end

  # Comment lines (and trailing comments) that are not ASCII.
  def self.non_ascii_comments(dest, text)
    return [] unless COMMENTED.include?(File.extname(dest))
    bad = []
    text.each_line.with_index(1) do |line, n|
      next if line.ascii_only?
      c = comment_of(line)
      bad << "#{dest}:#{n}: #{line.strip}" if c && !c.ascii_only?
    end
    bad
  end

  # The comment part of a line, nil when it has none. Quotes are followed
  # well enough for the sources at hand: a # inside a string is not one.
  def self.comment_of(line)
    quote = nil
    i = 0
    while i < line.size
      ch = line[i]
      if quote
        if ch == "\\" then i += 1
        elsif quote == '"' && ch == "#" && line[i + 1] == "{"
          i = skip_interpolation(line, i + 2) - 1
        elsif ch == quote then quote = nil
        end
      elsif ch == '"' || ch == "'"
        quote = ch
      elsif ch == "#"
        return line[i..]
      end
      i += 1
    end
    nil
  end

  # The index after the } that closes a #{ (whose body starts at i).
  def self.skip_interpolation(line, i)
    depth = 1
    while i < line.size && depth > 0
      depth += 1 if line[i] == "{"
      depth -= 1 if line[i] == "}"
      i += 1
    end
    i
  end

  # Builds every listed app. Returns [{ id:, writes: {dest => bytes}, extra: [..] }].
  def self.build(core, root, ids)
    ids.map do |id|
      store_dir = File.join(root, "apps", id)
      files = plan(core, id)
      writes = files.to_h { |dest, src| [dest, convert(id, dest, src, store_dir)] }
      bad = writes.flat_map { |dest, data| non_ascii_comments(dest, data) }
      keep = ["#{id}.png"] + (APPS[id][:keep] || [])
      present = File.directory?(store_dir) ? Dir.glob("**/*", base: store_dir).select { |r| File.file?(File.join(store_dir, r)) } : []
      extra = present.sort - writes.keys - keep
      missing_keep = keep.reject { |k| present.include?(k) }
      { id: id, dir: store_dir, writes: writes, extra: extra, missing_keep: missing_keep, bad: bad }
    end
  end

  def self.main(argv, root)
    check = false
    core = ENV["FMRB_CORE"]
    OptionParser.new do |o|
      o.banner = "usage: ruby tools/from_core.rb [--check] [--core DIR] [id ...]"
      o.on("--check", "change nothing; list what would change, exit 1 if anything would") { check = true }
      o.on("--core DIR", "the fmruby-core checkout (default: $FMRB_CORE)") { |d| core = d }
    end.parse!(argv)
    raise Error, "where is fmruby-core? give --core DIR or FMRB_CORE" unless core
    core = File.expand_path(core)
    raise Error, "#{core}/flash/app is not there" unless File.directory?(File.join(core, "flash", "app"))
    ids = argv.empty? ? APPS.keys : argv

    results = build(core, root, ids)
    bad = results.flat_map { |r| r[:bad].map { |b| "#{r[:id]}/#{b}" } }
    unless bad.empty?
      raise Error, "comments that are not ASCII (fix them in the firmware's tree; nothing written):\n  " +
                   bad.join("\n  ")
    end

    changed = 0
    results.each do |r|
      diff = r[:writes].select do |dest, data|
        path = File.join(r[:dir], dest)
        !File.file?(path) || File.binread(path) != data.b
      end
      diff.each_key do |dest|
        puts "#{check ? 'differs' : 'wrote'}: apps/#{r[:id]}/#{dest}"
        next if check
        path = File.join(r[:dir], dest)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, r[:writes][dest])
      end
      changed += diff.size
      r[:extra].each { |f| puts "not from the firmware (left alone): apps/#{r[:id]}/#{f}" }
      r[:missing_keep].each { |f| puts "missing (the store's own): apps/#{r[:id]}/#{f}" }
    end
    if changed.zero?
      puts "from_core: #{ids.size} apps, the same as the firmware's tree"
    elsif check
      puts "from_core: #{changed} file(s) differ -- run `rake from_core` (FMRB_CORE=...)"
      return 1
    else
      puts "from_core: wrote #{changed} file(s); run `rake registry` for the lists"
    end
    0
  end
end

if $PROGRAM_NAME == __FILE__
  Encoding.default_external = Encoding::UTF_8
  begin
    exit FromCore.main(ARGV, File.expand_path("..", __dir__))
  rescue FromCore::Error, OptionParser::ParseError => e
    warn "from_core: #{e.message}"
    exit 2
  end
end
