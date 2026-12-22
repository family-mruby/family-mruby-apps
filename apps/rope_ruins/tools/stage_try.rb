# frozen_string_literal: true

# Rope and Ruins: what can be done in a stage, by the game's own movement
# (lib/rr_player.rb). For tools/stage.rb and tools/editor.rb.

require_relative "../lib/rr_art"
require_relative "../lib/rr_map"
require_relative "../lib/rr_player"
require_relative "../lib/rr_world"

module StageTry
  module_function

  def dead?(map, p)
    y = p.y / 256
    y > map.h * 16 + 40 || map.at(p.x / 4096, (y - 4) / 16) == 94
  end

  # From each flag to the next (and to the goal), random play: columns, how
  # many of the tries got there, the fastest in seconds.
  def sections(map)
    flags = map.flags.each_slice(2).to_a
    goals = flags.drop(1).map(&:first)
    goals << map.goal_x if map.goal_x
    rng = Random.new(1)
    goals.each_with_index.map do |g, i|
      n = 600
      t = Array.new(n) { random_run(map, flags[i], g, rng) }.compact
      if t.empty?
        n = 4000
        t = Array.new(n) { random_run(map, flags[i], g, rng) }.compact
      end
      { from: flags[i][0] / 16, to: g / 16, tries: n, got: t.size, best: t.min }
    end
  end

  # One random run, with the creatures and three hearts as in the game; the
  # seconds it took, or nil.
  def random_run(map, from, target, rng)
    play(map, from, rng, 450) { |q, _| q.x / 256 >= target && q.ground }
  end

  # Plays on from a flag at random, two steps of the explorer a frame as the
  # game does, until the block says it is there. wander: goes left as well.
  def play(map, from, rng, frames, wander: false)
    q = RrPlayer.new(map)
    q.put(*from)
    w = RrWorld.new(map)
    hold = 0
    back = 0
    n = (1..frames).find do |_|
      back = 8 + rng.rand(wander ? 70 : 10) if back < -6 && rng.rand < (wander ? 0.02 : 0.008)
      back -= 1
      dx = q.rope && q.vx.negative? ? -1 : (back.positive? ? -1 : 1)
      dy = 0
      if q.rope
        q.press_jump if q.throw == 0 && q.vx.abs > 200 && (q.x - q.ax) * q.vx > 0 && rng.rand < 0.14
        dy = rng.rand < 0.75 ? -1 : 1 if rng.rand < 0.3
      elsif q.ground && w.foes.any? { |e| e.on && ((e.x / 16 - q.x / 256) * q.face).between?(0, 74) && (e.y / 16 - q.y / 256).abs < 26 } && rng.rand < 0.7
        q.press_rope if q.near < 0
        dx = 0
      else
        if q.ground && rng.rand < 0.12
          q.press_jump
          hold = 2 + rng.rand(12)
        end
        q.press_rope if q.near >= 0 && !q.ground && rng.rand < 0.22
      end
      hold -= 1
      2.times { q.step(dx, dy, hold.positive?) }
      q.look_for_hook
      break if w.step(q) || q.y / 256 > map.h * 16 + 40
      yield q, w
    end
    w.again                           # puts the fallen floors back in the map
    n && n / 30.0
  end

  # For each jewel: from the flag before it, how many of the wandering tries
  # took it.
  def jewels(map, tries = 1500)
    flags = map.flags.each_slice(2).to_a
    map.jewels.each_slice(2).map do |x, y|
      from = flags.select { |f| f[0] <= x }.last || flags.first
      rng = Random.new(1)
      got = Array.new(tries) { play(map, from, rng, 600, wander: true) { |q, _| (q.x / 256 - x).abs < 17 && (q.y / 256 - 13 - y).abs < 22 } }.compact
      { at: [x / 16, y / 16], from: from[0] / 16, tries: tries, got: got.size, best: got.min }
    end
  end

  # What is in reach from square (col, row): the ways of a few jumps and, for
  # each hook they can catch, the swing off it that lands furthest, as pixels
  # of the feet [x, y, x, y, ...]; and every square they can land on.
  def reach(map, col, row)
    p = RrPlayer.new(map)
    p.put(col * 16 + 8, row * 16 + 16)
    200.times { p.step(0, 0, false) unless p.ground }
    return { jumps: [], swings: [], land: [] } unless p.ground
    jumps = []
    land = {}
    swings = {}                       # [hook, way] => [how far, path]
    [1, -1].each do |dir|
      [0, RrPlayer::RUN].each do |run|
        [4, 30].each do |hold|
          path = jump(map, p, dir, run, hold, land) { |q| swing(map, q, dir, land, swings) }
          jumps << path if hold == 30 || run.zero?
        end
      end
    end
    { from: [p.x / 256, p.y / 256], jumps: jumps, swings: swings.values.map(&:last), land: land.keys }
  end

  def jump(map, from, dir, run, hold, land)
    q = from.dup
    q.instance_variable_set(:@vx, run * dir)
    q.instance_variable_set(:@face, dir)
    q.press_jump
    path = [q.x / 256, q.y / 256]
    (1..240).each do |n|
      q.step(dir, 0, n < hold)
      path << q.x / 256 << q.y / 256 if n.even? || q.ground
      q.look_for_hook
      yield q if q.near >= 0 && (n % 6).zero? && !q.ground
      break if dead?(map, q)
      if q.ground
        land[[q.x / 4096, (q.y / 256 - 1) / 16]] = true
        break
      end
    end
    path
  end

  # Catches the hook in reach and lets go at each moment that sends it on.
  def swing(map, from, dir, land, swings)
    q = from.dup
    hook = q.near
    q.press_rope
    path = [q.x / 256, q.y / 256]
    110.times do |n|
      q.step(dir, 0, false)
      path << q.x / 256 << q.y / 256 if n.even?
      return if dead?(map, q)
      break if n > 12 && q.vx * dir < 0 && (q.x - q.ax) * dir > 0
      next unless q.throw.zero? && q.vx * dir > 200 && (n % 3).zero?
      r = q.dup
      r.press_jump
      off = path.dup
      200.times do |m|
        r.step(dir, 0, true)
        off << r.x / 256 << r.y / 256 if m.even?
        break if r.ground || dead?(map, r)
      end
      next unless r.ground && !dead?(map, r)
      land[[r.x / 4096, (r.y / 256 - 1) / 16]] = true
      far = (r.x - from.x) * dir
      swings[[hook, dir]] = [far, off] if swings[[hook, dir]].nil? || far > swings[[hook, dir]][0]
    end
  end
end
