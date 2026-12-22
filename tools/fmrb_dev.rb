#!/usr/bin/env ruby
# frozen_string_literal: true

# Run apps on the released Family mruby without building any firmware: the
# command-line side of what tools/mcp_server.rb gives Claude Code.
#
#   ruby tools/fmrb_dev.rb setup            download the release .deb, build the image, fetch sig
#   ruby tools/fmrb_dev.rb sig [--force]    fetch the release's API signatures to .work/sig
#   ruby tools/fmrb_dev.rb up [--rebuild] [--screen WxH]
#                                           start the runtime container (setup if needed); WxH is
#                                           320x240 (Retro), 426x240 (Modern, the default) or
#                                           640x360 (P4-Nano), from Family mruby 3.3.0 on. A runtime
#                                           up at another size is restarted at this one; without
#                                           --screen a running one keeps its size
#   ruby tools/fmrb_dev.rb down             stop it
#   ruby tools/fmrb_dev.rb status
#   ruby tools/fmrb_dev.rb run APP          copy apps/APP (or a directory) to /app/usr/<id>/ and start it
#                                           (the apps its app_requires names are copied first)
#   ruby tools/fmrb_dev.rb ps [--json]     the apps: pid, name, state, engine, VM pool used/peak/total
#   ruby tools/fmrb_dev.rb kill PID
#   ruby tools/fmrb_dev.rb shot [OUT.png]   the screen (default .work/screen.png)
#   ruby tools/fmrb_dev.rb input CMD...     e.g. click 40 60 sleep 300 text "hello" key enter
#   ruby tools/fmrb_dev.rb crop X Y W H OUT.png [IN.png]
#                                           cut a rectangle out of a screenshot (default .work/screen.png),
#                                           e.g. an app's window for its apps/<id>/<id>.png
#   ruby tools/fmrb_dev.rb log [N]          the last N lines of the runtime's log
#   ruby tools/fmrb_dev.rb validate APP     rake validate's checks for one app
#
# A board over Wi-Fi (Modern: Tab5, P4-Nano); --device NAME picks one, else the default:
#
#   ruby tools/fmrb_dev.rb device add NAME IP [PAIR_CODE]   register it (pair a release build)
#   ruby tools/fmrb_dev.rb device list | forget NAME
#   ruby tools/fmrb_dev.rb device push APP [--overwrite]
#                                           send apps/APP to /app/usr/<id>/ (what differs), and first
#                                           what its app_requires names (a dependency the App Store
#                                           installed is kept when at least app_requires_min);
#                                           refuses an app the App Store installed unless --overwrite
#   ruby tools/fmrb_dev.rb device run APP       start it (a running copy is stopped first)
#   ruby tools/fmrb_dev.rb device ps [--json]   the apps: pid, name, state, engine, VM pool
#                                           used/peak/total (KB), the lowest free stack (bytes)
#   ruby tools/fmrb_dev.rb device info [--json] [--no-fs]
#                                           the board: memory, versions, storage (--no-fs leaves the
#                                           filesystems out), apps against the slots, the display's tables
#   ruby tools/fmrb_dev.rb device kill PID|APP | remove APP [--force]
#                                           (remove refuses an app the App Store installed unless --force)
#   ruby tools/fmrb_dev.rb device shot [OUT.jpg]
#   ruby tools/fmrb_dev.rb device record SECONDS [OUT.mp4] [--mjpeg] [--scale N]
#                                           the screen as a video, without sound (default
#                                           .work/device.mp4; Ctrl-C ends it early). Needs ffmpeg.
#                                           --mjpeg: for a board that does not send H.264; it slows
#                                           a game more. --scale: 1 to 8, default 3
#   ruby tools/fmrb_dev.rb device input CMD...
#
# Devices and tokens are kept per user in ~/.config/fmrb/ (FMRB_CONFIG_DIR),
# never in the checkout.
#
# Settings (.env at the top of the checkout, not in git): FMRB_APPS_PORT,
# FMRB_APPS_CONTAINER, FMRB_KEYBOARD (us/jp), FMRB_LANGUAGE (en/ja),
# FMRB_ARCH (amd64/arm64).

