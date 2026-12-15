# Files here are UTF-8 even where the locale is unset (LANG=C in a bare container).
Encoding.default_external = Encoding::UTF_8

ROOT = __dir__

desc "Check every app in apps/ (runs before registry)"
task :validate do
  require_relative "tools/validate"
  errors = Validate.run(ROOT)
  if errors.empty?
    puts "validate: #{Dir.children(File.join(ROOT, 'apps')).size} apps, no problems"
  else
    errors.each { |e| warn "  #{e}" }
    abort "validate: #{errors.size} problem(s)"
  end
end

desc "Regenerate registry.json (and the device thumbnails) from apps/"
task registry: :validate do
  require_relative "tools/registry"
  data = Registry.build(ROOT)
  json = File.join(ROOT, "registry.json")
  tsv  = File.join(ROOT, "registry.tsv")
  File.write(json, Registry.render(data))
  File.write(tsv, Registry.render_tsv(data))
  puts "registry: wrote #{File.size(json)} + #{File.size(tsv)} bytes"
end

desc "Check that the checks still catch what they are meant to"
task :selftest do
  require_relative "tools/selftest"
  failures = Selftest.run(ROOT)
  if failures.empty?
    puts "selftest: #{Selftest::CASES.size} specimens, all caught"
  else
    failures.each { |f| warn "  #{f}" }
    abort "selftest: #{failures.size} check(s) no longer bite"
  end
end

desc "Fail when registry.json in the tree is not what apps/ generates"
task check_registry: :registry do
  # Both directions matter: a tracked file that regeneration changed, and a
  # generated file that was never committed at all (git diff says nothing
  # about an untracked file, so ask status as well).
  dirty = `git -C #{ROOT.inspect} status --porcelain -- registry.json apps`.split("\n")
  next if dirty.empty?
  dirty.each { |line| warn "  #{line}" }
  abort "registry.json, registry.tsv or a thumbnail is not what apps/ generates -- " \
        "run `rake registry` and commit the result"
end

desc "Download the Family mruby release, build the runtime image the app tools use, and fetch its API signatures"
task :setup do
  ruby File.join(ROOT, "tools", "fmrb_dev.rb"), "setup"
end

desc "Download the API type signatures of the release in runtime/release.env to .work/sig"
task :sig do
  ruby File.join(ROOT, "tools", "fmrb_dev.rb"), "sig"
end

desc "Test the device tools (tools/fmrb_dev/device.rb) against a fake board on a loopback port"
task :device_test do
  ruby File.join(ROOT, "tools", "device_test.rb")
end

desc "Test the runtime tools' argument checks (no docker needed)"
task :runtime_test do
  ruby File.join(ROOT, "tools", "runtime_test.rb")
end

desc "Copy the apps that left the firmware image from fmruby-core (FMRB_CORE=dir) into apps/"
task :from_core do
  ruby File.join(ROOT, "tools", "from_core.rb")
end

namespace :from_core do
  desc "Say which apps/ files differ from fmruby-core (FMRB_CORE=dir); change nothing"
  task :check do
    ruby File.join(ROOT, "tools", "from_core.rb"), "--check"
  end
end

desc "Check the RPG editor (tools/rpg_editor) against apps/rpg_demo's files: every file saved unchanged leaves no diff"
task :rpg_editor do
  ruby File.join(ROOT, "tools", "rpg_editor", "test", "run.rb")
end

task default: %i[selftest runtime_test check_registry]
