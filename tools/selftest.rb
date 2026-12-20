# Prove the checks still bite.
#
# A validator that quietly stops catching things is worse than no validator:
# CI stays green and the bad app ships. So each check gets a specimen that is
# broken in exactly one way, and the run fails unless the expected complaint
# comes back.
#
# The specimens are made by copying apps/ into a temporary tree and damaging
# the copy, so nothing here can touch the real apps.

require "fileutils"
require "tmpdir"
require "zlib"
require_relative "validate"

module Selftest
  # [name, what to do to the copied tree, a fragment of the expected message]
  CASES = [
    ["duplicate app_id", ->(d) {
      FileUtils.cp_r("#{d}/apps/paint_pad", "#{d}/apps/paint_pad2")
      FileUtils.mv("#{d}/apps/paint_pad2/paint_pad.app.toml", "#{d}/apps/paint_pad2/paint_pad2.app.toml")
      FileUtils.mv("#{d}/apps/paint_pad2/paint_pad.app.rb",   "#{d}/apps/paint_pad2/paint_pad2.app.rb")
      FileUtils.mv("#{d}/apps/paint_pad2/paint_pad.png",      "#{d}/apps/paint_pad2/paint_pad2.png")
    }, "is already used by"],

    ["missing required key", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_author = .*$/, "")
    }, "missing app_author"],

    ["no script file", ->(d) {
      FileUtils.rm("#{d}/apps/paint_pad/paint_pad.app.rb")
    }, "no paint_pad.app."],

    ["misspelt app_env", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_env = .*$/, 'app_env = ["retro", "moderrn"]')
    }, "app_env \"moderrn\" is not one of"],

    ["app_id not matching the directory", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_id = .*$/, 'app_id = "paintpad"')
    }, "does not match the directory name"],

    ["bad version", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_version = .*$/, 'app_version = "1.0"')
    }, "is not <n>.<n>.<n>"],

    ["a tab in a field", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_author = .*$/,
          %(app_author = "some\tone"))
    }, "contains a tab or a newline"],

    ["unknown licence", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_license = .*$/, 'app_license = "MIT-ish"')
    }, "is not an SPDX identifier"],

    ["screen it cannot fit", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_min_width = .*$/, "app_min_width = 640")
    }, "does not fit retro"],

    ["stack outside the device's range", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", "task_stack_kb = 128")
    }, "outside the device's 16..64 KB range"],

    ["app_files escaping the directory", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_files = ["../../LICENSE"]')
    }, "escapes the app directory"],

    ["missing screenshot", ->(d) {
      FileUtils.rm("#{d}/apps/paint_pad/paint_pad.png")
    }, "is missing"],

    # A capture of a whole screen is fine now that the store shows pictures
    # at their size; app_image_full_size, which used to let one through, is
    # read and ignored so that the manifests that say it still pass.
    ["a picture the size of a screen", ->(d) {
      FileUtils.cp("#{d}/apps/wide_only/wide_only.png",
                   "#{d}/apps/paint_pad/paint_pad.png")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", "app_image_full_size = true")
    }, :no_error],

    ["several pictures", ->(d) {
      FileUtils.cp("#{d}/apps/wide_only/wide_only.png", "#{d}/apps/paint_pad/shot2.png")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_images = ["paint_pad.png", "shot2.png"]')
    }, :no_error],

    ["more than four pictures", ->(d) {
      %w[a b c d].each { |n| FileUtils.cp("#{d}/apps/paint_pad/paint_pad.png", "#{d}/apps/paint_pad/#{n}.png") }
      add("#{d}/apps/paint_pad/paint_pad.app.toml",
          'app_images = ["paint_pad.png", "a.png", "b.png", "c.png", "d.png"]')
    }, "4 at most"],

    ["a listed picture that is not there", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_images = ["paint_pad.png", "nope.png"]')
    }, "nope.png is missing"],

    ["a picture larger than a screen", ->(d) {
      png = File.binread("#{d}/apps/paint_pad/paint_pad.png")
      png[16, 8] = [1280, 720].pack("NN")   # IHDR width and height
      File.binwrite("#{d}/apps/paint_pad/paint_pad.png", png)
    }, "640x480 at most"],

    ["a picture file too heavy to fetch", ->(d) {
      png = File.binread("#{d}/apps/paint_pad/paint_pad.png")
      File.binwrite("#{d}/apps/paint_pad/paint_pad.png", png + ("\0" * 70_000))
    }, "65536 bytes at most"],

    # The source is not judged at all any more (validate.rb's header says why),
    # so what the app's Ruby contains cannot fail validation.
    ["a regexp in the source is not validation's business", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.rb", 'PATTERN = /ab+c/')
    }, :no_error],

    ["no sidecar manifest", ->(d) {
      FileUtils.rm("#{d}/apps/hello_store/hello_store.app.toml")
    }, "needs a sidecar manifest"],

    ["keys duplicated into a comment fence", ->(d) {
      path = "#{d}/apps/hello_store/hello_store.app.rb"
      File.write(path, "#---fmrb\n# app_id = \"hello_store\"\n#---\n" + File.read(path))
    }, "keep the keys in the .app.toml only"],

    # ---- stamp packs ----

    ["a stamp pack needs no script", ->(d) {
      # stamps_basic as committed has none; nothing may complain about that.
    }, :no_error],

    ["a stamp pack with a script", ->(d) {
      FileUtils.cp("#{d}/apps/hello_store/hello_store.app.rb", "#{d}/apps/stamps_basic/stamps_basic.app.rb")
    }, "is pictures only"],

    ["a stamp pack without stamps", ->(d) {
      Dir.glob("#{d}/apps/stamps_basic/*.png").each { |f| FileUtils.rm(f) unless File.basename(f) == "stamps_basic.png" }
    }, "needs at least one stamp"],

    ["a stamp pack for retro", ->(d) {
      sub("#{d}/apps/stamps_basic/stamps_basic.app.toml", /^app_env = .*$/, 'app_env = ["retro", "modern", "web"]')
    }, "cannot list retro"],

    ["a stamp pack in another category", ->(d) {
      sub("#{d}/apps/stamps_basic/stamps_basic.app.toml", /^app_category = .*$/, 'app_category = "media"')
    }, "takes app_category = \"stamp\""],

    ["the stamp category for an app", ->(d) {
      sub("#{d}/apps/paint_pad/paint_pad.app.toml", /^app_category = .*$/, 'app_category = "stamp"')
      add("#{d}/apps/paint_pad/paint_pad.app.toml", "stamp_pack = false")
    }, "is for stamp packs"],

    ["a stamp too large", ->(d) {
      # paint_pad's picture is 262x172 and far over 8 KB
      FileUtils.cp("#{d}/apps/paint_pad/paint_pad.png", "#{d}/apps/stamps_basic/99_big.png")
    }, "48x48 at most"],

    ["a stamp too heavy", ->(d) {
      # 48x48 is allowed, but RGBA noise does not compress: about 9 KB
      rnd = Random.new(1)
      raw = (0...48).map { "\x00".b + rnd.bytes(48 * 4) }.join
      chunk = ->(t, data) { [data.bytesize].pack("N") + t + data + [Zlib.crc32(t + data)].pack("N") }
      File.binwrite("#{d}/apps/stamps_basic/99_noise.png",
                    "\x89PNG\r\n\x1a\n".b + chunk.("IHDR", [48, 48, 8, 6, 0, 0, 0].pack("NNC5")) +
                    chunk.("IDAT", Zlib::Deflate.deflate(raw)) + chunk.("IEND", ""))
    }, "8192 at most"],

    ["a stamp that is not a PNG", ->(d) {
      File.write("#{d}/apps/stamps_basic/99_text.png", "not a picture")
    }, "99_text.png is not a PNG"],

    ["a stamp the device cannot decode", ->(d) {
      png = File.binread("#{d}/apps/stamps_basic/01_smile.png")
      png.setbyte(28, 1)   # IHDR interlace method: Adam7
      File.binwrite("#{d}/apps/stamps_basic/01_smile.png", png)
    }, "interlaced"],

    ["a stamp with an awkward name", ->(d) {
      FileUtils.cp("#{d}/apps/stamps_basic/01_smile.png", "#{d}/apps/stamps_basic/Smile Face.PNG")
    }, "a stamp's name must be"],

    ["a file name too long for the device", ->(d) {
      long = "#{'a' * 44}.txt"
      File.write("#{d}/apps/paint_pad/#{long}", "x")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["#{long}"]))
    }, "the most it can hold"],

    ["a stamp pack whose store picture has another name", ->(d) {
      add("#{d}/apps/stamps_basic/stamps_basic.app.toml", 'app_image = "01_smile.png"')
    }, "must be stamps_basic.png"],

    ["a stamp pack with more pictures for the store", ->(d) {
      add("#{d}/apps/stamps_basic/stamps_basic.app.toml", 'app_images = ["stamps_basic.png", "01_smile.png"]')
    }, "must be stamps_basic.png"],

    # ---- dependencies and the firmware version ----

    ["a dependency that is not in the registry", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_requires = ["no_such_app"]')
    }, "is not an app in this registry"],

    ["an app that requires itself", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_requires = ["paint_pad"]')
    }, "lists the app itself"],

    ["dependencies that go round in a loop", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_requires = ["hello_store"]')
      add("#{d}/apps/hello_store/hello_store.app.toml", 'app_requires = ["wide_only"]')
      add("#{d}/apps/wide_only/wide_only.app.toml", 'app_requires = ["paint_pad"]')
    }, "goes round in a loop"],

    ["a dependency that does not run where the app does", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_requires = ["stamps_basic"]')
    }, "which does not list retro"],

    ["a dependency given as a string", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_requires = "hello_store"')
    }, "app_requires must be an array"],

    ["a dependency chain without a loop", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml", 'app_requires = ["paint_pad"]')
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_requires = ["hello_store"]')
    }, :no_error],

    # ---- the lowest version of a dependency (app_requires_min) ----

    ["a lowest version the dependency here meets", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml",
          %(app_requires = ["paint_pad"]\napp_requires_min = { paint_pad = "1.1.0" }))
    }, :no_error],

    ["a lowest version newer than the dependency here", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml",
          %(app_requires = ["paint_pad"]\napp_requires_min = { paint_pad = "1.10.0" }))
    }, "but paint_pad here is only 1.1.0"],

    ["a lowest version for an app not in app_requires", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml",
          %(app_requires = ["paint_pad"]\napp_requires_min = { hello_store = "1.0.0" }))
    }, "which app_requires does not list"],

    ["a lowest version that is not <n>.<n>.<n>", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml",
          %(app_requires = ["paint_pad"]\napp_requires_min = { paint_pad = "1.1" }))
    }, "paint_pad = \"1.1\" is not <n>.<n>.<n>"],

    ["a lowest version given as a string", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml",
          %(app_requires = ["paint_pad"]\napp_requires_min = "1.1.0"))
    }, "app_requires_min must be an inline table"],

    ["a lowest version given as a number", ->(d) {
      add("#{d}/apps/wide_only/wide_only.app.toml",
          %(app_requires = ["paint_pad"]\napp_requires_min = { paint_pad = 1 }))
    }, "inline table entries must be key = \"string\""],

    ["a firmware version that is not <n>.<n>.<n>", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_min_os = "3.3"')
    }, "app_min_os \"3.3\" is not"],

    ["a firmware version given as a number", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", "app_min_os = 3")
    }, "app_min_os 3 is not"],

    ["an app still being made", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'stage = "dev"')
    }, :no_error],

    ["a stage that is not dev", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'stage = "beta"')
    }, "stage \"beta\" is not"],

    # ---- files in directories (app_files "dir/") ----

    ["a directory of files with a new enough firmware", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets/maps")
      File.write("#{d}/apps/paint_pad/assets/a.txt", "a")
      File.write("#{d}/apps/paint_pad/assets/maps/b.txt", "b")
      File.write("#{d}/apps/paint_pad/assets/.hidden", "not listed")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets/"]\napp_min_os = "3.4.0"))
    }, :no_error],

    ["a directory of files without app_min_os", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets")
      File.write("#{d}/apps/paint_pad/assets/a.txt", "a")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_files = ["assets/"]')
    }, "say app_min_os = \"3.4.0\""],

    ["a file in a directory with an older app_min_os", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets")
      File.write("#{d}/apps/paint_pad/assets/a.txt", "a")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets/a.txt"]\napp_min_os = "3.3.0"))
    }, "app_min_os \"3.3.0\" is older"],

    ["a listed directory that is not there", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets/"]\napp_min_os = "3.4.0"))
    }, "is not a directory"],

    ["a directory listed without its slash", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets")
      File.write("#{d}/apps/paint_pad/assets/a.txt", "a")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets"]\napp_min_os = "3.4.0"))
    }, "write it as \"assets/\""],

    ["a listed directory with no files in it", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets/empty")
      File.write("#{d}/apps/paint_pad/assets/.keep", "")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets/"]\napp_min_os = "3.4.0"))
    }, "holds no files"],

    ["a path with a \".\" part", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets")
      File.write("#{d}/apps/paint_pad/assets/a.txt", "a")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["./assets/a.txt"]\napp_min_os = "3.4.0"))
    }, "has an empty or \".\" part"],

    ["a link in a listed directory leading out", ->(d) {
      FileUtils.mkdir_p("#{d}/apps/paint_pad/assets")
      File.write("#{d}/apps/paint_pad/assets/a.txt", "a")
      File.symlink("#{d}/apps/hello_store/hello_store.app.rb", "#{d}/apps/paint_pad/assets/b.rb")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets/"]\napp_min_os = "3.4.0"))
    }, "leads out of the app directory"],

    ["a file deep in a listed directory too long for the device", ->(d) {
      deep = "#{d}/apps/paint_pad/assets/#{'b' * 20}"
      FileUtils.mkdir_p(deep)
      File.write("#{deep}/#{'c' * 20}.txt", "c")
      add("#{d}/apps/paint_pad/paint_pad.app.toml", %(app_files = ["assets/"]\napp_min_os = "3.4.0"))
    }, "the most it can hold"],

    ["a table in the manifest", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", "[extra]\nkey = 1")
    }, "tables are not supported"],

    ["a gem without its licence file", ->(d) {
      FileUtils.rm("#{d}/gems/rack-3.2.9/MIT-LICENSE")
    }, "the licence file MIT-LICENSE is not there"],

    ["a gem's .mrb of no stated version", ->(d) {
      FileUtils.cp("#{d}/gems/rack-3.2.9/mrb/0400/lib/rack.mrb", "#{d}/gems/rack-3.2.9/lib/rack.mrb")
    }, "is a .mrb outside mrb/RRRR/"],

    ["a gem's .mrb in the set of another version", ->(d) {
      FileUtils.mv("#{d}/gems/rack-3.2.9/mrb/0400", "#{d}/gems/rack-3.2.9/mrb/0300")
    }, "not RITE0300"],

    ["app_gems naming a gem gems/ does not have", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_gems = ["sinatraa"]')
    }, "app_gems \"sinatraa\" is not a gem in gems/"],

    ["app_gems as a string", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_gems = "sinatra"')
    }, "app_gems must be a non-empty array"],

    ["app_gems naming a gem in gems/", ->(d) {
      add("#{d}/apps/paint_pad/paint_pad.app.toml", 'app_gems = ["sinatra"]')
    }, :no_error],
  ].freeze

  def self.sub(path, re, repl)
    File.write(path, File.read(path).sub(re, repl))
  end

  def self.add(path, line)
    File.write(path, "#{File.read(path)}\n#{line}\n")
  end

  def self.run(root)
    failures = []

    clean = Validate.run(root)
    failures << "the tree as committed does not pass: #{clean.join('; ')}" unless clean.empty?

    CASES.each do |name, damage, expected|
      Dir.mktmpdir("fmrb-selftest") do |dir|
        FileUtils.cp_r("#{root}/apps", dir)
        FileUtils.cp_r("#{root}/gems", dir) if File.directory?("#{root}/gems")
        damage.call(dir)
        errors = Validate.run(dir)
        if expected == :no_error
          # The other direction: this specimen must stay clean. A check that
          # fires on ordinary code is as bad as one that never fires.
          failures << "#{name}: expected no complaint, got #{errors.inspect}" unless errors.empty?
        elsif errors.none? { |e| e.include?(expected) }
          failures << "#{name}: expected a complaint containing #{expected.inspect}, got " +
                      (errors.empty? ? "nothing" : errors.inspect)
        end
      end
    end

    SD_OK_CASES.each do |name, line, want|
      Dir.mktmpdir("fmrb-selftest") do |dir|
        FileUtils.cp_r("#{root}/apps/paint_pad", dir)
        add("#{dir}/paint_pad/paint_pad.app.rb", line)
        got = Validate.sd_ok?(Manifest.load("#{dir}/paint_pad"))
        failures << "sd_ok, #{name}: expected #{want}, got #{got}" unless got == want
      end
    end

    failures
  end

  # [name, a line added to an app's .rb, whether it is still sd_ok]
  # (Validate.sd_ok?: the registry's mark that a store may put it on the SD card)
  SD_OK_CASES = [
    ["names /app/usr", 'DIR = "/app/usr/paint_pad"', false],
    ["lists /app/usr", 'ROOT = "/app/usr"', false],
    ["only in a comment", '# it used to be in /app/usr/paint_pad', true],
    ["asks the firmware first", 'D = FmrbApp.respond_to?(:app_dir) ? FmrbApp.app_dir : "/app/usr/paint_pad"', true],
  ].freeze
end
