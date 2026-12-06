#!/usr/bin/env ruby
# frozen_string_literal: true

# Run apps on the released Family mruby without building any firmware: the
# command-line side of what tools/mcp_server.rb gives Claude Code.
#
#   ruby tools/fmrb_dev.rb setup            download the release .deb, build the image, fetch sig
#   ruby tools/fmrb_dev.rb sig [--force]    fetch the release's API signatures to .work/sig
#   ruby tools/fmrb_dev.rb up [--rebuild]   start the runtime container (setup if needed)
#   ruby tools/fmrb_dev.rb down             stop it
#   ruby tools/fmrb_dev.rb status
#   ruby tools/fmrb_dev.rb run APP          copy apps/APP (or a directory) to /app/usr/<id>/ and start it
#   ruby tools/fmrb_dev.rb ps
#   ruby tools/fmrb_dev.rb kill PID
#   ruby tools/fmrb_dev.rb shot [OUT.png]   the screen (default .work/screen.png)
#   ruby tools/fmrb_dev.rb input CMD...     e.g. click 40 60 sleep 300 text "hello" key enter
#   ruby tools/fmrb_dev.rb crop X Y W H OUT.png [IN.png]
#                                           cut a rectangle out of a screenshot (default .work/screen.png),
#                                           e.g. an app's window for its apps/<id>/<id>.png
#   ruby tools/fmrb_dev.rb log [N]          the last N lines of the runtime's log
#   ruby tools/fmrb_dev.rb validate APP     rake validate's checks for one app
#
# Settings (.env at the top of the checkout, not in git): FMRB_APPS_PORT,
# FMRB_APPS_CONTAINER, FMRB_KEYBOARD (us/jp), FMRB_LANGUAGE (en/ja),
# FMRB_ARCH (amd64/arm64).

require "json"
require_relative "fmrb_dev/runtime"

def usage
  puts File.read(__FILE__)[/^# Run apps.*?(?=\nrequire)/m].gsub(/^# ?/, "")
end

def main(args)
  rt = FmrbDev::Runtime.new
  log = ->(s) { warn "fmrb_dev: #{s}" }
  cmd = args.shift
  case cmd
  when "setup"
    rt.check_docker
    t = Time.now
    r = rt.build_image(rebuild: args.include?("--rebuild"), log: log)
    puts "setup: image #{rt.config.image} #{r} (#{(Time.now - t).round(1)} s)"
    puts "setup: signatures #{FmrbDev::Sig.fetch(rt.config, log: log)} in #{rt.rel(FmrbDev::Sig.dir(rt.config))}"
  when "sig"
    r = FmrbDev::Sig.fetch(rt.config, force: args.include?("--force"), log: log)
    puts "sig: #{r}, #{rt.rel(FmrbDev::Sig.dir(rt.config))} is #{FmrbDev::Sig.version(rt.config)}"
  when "up"
    r = rt.up(rebuild: args.include?("--rebuild"), log: log)
    puts "up: #{JSON.generate(r)}"
  when "down" then puts "down: #{JSON.generate(rt.down)}"
  when "status"
    puts "status: container #{rt.config.container} #{rt.container_state || 'absent'}, image #{rt.config.image} " \
         "#{rt.image_present? ? 'present' : 'not built'}, debug port 127.0.0.1:#{rt.config.port}"
  when "run"
    puts JSON.pretty_generate(rt.run_app(args.shift))
  when "ps" then puts JSON.pretty_generate(rt.ps)
  when "kill" then puts JSON.generate(rt.kill(args.shift))
  when "shot"
    out = args.shift || File.join(rt.config.work, "screen.png")
    s = rt.screenshot
    File.binwrite(out, s[:png])
    puts "shot: #{out} (#{s[:width]}x#{s[:height]})"
  when "input"
    puts "input: #{JSON.generate(rt.input(args))}"
  when "crop"
    x, y, w, h = args.shift(4).map { |v| Integer(v) }
    out = args.shift or abort "crop X Y W H OUT.png [IN.png]"
    src = args.shift || File.join(rt.config.work, "screen.png")
    require_relative "gen_thumb"
    sw, sh, rows = FmrbPng.read_rgb(src)
    abort "crop: #{x},#{y} #{w}x#{h} is not inside #{src} (#{sw}x#{sh})" if
      w < 1 || h < 1 || x.negative? || y.negative? || x + w > sw || y + h > sh
    px = (y...(y + h)).map { |r| rows[r].byteslice(x * 3, w * 3).unpack("C*").each_slice(3).to_a }
    GenThumb.write_png(out, px)
    puts "crop: #{out} (#{w}x#{h} from #{src})"
  when "validate"
    r = rt.validate(args.shift)
    puts JSON.pretty_generate(r)
    exit 1 unless r[:ok]
  when nil, "-h", "--help" then usage
  else abort "unknown command #{cmd} (see --help)"
  end
rescue FmrbDev::Error => e
  abort "fmrb_dev: #{e.message}"
end

main(ARGV.dup)
