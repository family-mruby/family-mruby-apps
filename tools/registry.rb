# Build registry.json from what is in apps/ (spec.md 5).
#
# The registry is a generated file. It is committed so that the store can pull
# it straight from raw.githubusercontent.com without an API call, but nobody
# edits it: CI regenerates it and fails if the result differs from what is in
# the tree.

require "digest"
require "json"
require_relative "manifest"
require_relative "validate"

module Registry
  FORMAT_VERSION = 1

  def self.build(root)
    apps = Dir.children(File.join(root, "apps")).sort.filter_map do |name|
      dir = File.join(root, "apps", name)
      next unless File.directory?(dir)
      entry(Manifest.load(dir), root)
    end
    data = { "format_version" => FORMAT_VERSION, "apps" => apps }
    gems = gems(root)
    data["gems"] = gems unless gems.empty?
    data
  end

  # The Ruby gems in gems/ (README, "Ruby gems"): one directory a gem,
  # NAME-VERSION, as fmruby-core's tools/fmrb_sd_gems.rb catalog writes it:
  # gem.json, lib/, the licence files, and with .mrb a set of them for each
  # bytecode version under mrb/RRRR/. Every file is listed with its own
  # sha256 (a board checks each as it arrives and puts the gem in place
  # only when all are there), gem.json last: a directory with it is a whole
  # gem.
  GEM_MANIFEST = "gem.json"

  def self.gems(root)
    top = File.join(root, "gems")
    return [] unless File.directory?(top)
    Dir.children(top).sort.filter_map do |full|
      dir = File.join(top, full)
      man = File.join(dir, GEM_MANIFEST)
      next unless File.directory?(dir) && File.file?(man)
      j = JSON.parse(File.read(man))
      rels = Dir.glob("**/*", base: dir).select { |r| File.file?(File.join(dir, r)) }.sort
      rels = (rels - [GEM_MANIFEST]) + [GEM_MANIFEST]
      # Empty lists are left out: the json gems of different Rubies write
      # an empty array in different shapes, and CI compares the bytes.
      g = { "name" => j["name"], "version" => j["version"], "licenses" => j["licenses"] }
      g["needs"] = j["needs"] unless Array(j["needs"]).empty?
      g["base"] = "gems/#{full}/"
      g["sha256"] = j["sha256"]
      g["mrb_root"] = j["mrb_root"]
      rites = gem_rites(dir)
      g["mrb_rites"] = rites unless rites.empty?
      g["files"] = rels.map do |r|
        body = File.binread(File.join(dir, r))
        { "path" => r, "size" => body.bytesize, "sha256" => Digest::SHA256.hexdigest(body) }
      end
      g
    end
  end

  # The bytecode versions of a gem's .mrb sets (mrb/RRRR/)
  def self.gem_rites(dir)
    m = File.join(dir, "mrb")
    return [] unless File.directory?(m)
    Dir.children(m).select { |v| v.match?(/\A[0-9]{4}\z/) && File.directory?(File.join(m, v)) }.sort
  end

  def self.entry(m, root)
    id  = m["app_id"]
    dir = m[:dir]
    base = "apps/#{id}/"

    # Files the installer writes to the device. The manifest and the script
    # always; anything else only when the author listed it. The pictures are
    # NOT here -- the store shows them, it does not install them. A stamp pack has no script, and its stamps go in as its files.
    # An app_files entry "dir/" stands for every file under that directory
    # (Manifest.install_files); the list names files only, so the store
    # makes the directories as it writes them.
    names = Manifest.install_files(m)

    e = {}
    e["id"]      = id
    e["version"] = m["app_version"]
    e["name"]    = m["app_screen_name"] || id
    e["name_ja"] = m["app_screen_name_ja"] if m["app_screen_name_ja"]
    e["description"]    = m["app_description"]
    e["description_ja"] = m["app_description_ja"] if m["app_description_ja"]
    e["category"] = m["app_category"]
    e["author"]   = m["app_author"]
    e["license"]  = m["app_license"] if m["app_license"]
    e["source"]   = m["app_source"] if m["app_source"]
    e["env"]      = m["app_env"]
    e["min_width"]  = m["app_min_width"]  if m["app_min_width"]
    e["min_height"] = m["app_min_height"] if m["app_min_height"]

    # What the store installs first, and the oldest firmware the app runs
    # on. Both only when said, so an app without them reads as before.
    e["requires"] = m["app_requires"] if m["app_requires"].is_a?(Array) && !m["app_requires"].empty?
    # The oldest version of each dependency the app works with, for the ones
    # it says one for (app_requires_min): the store updates an older copy
    # before it installs the app.
    e["requires_min"] = m["app_requires_min"] if m["app_requires_min"].is_a?(Hash) && !m["app_requires_min"].empty?
    e["min_os"]   = m["app_min_os"] if m["app_min_os"]

    # An app still being made (stage = "dev"): in the list like any other,
    # left out of a store's list unless its user asks to see such apps. Said
    # only when set, so a finished app's entry reads as before.
    e["stage"] = m["stage"] if m["stage"]

    # The Ruby gems the app uses (app_gems; what they need is in the gems'
    # own records): a store installs the missing ones before the app. Said
    # only when set, like the keys above.
    e["gems"] = m["app_gems"] if m["app_gems"].is_a?(Array) && !m["app_gems"].empty?

    # The app finds its own files wherever it is installed (Validate.sd_ok?):
    # a store may put it on the SD card. Said only for such an app.
    e["sd_ok"] = true if Validate.sd_ok?(m)

    heap = {}
    heap["esp32"] = m["required_heap_kb_esp32"] if m["required_heap_kb_esp32"]
    heap["linux"] = m["required_heap_kb_linux"] if m["required_heap_kb_linux"]
    e["required_heap_kb"] = heap unless heap.empty?

    e["base"] = base
    # One digest for the whole app rather than one per file. The machine then
    # keeps a single digest object and makes a single comparison however many
    # files an app grows to, and the list does not swell with them. Knowing
    # WHICH file differs would not help: a mismatch throws the install away
    # whole.
    e["sha256"] = app_digest(dir, names)
    # The store's pictures, shown only when asked for (spec.md 10.2). There
    # is no small one any more: the 32x24 thumbnail went in 2026-12.
    e["images"] = Manifest.images(m).map { |n| file_entry(dir, n) }
    e["files"]  = names.map { |n| file_entry(dir, n) }
    e
  end

  # Paths in the order the list gives them, each framed by its own name and
  # length before its bytes. Concatenating contents alone would let two
  # different splits of the same stream hash alike; the framing removes that
  # and costs a few bytes per file.
  #
  # The machine has to be able to reproduce this with MbedTLS::Digest, so
  # keep it to update() calls in a fixed order and nothing cleverer.
  def self.app_digest(dir, names)
    d = Digest::SHA256.new
    names.each do |name|
      body = File.binread(File.join(dir, name))
      d << name
      d << "\n"
      d << body.bytesize.to_s
      d << "\n"
      d << body
    end
    d.hexdigest
  end

  # Files carry their size but not their own digest: the size is what makes a
  # truncated transfer visible before anything is hashed, and it is what a
  # progress display has to work with.
  def self.file_entry(dir, name)
    { "path" => name, "size" => File.size(File.join(dir, name)) }
  end

  # Stable output: JSON.pretty_generate keeps insertion order, and every hash
  # above is built in a fixed order, so regenerating an unchanged tree gives a
  # byte-identical file. That is what lets CI diff it.
  def self.render(data)
    JSON.pretty_generate(data) + "\n"
  end

  # The same list as tab-separated lines, which is what the store on a device
  # actually reads.
  #
  # JSON is not usable there: picoruby's parser took 7.6 SECONDS over this
  # list's 2858 bytes on an ESP32-P4 (measured 2026-09-02), which is most of
  # what "the store is slow to load" was. Lines cost a split and nothing else.
  # The same trade was made for the RPG map, where a JSON file that took 39.5 s
  # became 55 ms as a packed format.
  #
  # Both files come out of the same data here, so they cannot drift, and the
  # JSON stays for people and for tools.
  #
  #   1 <TAB> format version
  #   A <TAB> id ... gems sd_ok      one per app, fields in a fixed order
  #   F <TAB> path <TAB> size        the files of the app above it, in order
  #   I <TAB> path <TAB> size        the pictures of the app above it, in order
  #   Q <TAB> id <TAB> version       the oldest version of a dependency the
  #                                  app above it works with (requires_min)
  #   G <TAB> name version licenses needs base sha256 mrb_root mrb_rites
  #                                  a Ruby gem (gems/), after every app
  #   H <TAB> path <TAB> size <TAB> sha256
  #                                  a file of the gem above it, gem.json last
  #
  # A reader skips a line whose first field it does not know, so a later
  # version can add line types without breaking an older store. Fields are
  # only ever added to the END of a line: a store reads the fields it knows by
  # position and ignores the rest, so requires and min_os (added after
  # thumb_size) are invisible to a store that predates them, and the version
  # stays 1 -- raising it would make every older store refuse the whole list.
  # stage came after those, last on the line, the same way: a store that
  # predates it shows an app still being made like any other.
  #
  # thumb_path and thumb_size stay in their places, empty: the 32x24
  # thumbnail is gone (2026-12), but a store reads the fields by position, so
  # removing two would shift requires, min_os and stage. A store that predates
  # the change asks for no picture when thumb_path is empty and draws the
  # empty frame it always drew before a picture came. The two go when the
  # version is next raised. The pictures are I lines now, after the app's F
  # lines; a store that predates them skips them as lines it does not know.
  # The Q lines came the same way, after the I lines: a store that predates
  # them installs a missing dependency by its name alone and leaves an older
  # installed copy as it is (an app that needs the newer one says app_min_os
  # to keep such a store from installing it).
  # gems (the names of the Ruby gems the app uses, app_gems, comma-separated)
  # came after stage, last on the line, the same way: a store that predates
  # it installs the app without them (the app then says which gem to
  # install when its require fails).
  # sd_ok ("1" for an app Validate.sd_ok? passes, else empty) came after
  # gems, last on the line, the same way: a store that predates it puts every
  # app in /app/usr, as it always did, and one that knows it puts an app
  # without it nowhere else.
  # The G and H lines (the gems a board's shell and store install, the same
  # records fmruby-core's tools/fmrb_sd_gems.rb catalog writes) come after
  # all the apps; a store that predates them skips both. licenses, needs and
  # mrb_rites are comma-separated.
  TSV_VERSION = 1

  APP_FIELDS = %w[
    id version name name_ja description description_ja category author
    env min_width min_height heap_esp32 heap_linux sha256 base
    thumb_path thumb_size requires min_os stage gems sd_ok
  ].freeze

  # How many fields the line had before requires, min_os and stage.
  OLD_FIELDS = 17

  def self.render_tsv(data)
    out = "#{TSV_VERSION}\n"
    data["apps"].each do |a|
      heap = a["required_heap_kb"] || {}
      row = [
        a["id"], a["version"], a["name"], a["name_ja"],
        a["description"], a["description_ja"], a["category"], a["author"],
        (a["env"] || []).join(","),
        a["min_width"], a["min_height"], heap["esp32"], heap["linux"],
        a["sha256"], a["base"], nil, nil,
        (a["requires"] || []).join(","), a["min_os"], a["stage"],
        (a["gems"] || []).join(","), a["sd_ok"] ? "1" : nil,
      ]
      row = row.map { |v| field(v) }
      # Empty fields after thumb_size are left off, so the line of an app
      # that says none of them is byte for byte what it was before they existed.
      row.pop while row.size > OLD_FIELDS && row.last.empty?
      out << "A\t" << row.join("\t") << "\n"
      (a["files"] || []).each do |f|
        out << "F\t" << field(f["path"]) << "\t" << field(f["size"]) << "\n"
      end
      (a["images"] || []).each do |f|
        out << "I\t" << field(f["path"]) << "\t" << field(f["size"]) << "\n"
      end
      (a["requires_min"] || {}).each do |id, ver|
        out << "Q\t" << field(id) << "\t" << field(ver) << "\n"
      end
    end
    (data["gems"] || []).each do |g|
      row = [g["name"], g["version"], Array(g["licenses"]).join(","), Array(g["needs"]).join(","),
             g["base"], g["sha256"], g["mrb_root"], Array(g["mrb_rites"]).join(",")]
      out << "G\t" << row.map { |v| field(v) }.join("\t") << "\n"
      g["files"].each do |f|
        out << "H\t" << field(f["path"]) << "\t" << field(f["size"]) << "\t" << field(f["sha256"]) << "\n"
      end
    end
    out
  end

  # A tab or a newline in a value would split the record where it should not,
  # so validate refuses them and this only has to turn nil into nothing.
  def self.field(v)
    v.nil? ? "" : v.to_s
  end
end
