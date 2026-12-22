# Swing Adventure: the guardian of the temple, and what it throws about. No
# drawing here (lib/rr_boss_view.rb does it).
#
# It walks at the explorer and lifts an arm with a ring in the fist: a hook
# for the rope. Swung past it, they are behind it for a moment, where the
# jewel in its back can be struck. Three times, each round with more to dodge:
# a wave along the ground; stones from above as well; waves both ways, faster.

class RrBoss
  HP = 3
  HALF = 28                  # half its width, in pixels
  TALL = 78
  RING_X = 22                # the ring: ahead of its middle, over its feet
  RING_Y = 112
  SIGHT = 100                # how far over its floor it takes notice
  EDGE = 72                  # its middle stays this far from the walls
  AFTER_ROPE = 26            # frames its body does not hurt after a swing
  # by the blows it has had
  SPEED = [10, 13, 17]       # 16 to a pixel, a frame
  WALK_FOR = [60, 50, 40]
  HOLD_FOR = [80, 70, 62]    # frames the arm stays up
  TURN_AFTER = [54, 46, 40]  # frames behind it before it turns
  WAVE_V = [3, 3, 4]
  LIFT = 14                  # frames the arm goes up
  SHAKE_OFF = 110            # frames it bears someone on the ring
  DOWN = 34                  # frames after the blow
  STRUCK = 46
  DYING = 80
  WARN = 24                  # frames dust falls before a stone does
  DROP = 190                 # how far over the floor a stone comes from
  WAVES = 2
  ROCKS = 4
  # what it is doing
  SLEEP = 0
  WALK = 1
  RAISE = 2
  HOLD = 3
  SLAM = 4
  HIT = 5
  DIE = 6
  GONE = 7

  attr_reader :x, :foot, :face, :state, :t, :hp, :waves, :rocks

  # hook: its ring's place in the map's hooks
  def initialize(map, hook)
    @map = map
    @hook = hook
    @home = map.boss[0]
    @foot = map.boss[1]
    row = @foot / 16 - 2
    a = b = @home / 16
    a -= 1 until map.solid?(a, row)
    b += 1 until map.solid?(b, row)
    @left = a * 16 + 16        # the room
    @right = b * 16
    @waves = Array.new(WAVES * 2, 0)     # x, way (0: none), flat
    @rocks = Array.new(ROCKS * 3, -1)    # x, y, frames (-1: none), flat
    @state = SLEEP
    again
  end

  # From the flag: asleep and whole. Beaten it stays beaten.
  def again
    return if @state == GONE
    @x = @home * 16
    @face = -1
    @hp = HP
    @behind = 0
    @grace = 0
    @thrown = 0
    clear
    go(SLEEP)
  end

  def awake? = @state != SLEEP && @state != GONE

  # A frame. The world is told what happens: hit, effect, open_gate.
  def step(world, pl, px, py)
    return if @state == GONE
    if @state == SLEEP
      go(WALK) if px > @left + 24 && px < @right && py > @foot - SIGHT && py <= @foot
      return
    end
    @t += 1
    n = HP - @hp
    n = 2 if n > 2
    x = @x / 16
    @grace = pl.rope ? AFTER_ROPE : (@grace > 0 ? @grace - 1 : 0)
    ahead = (px - x) * @face
    case @state
    when WALK then walk(n, x, px, ahead)
    when RAISE
      if @t >= LIFT
        ring(x)
        go(HOLD)
      end
    when HOLD then hold(n, pl, ahead)
    when SLAM
      strike(world, n, px) if @t == 5
      go(WALK) if @t > DOWN
    when HIT
      if @t > STRUCK
        @face = px < x ? -1 : 1
        go(WALK)
      end
    when DIE
      world.effect(0, x + @t * 37 % 60 - 30, @foot - @t * 23 % 70) if @t % 6 == 0
      if @t > DYING
        go(GONE)
        world.open_gate
      end
      return
    end
    move_waves(world, pl, px, py)
    move_rocks(world, pl, px, py)
    return if @state == HIT || @grace > 0
    world.hit(pl, px < x ? -1 : 1, 700) if (px - x).abs < HALF + 4 && py > @foot - TALL
  end

  # The whip is out: does it meet the jewel?
  def lash(world, pl, px, py)
    return if @state == SLEEP || @state >= HIT
    x = @x / 16
    d = (x - px) * pl.face
    return if d < -6 || d > HALF + 46 || py < @foot - 56
    if (px - x) * @face < 0
      @hp -= 1
      ring_away(pl)
      world.effect(0, x - @face * 30, @foot - 24)
      world.heard << :blow
      clear
      go(@hp > 0 ? HIT : DIE)
    elsif pl.whip == 8
      world.effect(1, x + @face * HALF, @foot - 30)      # only stone here
      world.heard << :clink
    end
  end

  private

  def go(state)
    @state = state
    @t = 0
  end

  def clear
    ring_away(nil)
    @waves.fill(0)
    @rocks.fill(-1)
  end

  def ring(x)
    @map.hooks[@hook] = x + @face * RING_X
    @map.hooks[@hook + 1] = @foot - RING_Y
  end

  def ring_away(pl)
    pl.drop if pl && pl.rope && pl.hook == @hook
    @map.hooks[@hook] = -10_000
    @map.hooks[@hook + 1] = -10_000
  end

  def walk(n, x, px, ahead)
    if ahead < 0
      @behind += 1
      if @behind > TURN_AFTER[n]
        @face = -@face
        @behind = 0
      end
      return
    end
    @behind = 0
    @x = (@x + @face * SPEED[n]).clamp((@left + EDGE) * 16, (@right - EDGE) * 16) if ahead > 70
    go(RAISE) if @t > WALK_FOR[n]
  end

  def hold(n, pl, ahead)
    if pl.rope && pl.hook == @hook
      return if @t < SHAKE_OFF
    elsif ahead < 0            # they are past: the arm comes down, it looks for them
      ring_away(pl)
      @behind = 0
      return go(WALK)
    elsif @t < HOLD_FOR[n]
      return
    end
    ring_away(pl)
    go(SLAM)
  end

  # The fist meets the ground.
  def strike(world, n, px)
    x = @x / 16
    @waves[0] = x + @face * 46
    @waves[1] = @face
    if n > 1
      @waves[2] = x - @face * 40
      @waves[3] = -@face
    end
    world.effect(0, x + @face * 44, @foot)
    world.heard << :slam
    return if n == 0
    @thrown += 1
    k = 0
    while k < n + 1            # one over them, the others beside
      @rocks[k * 3] = (px + [0, 64, -64][k] + @thrown * 13 % 20 - 10).clamp(@left + 12, @right - 12)
      @rocks[k * 3 + 1] = @foot - DROP
      @rocks[k * 3 + 2] = -1 - k * 9 - 1
      k += 1
    end
  end

  def move_waves(world, pl, px, py)
    v = WAVE_V[(HP - @hp).clamp(0, 2)]
    i = 0
    while i < @waves.size
      if @waves[i + 1] != 0
        x = @waves[i] += @waves[i + 1] * v
        if x < @left + 6 || x > @right - 6
          @waves[i + 1] = 0
        elsif (px - x).abs < 11 && py > @foot - 11
          world.hit(pl, @waves[i + 1], 600)
        end
      end
      i += 2
    end
  end

  # A stone's frames: under -1 it is still to come, to WARN only dust, then it
  # falls.
  def move_rocks(world, pl, px, py)
    i = 0
    while i < @rocks.size
      t = @rocks[i + 2]
      if t != -1
        t += 1
        t = 0 if t == -1
        @rocks[i + 2] = t
        if t > WARN
          y = @rocks[i + 1] += 2 + (t - WARN) / 2
          if y >= @foot - 8
            world.effect(0, @rocks[i], @foot)
            @rocks[i + 2] = -1
          elsif (px - @rocks[i]).abs < 14 && y > py - 32 && y < py + 8
            world.hit(pl, px < @rocks[i] ? -1 : 1, 500)
          end
        end
      end
      i += 3
    end
  end
end
