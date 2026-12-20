# Checks every app in apps/ before it can go into the registry (spec.md 5.1).
#
# Only the manifest is judged here -- the keys the registry is built from, and
# whether the same keys are also duplicated in a fence inside the .rb. What the
# app's Ruby does is not this tool's business: it used to grep for picoruby
# traps (Regexp, defined?, Array#pack, File.binread) and for a .start call, and
# both were dropped on 2026-09-03. An author reaches this repository having run
# the app on a Family mruby, so those mistakes are already behind them; and the
# checks could not be right anyway -- picoruby gains features, and an author who
# has added a gem of their own would be told their working app is broken. A
# check that will drift with the firmware is not worth maintaining here.

require_relative "manifest"
require "json"

module Validate
  REQUIRED = %w[app_id app_version app_author app_description app_category app_env].freeze

  CATEGORIES = %w[game tool education demo media presentation iot robotics development language stamp other].freeze
  ENVS       = %w[retro modern web].freeze

  # The screen each environment actually gives an app. Physical output is
  # larger on Modern (the panel is 1280x720) but the framebuffer is not.
  ENV_SCREEN = { "retro" => [320, 240], "modern" => [426, 240], "web" => [426, 240] }.freeze

  # https://spdx.org/licenses/ -- the handful a hobby app repository will see.
  # Add to this list rather than dropping the check.
  SPDX = %w[
    MIT Apache-2.0 BSD-2-Clause BSD-3-Clause ISC Zlib Unlicense CC0-1.0
    GPL-2.0-only GPL-2.0-or-later GPL-3.0-only GPL-3.0-or-later
    LGPL-2.1-only LGPL-2.1-or-later LGPL-3.0-only LGPL-3.0-or-later
    MPL-2.0 AGPL-3.0-only AGPL-3.0-or-later
  ].freeze

  def self.run(root)
    errors = []
    seen = {}
    manifests = {}   # app_id -> [manifest, rel], for the checks across apps

    dirs = Dir.children(File.join(root, "apps")).sort.map { |d| File.join(root, "apps", d) }
    dirs.select! { |d| File.directory?(d) }
    errors << "apps/ has no app directories" if dirs.empty?

    dirs.each do |dir|
      rel = dir.sub("#{root}/", "")
      begin
        m = Manifest.load(dir)
      rescue Manifest::Error => e
        errors << e.message.sub("#{root}/", "")
        next
      end
      errors.concat(check(m, rel, seen, root))
      manifests[m["app_id"]] = [m, rel] if m["app_id"].is_a?(String)
    end

    errors.concat(check_requires(manifests))
    errors.concat(check_gems(root))
    errors
  end

  # The Ruby gems in gems/ (README, "Ruby gems"), as fmruby-core's
  # tools/fmrb_sd_gems.rb catalog writes them. Their sha256 in the list are
  # made from the files by rake registry (and check_registry sees that the
  # list is what the files give); this checks the shape a board relies on.
  GEM_PART = /\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}\z/

  def self.check_gems(root)
    top = File.join(root, "gems")
    return [] unless File.directory?(top)
    errors = []
    names = {}
    dirs = Dir.children(top).sort.select { |d| File.directory?(File.join(top, d)) }
    dirs.each do |full|
      rel = "gems/#{full}"
      dir = File.join(top, full)
      man = File.join(dir, "gem.json")
      unless File.file?(man)
        errors << "#{rel}: no gem.json"
        next
      end
      begin
        j = JSON.parse(File.read(man))
      rescue JSON::ParserError => e
        errors << "#{rel}/gem.json: not JSON (#{e.message.lines.first.strip})"
        next
      end
      unless j["name"].is_a?(String) && j["version"].is_a?(String) &&
             j["name"].match?(GEM_PART) && j["version"].match?(GEM_PART) && full == "#{j['name']}-#{j['version']}"
        errors << "#{rel}: the directory is not gem.json's name-version"
        next
      end
      names[j["name"]] = rel
      errors << "#{rel}/gem.json: sha256 is not 64 hex digits" unless j["sha256"].to_s.match?(/\A[0-9a-f]{64}\z/)
      lic = j["licenses"]
      errors << "#{rel}/gem.json: no licenses" unless lic.is_a?(Array) && !lic.empty?
      lfs = j["license_files"]
      if !lfs.is_a?(Array) || lfs.empty?
        errors << "#{rel}/gem.json: no license_files (a gem goes out with its licence)"
      else
        lfs.each { |f| errors << "#{rel}: the licence file #{f} is not there" unless File.file?(File.join(dir, f.to_s)) }
      end
      libs = j["lib_files"]
      if !libs.is_a?(Array) || libs.empty?
        errors << "#{rel}/gem.json: no lib_files"
        libs = []
      end
      libs.each { |f| errors << "#{rel}: lib/#{f} is in lib_files but not there" unless File.file?(File.join(dir, "lib", f.to_s)) }
      Dir.glob("lib/**/*.rb", base: dir).each do |f|
        errors << "#{rel}: #{f} is not in lib_files" unless libs.include?(f.delete_prefix("lib/"))
      end
      errors.concat(check_gem_mrb(rel, dir, j, libs))
      Dir.glob("**/*", base: dir).each do |f|
        errors << "#{rel}: #{f.inspect} has a tab or a line break in its name" if f.match?(/[\t\n]/)
      end
    end
    # every need is a gem here (a board installs them from the same list)
    dirs.each do |full|
      man = File.join(top, full, "gem.json")
      next unless File.file?(man)
      j = (JSON.parse(File.read(man)) rescue next)
      Array(j["needs"]).each { |n| errors << "gems/#{full}: needs #{n}, which gems/ does not have" unless names[n] }
    end
    errors
  end

  # The .mrb: only in a set for a bytecode version, mrb/RRRR/lib/X.mrb, one
  # for a listed lib/X.rb, each beginning "RITE" RRRR, and only with the
  # root they were compiled for (mrb_root)
  def self.check_gem_mrb(rel, dir, j, libs)
    errors = []
    Dir.glob("**/*.mrb", base: dir).each do |f|
      errors << "#{rel}: #{f} is a .mrb outside mrb/RRRR/ (a board would not know its version)" unless f.start_with?("mrb/")
    end
    mdir = File.join(dir, "mrb")
    return errors unless File.directory?(mdir)
    sets = Dir.children(mdir)
    errors << "#{rel}: mrb/ but no mrb_root in gem.json" if !sets.empty? && !j["mrb_root"].is_a?(String)
    sets.each do |v|
      unless v.match?(/\A[0-9]{4}\z/) && File.directory?(File.join(mdir, v))
        errors << "#{rel}: mrb/#{v} is not a bytecode version (4 digits)"
        next
      end
      Dir.glob("**/*", base: File.join(mdir, v)).each do |f|
        path = File.join(mdir, v, f)
        next if File.directory?(path)
        unless f.start_with?("lib/") && f.end_with?(".mrb") && libs.include?(f.delete_prefix("lib/").sub(/\.mrb\z/, ".rb"))
          errors << "#{rel}: mrb/#{v}/#{f} is not the .mrb of a listed lib/ file"
          next
        end
        head = File.binread(path, 8).to_s
        errors << "#{rel}: mrb/#{v}/#{f} begins #{head.inspect}, not RITE#{v}" unless head == "RITE#{v}"
      end
    end
    errors
  end

  # The same checks for one app directory, which may be outside apps/ (a
  # game being made): its own, and those across apps against the apps in
  # apps/ (its app_requires, an app_id already taken). Only its problems.
  def self.run_app(root, dir)
    dir = File.expand_path(dir)
    rel = dir.start_with?("#{root}/") ? dir.delete_prefix("#{root}/") : dir
    m = Manifest.load(dir)
    seen = {}
    manifests = {}
    Dir.children(File.join(root, "apps")).sort.each do |d|
      full = File.join(root, "apps", d)
      next if !File.directory?(full) || full == dir

      begin
        o = Manifest.load(full)
      rescue Manifest::Error
        next
      end
      next unless o["app_id"].is_a?(String)

      manifests[o["app_id"]] = [o, "apps/#{d}"]
      seen[o["app_id"]] = "apps/#{d}"
    end
    errors = check(m, rel, seen, root)
    manifests[m["app_id"]] = [m, rel] if m["app_id"].is_a?(String)
    errors + check_requires(manifests).select { |e| e.start_with?("#{rel}:") }
  rescue Manifest::Error => e
    [e.message.sub("#{root}/", "")]
  end

  def self.check(m, rel, seen, root)
    e = []
    id = m["app_id"]

    REQUIRED.each { |k| e << "#{rel}: missing #{k}" unless m[k] }
    return e unless id

    e << "#{rel}: app_id #{id.inspect} does not match the directory name" if id != m[:id_from_path]
    e << "#{rel}: app_id must be [a-z0-9_], 1..31 chars" unless id =~ /\A[a-z0-9_]{1,31}\z/
    if seen[id]
      e << "#{rel}: app_id #{id.inspect} is already used by #{seen[id]}"
    else
      seen[id] = rel
    end

    v = m["app_version"]
    e << "#{rel}: app_version #{v.inspect} is not <n>.<n>.<n>" if v && v !~ /\A\d+\.\d+\.\d+\z/

    c = m["app_category"]
    e << "#{rel}: app_category #{c.inspect} is not one of #{CATEGORIES.join(' ')}" if c && !CATEGORIES.include?(c)

    envs = m["app_env"]
    if envs
      unless envs.is_a?(Array) && !envs.empty?
        e << "#{rel}: app_env must be a non-empty array"
        envs = nil
      else
        envs.each { |x| e << "#{rel}: app_env #{x.inspect} is not one of #{ENVS.join(' ')}" unless ENVS.include?(x) }
      end
    end

    # A tab or a newline would split a record in registry.tsv, which the store
    # on a device reads instead of the JSON.
    %w[app_id app_version app_author app_description app_description_ja
       app_screen_name app_screen_name_ja app_category].each do |k|
      v = m[k]
      next unless v.is_a?(String)
      e << "#{rel}: #{k} contains a tab or a newline" if v.include?("\t") || v.include?("\n")
    end

    os = m["app_min_os"]
    if !os.nil? && !(os.is_a?(String) && os =~ /\A\d+\.\d+\.\d+\z/)
      e << "#{rel}: app_min_os #{os.inspect} is not <n>.<n>.<n> (a firmware version, as Family mruby 3.3.0 is \"3.3.0\")"
    end

    # The one stage there is besides the default (finished, no key at all).
    st = m["stage"]
    e << "#{rel}: stage #{st.inspect} is not \"dev\" (leave it out for a finished app)" if !st.nil? && st != "dev"

    lic = m["app_license"]
    e << "#{rel}: app_license #{lic.inspect} is not an SPDX identifier we know" if lic && !SPDX.include?(lic)

    e.concat(check_screen(m, rel, envs))
    e.concat(check_heap(m, rel))
    e.concat(check_files(m, rel, root))
    e.concat(check_script(m, rel))
    e.concat(check_stamp_pack(m, rel, envs))
    e.concat(check_install_paths(m, rel))
    e.concat(check_app_gems(m, rel, root))
    e
  end

  # Whether the app finds its own files wherever the store puts it (README,
  # "Where an app is installed"): no .rb or .toml it installs names /app/usr
  # outside a comment, but on a line that asks the firmware first
  # (respond_to?(:app_dir) or (:app_dir_of), the fallback for a firmware
  # that cannot say). The registry marks such an app sd_ok; a store puts an
  # app without the mark in the board's own storage, never on the SD card.
  # An icon = "app/usr/<id>/..." is fine: the launcher finds it where the
  # app is.
  SD_OK_HARD = %r{/app/usr(?![A-Za-z0-9_])}

  def self.sd_ok?(m)
    dir = m[:dir]
    Manifest.install_files(m).all? do |name|
      next true unless name.end_with?(".rb") || name.end_with?(".toml")
      File.read(File.join(dir, name)).each_line.none? do |line|
        code = line.strip
        next false if code.start_with?("#")
        line.match?(SD_OK_HARD) && !line.include?("respond_to?(:app_dir")
      end
    end
  end

  # app_gems names the Ruby gems the app uses (README, "Ruby gems an app
  # uses"): a store installs the missing ones, and what they need, before the
  # app. Each has to be a gem in gems/ (what it needs follows from gems/, so
  # only the gems the app itself requires are named).
  def self.check_app_gems(m, rel, root)
    list = m["app_gems"]
    return [] if list.nil?
    unless list.is_a?(Array) && !list.empty? && list.all? { |x| x.is_a?(String) }
      return ["#{rel}: app_gems must be a non-empty array of gem names, as app_gems = [\"sinatra\"]"]
    end
    e = []
    have = gem_names(root)
    list.each do |name|
      if !name.match?(GEM_PART) || name.include?(",")
        e << "#{rel}: app_gems #{name.inspect} is not a gem name"
      elsif !have.include?(name)
        e << "#{rel}: app_gems #{name.inspect} is not a gem in gems/"
      end
    end
    e << "#{rel}: app_gems lists a gem twice" if list.uniq.size != list.size
    e
  end

  # The names of the gems in gems/ (gem.json's name of each NAME-VERSION)
  def self.gem_names(root)
    top = File.join(root, "gems")
    return [] unless File.directory?(top)
    Dir.children(top).filter_map do |full|
      man = File.join(top, full, "gem.json")
      next unless File.file?(man)
      (JSON.parse(File.read(man))["name"] rescue nil)
    end
  end

  # ---- dependencies --------------------------------------------------------
  #
  # app_requires lists the ids of the apps an app needs installed beside it
  # (the AREA512 games need area512_runner). The store installs them first,
  # so every one has to be in this registry, the list cannot loop, and each
  # must run everywhere the app says it runs -- otherwise the store would
  # offer the app and then refuse its dependency.

  def self.check_requires(manifests)
    e = []
    manifests.each do |id, (m, rel)|
      req = m["app_requires"]
      next if req.nil?
      unless req.is_a?(Array)
        e << "#{rel}: app_requires must be an array of app ids"
        next
      end
      req.each do |dep|
        if dep == id
          e << "#{rel}: app_requires lists the app itself"
        elsif !manifests.key?(dep)
          e << "#{rel}: app_requires #{dep.inspect} is not an app in this registry"
        else
          envs = m["app_env"].is_a?(Array) ? m["app_env"] : []
          dep_envs = manifests[dep][0]["app_env"].is_a?(Array) ? manifests[dep][0]["app_env"] : []
          (envs - dep_envs).each do |env|
            e << "#{rel}: app_requires #{dep.inspect}, which does not list #{env} in app_env"
          end
        end
      end
      e << "#{rel}: app_requires lists an app twice" if req.uniq.size != req.size
    end
    e.concat(check_requires_min(manifests))
    e.concat(check_require_loops(manifests))
    e
  end

  # app_requires_min = { dep = "x.y.z" } is the oldest version of a
  # dependency the app works with. A store that knows it updates an older
  # installed copy before installing the app; the version in this registry
  # has to be at least that, or the store could only refuse.
  def self.check_requires_min(manifests)
    e = []
    manifests.each do |_id, (m, rel)|
      mins = m["app_requires_min"]
      next if mins.nil?
      unless mins.is_a?(Hash)
        e << "#{rel}: app_requires_min must be an inline table, as app_requires_min = { dep = \"1.2.0\" }"
        next
      end
      req = m["app_requires"].is_a?(Array) ? m["app_requires"] : []
      mins.each do |dep, ver|
        unless ver =~ /\A\d+\.\d+\.\d+\z/
          e << "#{rel}: app_requires_min #{dep} = #{ver.inspect} is not <n>.<n>.<n>"
          next
        end
        unless req.include?(dep)
          e << "#{rel}: app_requires_min names #{dep.inspect}, which app_requires does not list"
          next
        end
        have = manifests[dep] && manifests[dep][0]["app_version"]
        next unless have.is_a?(String) && have =~ /\A\d+\.\d+\.\d+\z/
        if version_cmp(have, ver) < 0
          e << "#{rel}: app_requires_min #{dep} = \"#{ver}\", but #{dep} here is only #{have}"
        end
      end
    end
    e
  end

  # -1, 0 or 1, comparing "1.2.0" with "1.10.0" part by part as numbers
  # (the way the store compares them).
  def self.version_cmp(x, y)
    x.split(".").map(&:to_i) <=> y.split(".").map(&:to_i)
  end

  # A loop would have the store install forever (or refuse every app on it).
  # Reported once per loop, from the app with the smallest id in it.
  def self.check_require_loops(manifests)
    e = []
    reported = {}
    manifests.keys.sort.each do |start|
      path = find_loop(manifests, start, [start])
      next unless path
      key = path.sort.join(",")
      next if reported[key]
      reported[key] = true
      e << "#{manifests[start][1]}: app_requires goes round in a loop: #{(path + [start]).join(' -> ')}"
    end
    e
  end

  # The path from start back to start, or nil.
  def self.find_loop(manifests, start, path)
    deps = manifests[path.last][0]["app_requires"]
    return nil unless deps.is_a?(Array)
    deps.each do |dep|
      next if dep == path.last          # the app itself: reported above
      return path if dep == start
      next if path.include?(dep) || !manifests.key?(dep)
      found = find_loop(manifests, start, path + [dep])
      return found if found
    end
    nil
  end

  # ---- stamp packs ----------------------------------------------------------
  #
  # A stamp pack is pictures and no program: the chat app on Modern and in the
  # browser offers every *.png of an installed pack (but the pack's own
  # <id>.png, the store's picture) as a stamp. The device recognises one by
  # stamp_pack = true in its .app.toml; with no script beside it, the launcher
  # does not list it either.

  # What the chat app takes as a stamp: 48x48 at most and 8 KB at most.
  STAMP_MAX_PX = 48
  STAMP_MAX_BYTES = 8192
  # Plain names: they become file names on a littlefs volume and are sorted
  # into the order the chat shows them in.
  STAMP_NAME = /\A[a-z0-9_]{1,40}\.png\z/

  # The colour types and bit depths the device's PNG reader decodes, and
  # nothing interlaced.
  PNG_FORMATS = { 0 => [1, 2, 4, 8], 2 => [8], 3 => [1, 2, 4, 8], 4 => [8], 6 => [8] }.freeze

  def self.check_stamp_pack(m, rel, envs)
    e = []
    pack = m["stamp_pack"]
    return e if pack.nil?
    unless pack == true || pack == false
      e << "#{rel}: stamp_pack must be true or false"
      return e
    end
    if pack == false
      e << "#{rel}: app_category \"stamp\" is for stamp packs (stamp_pack = true)" if m["app_category"] == "stamp"
      return e
    end

    e << "#{rel}: a stamp pack takes app_category = \"stamp\"" if m["app_category"] != "stamp"
    if m[:script_path]
      e << "#{rel}: a stamp pack is pictures only -- #{File.basename(m[:script_path])} " \
           "would make the launcher list it as an app"
    end
    if envs && envs.include?("retro")
      e << "#{rel}: a stamp pack cannot list retro in app_env (the chat app runs on " \
           "modern and web only)"
    end
    # The chat skips <id>.png by that name; a picture under any other name
    # would be offered as a stamp.
    if Manifest.images(m) != ["#{m[:id_from_path]}.png"]
      e << "#{rel}: a stamp pack's picture for the store must be #{m[:id_from_path]}.png, and only that one"
    end

    stamps = Manifest.stamp_files(m)
    e << "#{rel}: a stamp pack needs at least one stamp (*.png besides #{m[:id_from_path]}.png)" if stamps.empty?
    stamps.each do |n|
      path = File.join(m[:dir], n)
      e << "#{rel}: #{n}: a stamp's name must be [a-z0-9_] and end in .png" unless n =~ STAMP_NAME
      size = File.size(path)
      e << "#{rel}: #{n} is #{size} bytes; a stamp can be #{STAMP_MAX_BYTES} at most" if size > STAMP_MAX_BYTES
      head = File.binread(path, 29).to_s
      unless head.byteslice(0, 8) == "\x89PNG\r\n\x1a\n".b && head.byteslice(12, 4) == "IHDR"
        e << "#{rel}: #{n} is not a PNG"
        next
      end
      w, h, depth, ctype, _c, _f, interlace = head.byteslice(16, 13).unpack("NNC5")
      if w > STAMP_MAX_PX || h > STAMP_MAX_PX
        e << "#{rel}: #{n} is #{w}x#{h}; a stamp can be #{STAMP_MAX_PX}x#{STAMP_MAX_PX} at most"
      end
      unless PNG_FORMATS.fetch(ctype, []).include?(depth) && interlace == 0
        e << "#{rel}: #{n}: colour type #{ctype}, #{depth} bits#{interlace == 0 ? '' : ', interlaced'} " \
             "is not a PNG the device reads (use 8-bit RGB, RGBA or a palette, not interlaced)"
      end
    end
    e
  end

  # The installer writes each file to /app/usr/<id>/<name>. The board's littlefs
  # is built for names of up to 63 bytes; holding the whole path to that keeps
  # every file well inside it whatever the volume counts.
  PATH_MAX_BYTES = 63

  def self.check_install_paths(m, rel)
    e = []
    id = m["app_id"]
    return e unless id
    return e if m["app_files"] && !m["app_files"].is_a?(Array)
    Manifest.install_files(m).each do |n|
      next unless n.is_a?(String)
      path = "/app/usr/#{id}/#{n}"
      if path.bytesize > PATH_MAX_BYTES
        e << "#{rel}: #{n}: #{path} is #{path.bytesize} bytes on the device; " \
             "#{PATH_MAX_BYTES} is the most it can hold"
      end
      e << "#{rel}: #{n}: a file name cannot hold a tab or a newline" if n.include?("\t") || n.include?("\n")
    end
    e
  end

  # ---- files in directories ------------------------------------------------
  #
  # A firmware older than this writes every file straight into /app/usr/<id>/
  # and cannot make the directories below it, so an app with a file in a
  # directory has to say it needs at least this one (app_min_os). The store
  # of an older firmware then shows it greyed with the version it needs and
  # refuses to install it, which it already does for app_min_os.
  SUBDIR_MIN_OS = "3.4.0"

  # The list after "dir/" entries are expanded: every path has to stay in the
  # app directory (a link inside a listed directory could lead out of it),
  # and a path with a directory in it needs SUBDIR_MIN_OS.
  def self.check_expanded(m, rel)
    e = []
    names = Manifest.expand_files(m[:dir], m["app_files"]).select { |n| n.is_a?(String) && !n.end_with?("/") }
    root = File.realpath(m[:dir])
    names.each do |n|
      if n.start_with?("/") || n.split("/").include?("..")
        e << "#{rel}: #{n} escapes the app directory"
        next
      end
      full = File.join(m[:dir], n)
      next unless File.exist?(full)
      real = File.realpath(full)
      e << "#{rel}: #{n} leads out of the app directory (a link?)" unless real.start_with?("#{root}/")
    end
    deep = names.find { |n| n.include?("/") }
    if deep
      os = m["app_min_os"]
      if !(os.is_a?(String) && os =~ /\A\d+\.\d+\.\d+\z/)
        e << "#{rel}: #{deep} is in a directory, which the store installs from firmware " \
             "#{SUBDIR_MIN_OS} on; say app_min_os = \"#{SUBDIR_MIN_OS}\" (or later)" if os.nil?
      elsif version_lt?(os, SUBDIR_MIN_OS)
        e << "#{rel}: #{deep} is in a directory, which the store installs from firmware " \
             "#{SUBDIR_MIN_OS} on; app_min_os #{os.inspect} is older"
      end
    end
    e
  end

  def self.version_lt?(a, b)
    (a.split(".").map(&:to_i) <=> b.split(".").map(&:to_i)) < 0
  end

  # An app that asks for more room than an environment has cannot run there,
  # so listing that environment is a contradiction the author should see now.
  def self.check_screen(m, rel, envs)
    e = []
    w = m["app_min_width"]
    h = m["app_min_height"]
    return e unless (w || h) && envs
    envs.each do |env|
      sw, sh = ENV_SCREEN[env]
      next unless sw
      e << "#{rel}: app_min_width #{w} does not fit #{env} (#{sw}x#{sh})"  if w && w > sw
      e << "#{rel}: app_min_height #{h} does not fit #{env} (#{sw}x#{sh})" if h && h > sh
    end
    e
  end

  def self.check_heap(m, rel)
    e = []
    %w[required_heap_kb_esp32 required_heap_kb_linux].each do |k|
      v = m[k]
      next unless v
      e << "#{rel}: #{k} must be a positive integer (KB)" unless v.is_a?(Integer) && v > 0
    end
    k = m["task_stack_kb"]
    e << "#{rel}: task_stack_kb #{k} is outside the device's 16..64 KB range" if k && !(16..64).cover?(k)
    e
  end

  def self.check_files(m, rel, root)
    e = []
    unless m[:script_path] || m["stamp_pack"] == true
      e << "#{rel}: no #{m[:id_from_path]}.app.<rb|lua|bas|py> next to the manifest"
    end

    listed = m["app_files"]
    if listed
      unless listed.is_a?(Array)
        e << "#{rel}: app_files must be an array"
        listed = []
      end
      listed.each do |f|
        unless f.is_a?(String)
          e << "#{rel}: app_files must hold file names (strings)"
          next
        end
        # The installer writes these under /app/usr/<id>/ and nowhere else.
        if f.start_with?("/") || f.split("/").include?("..")
          e << "#{rel}: app_files #{f.inspect} escapes the app directory"
          next
        end
        dir = f.end_with?("/")
        parts = (dir ? f.chomp("/") : f).split("/", -1)
        if parts.any? { |pc| pc.empty? || pc == "." }
          e << "#{rel}: app_files #{f.inspect} has an empty or \".\" part"
          next
        end
        full = File.join(m[:dir], f)
        if dir
          # "dir/" stands for every file under that directory
          if !File.directory?(full)
            e << "#{rel}: app_files #{f.inspect} is not a directory (a trailing / names a directory)"
          elsif Manifest.walk(m[:dir], f).empty?
            e << "#{rel}: app_files #{f.inspect} holds no files"
          end
        elsif File.directory?(full)
          e << "#{rel}: app_files #{f.inspect} is a directory; write it as #{(f + '/').inspect}"
        else
          e << "#{rel}: app_files #{f.inspect} does not exist" unless File.file?(full)
        end
      end
      e.concat(check_expanded(m, rel))
    end

    e.concat(check_images(m, rel))
    e
  end

  # The pictures the store shows when they are asked for (spec.md 10.2): one
  # to IMAGES_MAX, each a PNG of at most IMAGE_MAX_W x IMAGE_MAX_H pixels and
  # IMAGE_MAX_BYTES bytes. That takes a capture of a whole Modern screen
  # (426x240, 640x360, the CoreP4X's 480x480); the store shrinks what does not
  # fit its window. The bytes are what the store fetches into its VM pool and
  # hands to the display side, which reads no larger file on any machine
  # (200,000 bytes on the simulator, 256 KB on the P4). A screen-sized picture
  # is fine now: it used to be refused because it shrank to the wallpaper at
  # 32x24, and app_image_full_size, which let one through, is read and ignored.
  IMAGES_MAX = 4
  IMAGE_MAX_W = 640
  IMAGE_MAX_H = 480
  IMAGE_MAX_BYTES = 65_536

  def self.check_images(m, rel)
    e = []
    list = m["app_images"]
    if m.key?("app_images")
      unless list.is_a?(Array) && !list.empty? && list.all? { |n| n.is_a?(String) }
        return ["#{rel}: app_images must be a list of 1 to #{IMAGES_MAX} PNG file names"]
      end
      e << "#{rel}: app_images lists #{list.size} pictures; #{IMAGES_MAX} at most" if list.size > IMAGES_MAX
      e << "#{rel}: app_images lists a picture twice" if list.uniq.size != list.size
    end
    Manifest.images(m).each do |img|
      if img.empty? || img.start_with?("/") || img.split("/").any? { |p| p.empty? || p == "." || p == ".." } ||
         img =~ /[\t\n\\]/
        e << "#{rel}: picture #{img.inspect} must be a path inside the app directory"
        next
      end
      path = File.join(m[:dir], img)
      unless File.file?(path)
        e << "#{rel}: #{img} is missing (every app needs a picture, spec.md 10.2)"
        next
      end
      unless File.binread(path, 8) == "\x89PNG\r\n\x1a\n".b
        e << "#{rel}: #{img} is not a PNG"
        next
      end
      w, h = png_size(path)
      if w.nil? || w > IMAGE_MAX_W || h > IMAGE_MAX_H
        e << "#{rel}: #{img} is #{w}x#{h}; a picture is #{IMAGE_MAX_W}x#{IMAGE_MAX_H} at most"
      end
      size = File.size(path)
      if size > IMAGE_MAX_BYTES
        e << "#{rel}: #{img} is #{size} bytes; a picture is #{IMAGE_MAX_BYTES} bytes at most"
      end
    end
    e
  end

  # Straight out of the IHDR; there is no need to decode the image to learn
  # how big it is.
  def self.png_size(path)
    head = File.binread(path, 24)
    return [nil, nil] unless head && head.bytesize == 24
    head[16, 8].unpack("NN")
  end

  def self.check_script(m, rel)
    e = []
    path = m[:script_path]
    return e unless path && path.end_with?(".rb")
    src = File.read(path)
    if src.byteslice(0, Manifest::INLINE_SCAN_BYTES).to_s.include?(Manifest::FENCE_OPEN)
      e << "#{rel}: #{File.basename(path)} carries a #{Manifest::FENCE_OPEN} block. " \
           "The sidecar wins, so the two can disagree without anyone noticing -- " \
           "keep the keys in the .app.toml only"
    end
    e
  end
end