require "json"
require_relative "fmrb_dev/runtime"
require_relative "fmrb_dev/crop"
require_relative "fmrb_dev/device"
require_relative "fmrb_dev/record"
require_relative "fmrb_dev/table"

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
    screen = nil
    if (i = args.index("--screen"))
      screen = args[i + 1] or abort "up --screen WxH (#{FmrbDev::Runtime::SCREENS.join(', ')})"
    elsif (a = args.find { |x| x.start_with?("--screen=") })
      screen = a.delete_prefix("--screen=")
    end
    r = rt.up(rebuild: args.include?("--rebuild"), screen: screen, log: log)
    puts "up: #{JSON.generate(r)}"
  when "down" then puts "down: #{JSON.generate(rt.down)}"
  when "status"
    puts "status: container #{rt.config.container} #{rt.container_state || 'absent'}, image #{rt.config.image} " \
         "#{rt.image_present? ? 'present' : 'not built'}, debug port 127.0.0.1:#{rt.config.port}"
  when "run"
    puts JSON.pretty_generate(rt.run_app(args.shift))
  when "ps"
    apps = rt.ps
    puts args.include?("--json") ? JSON.pretty_generate(apps) : FmrbDev::Table.ps(apps)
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
    FmrbDev::Crop.write(src, x, y, w, h, out)
    puts "crop: #{out} (#{w}x#{h} from #{src})"
  when "validate"
    r = rt.validate(args.shift)
    puts JSON.pretty_generate(r)
    exit 1 unless r[:ok]
  when "device" then device(rt, args)
  when nil, "-h", "--help" then usage
  else abort "unknown command #{cmd} (see --help)"
  end
rescue FmrbDev::Error => e
  abort "fmrb_dev: #{e.message}"
end

def device(rt, args)
  dev = FmrbDev::Devices.new(rt)
  name = nil
  if (i = args.index("--device"))
    name = args[i + 1]
    args.slice!(i, 2)
  end
  sub = args.shift
  out = case sub
        when "add"
          n, ip, code = args
          abort "device add NAME IP [PAIR_CODE]" unless n && ip
          dev.add(name: n, ip: ip, pair_code: code)
        when "list" then dev.list
        when "forget" then dev.remove(args.shift.to_s)
        when "push"
          over = !args.delete("--overwrite").nil?
          dev.push(args.shift, device: name, overwrite: over)
        when "run" then dev.launch(args.shift, device: name)
        when "ps", "info"
          r = sub == "ps" ? dev.ps(device: name) : dev.info(device: name, fs: !args.include?("--no-fs"))
          if args.include?("--json")
            r.except(:table)
          else
            puts "#{r[:device]}:"
            puts r[:table]
            return
          end
        when "kill"
          a = args.shift.to_s
          a.match?(/\A\d+\z/) ? dev.kill(pid: a.to_i, device: name) : dev.kill(app: a, device: name)
        when "remove"
          force = !args.delete("--force").nil?
          dev.remove_app(args.shift, device: name, force: force)
        when "shot"
          r = dev.screenshot(device: name)
          file = args.shift || File.join(rt.config.work, "device_screen.jpg")
          File.binwrite(file, r[:jpeg])
          { device: r[:device], screen: r[:size], file: file }
        when "record"
          mode = args.delete("--mjpeg") ? :mjpeg : :h264
          scale = (i = args.index("--scale")) ? args.slice!(i, 2)[1].to_i : 3
          secs = args.shift.to_f
          file = args.shift || File.join(rt.config.work, "device.mp4")
          warn "fmrb_dev: recording #{secs} s" if secs.positive?
          dev.record(secs, file, device: name, mode: mode, scale: scale)
        when "input" then dev.input(args, device: name)
        else abort "device add|list|forget|push|run|ps|info|kill|remove|shot|record|input (see --help)"
        end
  puts JSON.pretty_generate(out)
end

main(ARGV.dup)
