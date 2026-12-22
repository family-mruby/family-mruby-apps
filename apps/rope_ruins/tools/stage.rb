#!/usr/bin/env ruby
# frozen_string_literal: true

# Rope and Ruins: work on a stage's file (data/*.txt; what the characters
# mean is at the top of lib/rr_map.rb). Runs on the PC.
#
#   ruby apps/rope_ruins/tools/stage.rb check [FILE]
#       reads it as the game does, then tries it: from each flag, random
#       running, jumping and swinging, a few seconds. A stretch nobody gets
#       through is probably too hard, or not possible.
#   ruby apps/rope_ruins/tools/stage.rb watch [FILE] [--board]
#       starts the game (in the runtime; --board: on the default device), and
#       each time the file is saved checks it, sends it, and has the game
#       show it from where the explorer stands. Ctrl-C ends it.
#
# FILE is data/test.txt when left out.

APP = File.expand_path("..", __dir__)
ROOT = File.expand_path("../..", APP)
require "#{APP}/lib/rr_art"
require "#{APP}/lib/rr_map"
require "#{APP}/lib/rr_player"

def read(file)
  RrMap.new(File.read(file))
end

# One random run from a flag; the frame it got to the target, or nil.
def try_run(map, from, target, rng)
  q = RrPlayer.new(map)
  q.put(*from)
  hold = 0
  back = 0
  900.times do |s|
    q.look_for_hook if s.even?
    if q.rope
      q.press_jump if q.throw == 0 && q.vx > 200 && q.x > q.ax && rng.rand < 0.08
    else
      if q.ground && rng.rand < 0.06
        q.press_jump
        hold = 25
      end
      q.press_rope if q.near >= 0 && !q.ground && rng.rand < 0.12
      back = 20 if rng.rand < 0.004
    end
    back -= 1
    hold -= 1
    dx = q.rope && q.vx.negative? ? -1 : (back.positive? ? -1 : 1)
    q.step(dx, q.rope && rng.rand < 0.3 ? -1 : 0, hold.positive?)
    x = q.x / 256
    y = q.y / 256
    return nil if y > map.h * 16 + 40 || map.at(x / 16, (y - 4) / 16) == 94
    return s / 60.0 if x >= target && q.ground
  end
  nil
end

def check(file)
  map = read(file)
  puts "#{file}: #{map.w}x#{map.h}, #{map.flags.size / 2} flags, #{map.hooks.size / 2} hooks, #{map.targets.size / 2} targets"
  warn "  no goal (G)" unless map.goal_x
  flags = map.flags.each_slice(2).to_a
  goals = flags.drop(1).map(&:first)
  goals << map.goal_x if map.goal_x
  rng = Random.new(1)
  goals.each_with_index do |g, i|
    n = 600
    t = Array.new(n) { try_run(map, flags[i], g, rng) }.compact
    n = 4000 and t = Array.new(n) { try_run(map, flags[i], g, rng) }.compact if t.empty?
    say = t.empty? ? "NOBODY got through (of #{n})" : format("%5.1f %% got through, the fastest in %.1f s", t.size * 100.0 / n, t.min)
    puts format("  column %3d to %3d: %s", flags[i][0] / 16, g / 16, say)
  end
end

def watch(file, board)
  require "#{ROOT}/tools/fmrb_dev/runtime"
  require "#{ROOT}/tools/fmrb_dev/device"
  rt = FmrbDev::Runtime.new
  dev = FmrbDev::Devices.new(rt)
  if board
    dev.push("rope_ruins")
    dev.launch("rope_ruins")
  else
    rt.up
    rt.run_app("rope_ruins", settle_ms: 300)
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
        dev.push("rope_ruins")
        dev.input(%w[key l])
      else
        dest = File.join(rt.user_dir, "app", "usr", "rope_ruins", "data", File.basename(file))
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
file = File.expand_path(ARGV.shift || "#{APP}/data/test.txt")
begin
  case cmd
  when "check" then check(file)
  when "watch" then watch(file, board)
  else abort File.read(__FILE__)[/^# Rope and Ruins.*?(?=\n\n)/m].gsub(/^# ?/, "")
  end
rescue RuntimeError, Errno::ENOENT => e
  abort "#{file}: #{e.message}"
end
