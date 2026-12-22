#!/usr/bin/env ruby
# frozen_string_literal: true

# Swing Adventure: work on a stage's file (data/*.txt; what the characters
# mean is at the top of lib/rr_map.rb). Runs on the PC.
#
#   ruby apps/swing_adventure/tools/stage.rb check [FILE]
#       reads it as the game does, then tries it: from each flag, random
#       running, jumping and swinging, a few seconds. A stretch nobody gets
#       through is probably too hard, or not possible.
#   ruby apps/swing_adventure/tools/stage.rb watch [FILE] [--board]
#       starts the game (in the runtime; --board: on the default device), and
#       each time the file is saved checks it, sends it, and has the game
#       show it from where the explorer stands. Ctrl-C ends it.
#
# FILE is data/stage1.txt when left out. A page to draw in: tools/editor.rb.

APP = File.expand_path("..", __dir__)
ROOT = File.expand_path("../..", APP)
require_relative "stage_try"

# What to say of a stretch random play did not manage.
def found(way, where)
  way ? format("hard: a way %s was found, %.1f s", where, way) : "NO WAY #{where} was found"
end

def check(file)
  map = RrMap.new(File.read(file))
  puts "#{file}: #{map.w}x#{map.h}, #{map.flags.size / 2} flags, #{map.hooks.size / 2} hooks, #{map.foes.size / 3} creatures, " \
       "#{map.coins.size / 2} coins, #{map.cherries.size / 2} cherries, #{map.jewels.size / 2} jewels"
  warn "  no goal (G)" unless map.goal_x
  StageTry.sections(map).each do |s|
    say = s[:got].zero? ? found(s[:way], "through") : format("%5.1f %% got through, the fastest in %.1f s", s[:got] * 100.0 / s[:tries], s[:best])
    puts format("  column %3d to %3d: %s", s[:from], s[:to], say)
  end
  StageTry.jewels(map).each do |j|
    puts format("  jewel at %d,%d: %s from the flag at %d", *j[:at], j[:got].zero? ? found(j[:way], "to it") : format("%.1f %% took it, the fastest in %.1f s", j[:got] * 100.0 / j[:tries], j[:best]), j[:from])
  end
end

def watch(file, board)
  require "#{ROOT}/tools/fmrb_dev/runtime"
  require "#{ROOT}/tools/fmrb_dev/device"
  rt = FmrbDev::Runtime.new
  dev = FmrbDev::Devices.new(rt)
  if board
    dev.push("swing_adventure")
    dev.launch("swing_adventure")
  else
    rt.up
    rt.run_app("swing_adventure", settle_ms: 300)
  end
  puts "watching #{file}; save it to see it (Ctrl-C ends)"
  was = File.read(file)
  loop do
    sleep 0.3
    now = File.exist?(file) ? File.read(file) : was
    next if now == was
    was = now
    begin
      map = RrMap.new(now)
      if board
        dev.push("swing_adventure")
        dev.input(%w[key l])
      else
        dest = File.join(rt.user_dir, "app", "usr", "swing_adventure", "data", File.basename(file))
        File.write(dest, now)
        rt.input(%w[key l])
      end
      puts "#{Time.now.strftime('%H:%M:%S')} shown (#{map.w}x#{map.h})"
    rescue StandardError => e
      puts "#{Time.now.strftime('%H:%M:%S')} not shown: #{e.message}"
    end
  end
rescue Interrupt
  puts
end

cmd = ARGV.shift
board = !ARGV.delete("--board").nil?
file = File.expand_path(ARGV.shift || "#{APP}/data/stage1.txt")
begin
  case cmd
  when "check" then check(file)
  when "watch" then watch(file, board)
  else abort File.read(__FILE__)[/^# Swing Adventure.*?(?=\n\n)/m].gsub(/^# ?/, "")
  end
rescue RuntimeError, Errno::ENOENT => e
  abort "#{file}: #{e.message}"
end
