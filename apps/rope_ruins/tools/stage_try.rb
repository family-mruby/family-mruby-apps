# frozen_string_literal: true

# Swing Adventure: what can be done in a stage, by the game's own movement
# (lib/rr_player.rb). For tools/stage.rb and tools/editor.rb.

require_relative "../lib/rr_art"
require_relative "../lib/rr_map"
require_relative "../lib/rr_player"
require_relative "../lib/rr_boss"
require_relative "../lib/rr_world"

module StageTry
  module_function

  def dead?(map, p)
    y = p.y / 256
    y > map.h * 16 + 40 || map.at(p.x / 4096, (y - 4) / 16) == 94
  end

  # From each flag to the next (and to the goal), random play: columns, how
  # many of the tries got there, the fastest in seconds. Where none does, a way
  # is looked for (way: its seconds, or nil).
  def sections(map)
    flags = map.flags.each_slice(2).to_a
    goals = flags.drop(1)
    goals << [map.goal_x + 8, map.goal_y] if map.goal_x
    rng = Random.new(1)
    goals.each_with_index.map do |g, i|
      if map.boss && g.equal?(goals.last)
        got = Array.new(40) { |k| shut(map); fight(at_flag(map, flags[i]), g, Random.new(k)) }.compact
        shut(map)
        next { from: flags[i][0] / 16, to: g[0] / 16, tries: 40, got: got.size, best: got.map(&:size).min&./(30.0), way: nil }
      end
      n = 600
      t = Array.new(n) { random_run(map, flags[i], g, rng) }.compact
      found = t.empty? ? way(at_flag(map, flags[i]), 25) { |st| there?(st[1], g) } : nil
      { from: flags[i][0] / 16, to: g[0] / 16, tries: n, got: t.size, best: t.min, way: found && found[0].size / 30.0 }
    end
  end

  # One random run, with the creatures and three hearts as in the game; the
  # seconds it took, or nil.
  def random_run(map, from, target, rng)
    play(map, from, rng, 450) { |q, _| there?(q, target) }
  end

  # At a flag or the door, or past it on the ground.
  def there?(q, to)
    dx = q.x / 256 - to[0]
    dy = (q.y / 256 - to[1]).abs
    (dx.abs < 10 && dy < 48) || (dx >= 0 && dx < 200 && dy < 64 && q.ground)
  end

  # Plays on from a flag at random, two steps of the explorer a frame as the
  # game does, until the block says it is there. wander: goes left as well.
  def play(map, from, rng, frames, wander: false)
    q = RrPlayer.new(map)
    q.put(*from)
    w = RrWorld.new(map)
    w.again(from[1])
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

  # Looks for a way: keeps the soonest state met in each part of the stage
  # (3 squares by 3, on the rope or not, by the beat of what moves), and goes on from a random one of
  # them, seconds long. The block says when it is there. A way is an Array of
  # frames [keys held, keys pressed] (held 1 left 2 right 4 up 8 down 16 jump;
  # pressed 1 jump 2 rope), nil when none is found. state: [map, player,
  # world], not changed; the state at the end comes back as well.
  def way(state, seconds, rng = Random.new(1), worth: ->(_) { 0 })
    seen = {}
    list = []
    moves = state[2].movers.size + state[2].stones.size + state[0].clouds.size > 0
    keep = lambda do |st, path|
      q = st[1]
      # where things move, when one is there matters as well
      beat = moves && !q.rope ? path[1] / 25 % 7 : 0
      k = [q.x / 12_288, q.y / 12_288, q.rope, st[2].got_jewels, beat]
      cost = path[1] - worth.(st)
      old = seen[k]
      return if old && old[2] <= cost
      e = [Marshal.dump(st), path, cost, 0]
      old ? list[old[4]] = e << old[4] : (e << list.size; list << e)
      seen[k] = e
    end
    keep.(state, [nil, 0])
    best = nil
    stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    while Process.clock_gettime(Process::CLOCK_MONOTONIC) < stop
      e = Array.new(3) { list[rng.rand(list.size)] }.min_by { |x| x[3] }
      e[3] += 1
      next if best && e[2] >= best[2]
      st = Marshal.load(e[0])
      path = e[1]
      hand = Hand.new(rng)
      70.times do |n|
        f = hand.frame(st[1], st[2])
        break unless frame(st, f)
        path = [path, path[1] + 1, f]
        if yield(st)
          c = path[1] - worth.(st)
          best = [path, Marshal.load(Marshal.dump(st)), c] if best.nil? || c < best[2]
          break
        end
        keep.(st, path) if n % 3 == 2
      end
    end
    return nil unless best
    frames = []
    path = best[0]
    while path[2]
      frames.unshift(path[2])
      path = path[0]
    end
    [frames, best[1]]
  end

  # One frame of the game with these keys; false when it cost the try.
  def frame(state, keys)
    map, q, w = state
    k, e = keys
    q.press_jump if e & 1 > 0
    q.press_rope if e & 2 > 0
    dx = (k >> 1 & 1) - (k & 1)
    dy = (k >> 3 & 1) - (k >> 2 & 1)
    2.times { q.step(dx, dy, k & 16 > 0) }
    q.look_for_hook
    !(w.step(q) || q.y / 256 > map.h * 16 + 40)
  end

  # Presses keys at random, but keeps to a thing for a while as a hand does.
  class Hand
    def initialize(rng)
      @r = rng
      @dir = rng.rand < 0.72 ? 1 : -1
      @hold = 0
      @dy = 0
      @for = 0
      @jumpy = 0.02 + rng.rand * 0.1
    end

    def frame(q, w)
      ev = 0
      if (@for -= 1) < 0
        @for = 8 + @r.rand(40)
        x = @r.rand
        @dir = x < 0.55 ? 1 : (x < 0.85 ? -1 : 0)
        @dy = @r.rand < 0.5 ? 0 : (@r.rand < 0.75 ? 4 : 8)
      end
      dir = @dir
      if q.rope
        dir = q.vx.negative? ? -1 : 1
        if q.throw == 0 && q.vx.abs > 150 && @r.rand < 0.07
          ev |= 1
          @hold = 14
          @dir = dir
        end
      else
        foe = w.foes.any? { |f| f.on && ((f.x / 16 - q.x / 256) * q.face).between?(0, 74) && (f.y / 16 - q.y / 256).abs < 26 }
        if foe && q.near < 0 && @r.rand < 0.5
          ev |= 2
        elsif q.ground && @r.rand < @jumpy
          ev |= 1
          @hold = 2 + @r.rand(14)
        elsif q.near >= 0 && !q.ground && @r.rand < 0.2
          ev |= 2
        end
      end
      @hold -= 1
      [(dir < 0 ? 1 : 0) | (dir > 0 ? 2 : 0) | (q.rope ? @dy : 0) | (@hold > 0 ? 16 : 0), ev]
    end
  end

  # The gates as they are in the file, after a fight that opened them.
  def shut(map) = map.gates.each_slice(2) { |x, y| map.set_floor(x, y, 124) }

  # Plays the guardian as a careful hand would: keeps away, jumps the waves,
  # swings past on the ring and strikes its back; then goes for the door.
  class Fighter
    def initialize(rng)
      @r = rng
      @hold = 0
    end

    def frame(q, w)
      b = w.boss
      d = q.x / 256 - b.x / 16
      side = d < 0 ? -1 : 1
      late = @r.rand < 0.5
      ev = 0
      if !b.awake?
        dir = 1
      elsif q.rope
        past = d * b.face
        dir = past > 0 ? -b.face : (q.vx < 0 ? -1 : 1)
        if q.throw == 0 && past < -14 && q.vx * -b.face > 100
          ev = 1
          @hold = 10
        end
      else
        dir, ev = afoot(q, b, d, side, late)
        b.rocks.each_slice(3) { |x, _, t| dir = q.x / 256 >= x ? 1 : -1 if t >= 0 && (q.x / 256 - x).abs < 22 }
        if !late && q.ground && b.waves.each_slice(2).any? { |x, v| v != 0 && ((q.x / 256 - x) * v).between?(0, 34) }
          ev |= 1
          @hold = 14
        end
      end
      @hold -= 1
      [(dir < 0 ? 1 : 0) | (dir > 0 ? 2 : 0) | (@hold > 0 ? 16 : 0), ev]
    end

    private

    def afoot(q, b, d, side, late)
      if d * b.face < 0 && b.state < RrBoss::HIT       # behind it
        return [-side, 0] if d.abs > RrBoss::HALF + 38 || q.face != -side
        return [0, q.whip == 0 && !late ? 2 : 0]
      end
      return [0, 2] if b.state == RrBoss::HOLD && q.near >= 0 && !late
      want = [RrBoss::HOLD, RrBoss::RAISE].include?(b.state) ? 78 : 92
      return [side, 0] if d.abs < want - 6
      [d.abs > want + 8 || q.face == side ? -side : 0, 0]
    end
  end

  # Fights from the last flag to the door: the frames, or nil when beaten.
  def fight(state, target, rng)
    hand = Fighter.new(rng)
    frames = []
    until there?(state[1], target)
      frames << hand.frame(state[1], state[2])
      return nil if !frame(state, frames.last) || frames.size > 3000
    end
    frames
  end

  # The state at a flag.
  def at_flag(map, flag)
    q = RrPlayer.new(map)
    q.put(*flag)
    w = RrWorld.new(map)
    w.again(flag[1])
    [map, q, w]
  end

  # For each jewel: from the flag before it, how many of the wandering tries
  # took it.
  def jewels(map, tries = 600)
    flags = map.flags.each_slice(2).to_a
    map.jewels.each_slice(2).map do |x, y|
      from = flags.select { |f| f[0] <= x }.last || flags.first
      rng = Random.new(1)
      got = Array.new(tries) { play(map, from, rng, 600, wander: true) { |q, _| (q.x / 256 - x).abs < 17 && (q.y / 256 - 13 - y).abs < 22 } }.compact
      n = map.jewels.each_slice(2).to_a.index([x, y]) * 2
      found = got.empty? ? way(at_flag(map, from), 25) { |st| st[2].jewels[n + 1] < 0 } : nil
      { at: [x / 16, y / 16], from: from[0] / 16, tries: tries, got: got.size, best: got.min, way: found && found[0].size / 30.0 }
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
