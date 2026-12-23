# Swing Adventure: the explorer's movement. No drawing here, so it can be
# tried on the PC.
#
# Places and speeds are 256 to a pixel; one step is 1/60 s (the app takes
# two a frame). (x, y) is the middle of the feet. The rope is held at the
# hand, HAND above the feet. On the rope the body moves freely and is then
# put back on the circle round the hook, its speed turned along it: no
# angles, and reeling in, walls and slack need nothing special.

class RrPlayer
  HALF = 5                   # half the body's width, in pixels
  TALL = 22
  HAND = 16
  RUN = 512                  # 2 pixels a step
  ACC = 40
  STOP = 52
  AIR = 26
  AIR_DRAG = 3               # over running speed in the air: what the wind takes
  GRAVITY = 56
  JUMP = 1250                # a little over 3 squares high
  FALL = 1700
  COYOTE = 6                 # steps one may still jump after a ledge
  BUFFER = 8                 # steps a jump pressed too early waits
  REACH = 120                # how far the rope goes, in pixels
  ROPE_MIN = 28
  REEL = 300                 # rope taken in or let out a step
  PUSH = 15                  # what left and right add on the rope
  ROPE_MAX_V = 2100
  LEAP = 520                 # the jump off the rope
  THROW = 5                  # steps the rope flies before it holds
  BLOW = 15                  # what wind adds a step; on the ground, on the rope
  BLOW_GROUND = 10
  BLOW_ROPE = 6
  BLOWN = 860                # and the speed it stops at
  LIFT = 88                  # wind going up
  LIFT_ROPE = 24
  LIFTED = 640
  WHIP = 16                  # steps a lash takes
  WHIP_LONG = 46

  attr_reader :x, :y, :vx, :vy, :face, :ground, :rope, :ax, :ay, :len, :whip, :throw, :near, :hook
  # floors that move, set by the world: each has x, top (pixels) and half
  attr_accessor :floors, :on
  # what they did since it was last looked at (:jump :leap :rope :whip), for
  # the ears; who looks sets it to nil
  attr_accessor :did

  # @rbs @cells: String
  # @rbs @w: int32
  # @rbs @h: int32
  # @rbs @windy: bool
  # @rbs @hooks: Array[int32]
  # @rbs @x: int32
  # @rbs @y: int32
  # @rbs @vx: int32
  # @rbs @vy: int32
  # @rbs @face: int32
  # @rbs @ground: bool
  # @rbs @coyote: int32
  # @rbs @buffer: int32
  # @rbs @held: bool
  # @rbs @rope: bool
  # @rbs @throw: int32
  # @rbs @whip: int32
  # @rbs @taut: bool
  # @rbs @reel_in: int32
  # @rbs @carry: int32
  # @rbs @near: int32
  # @rbs @ax: int32
  # @rbs @ay: int32
  # @rbs @len: int32
  # @rbs @feet: int32
  # @rbs @was: int32

  def initialize(map)
    @floors = []
    @ax = 0
    @ay = 0
    @len = 0
    @feet = 0                # after a shift: the feet's pixel row, and before it
    @was = 0
    look_at(map)
    put(0, 0)
  end

  # The stage was changed under the feet: stay, but not inside stone.
  def map=(map)
    look_at(map)
    drop
    @near = -1
    @y -= 16 * 256 while @y > 0 && (wall?((@x / 256 - HALF) / 16) || wall?((@x / 256 + HALF) / 16))
  end

  # Stand at pixel (x, y), feet down, at rest.
  def put(x, y)
    @x = x * 256
    @y = y * 256
    @vx = 0
    @vy = 0
    @face = 1
    @ground = false
    @coyote = 0
    @buffer = 0
    @held = false
    @rope = false
    @throw = 0
    @whip = 0
    @taut = false
    @reel_in = 0
    @hook = -1               # the hook the rope is on
    @carry = 0               # what that hook moved by, the last frame
    @on = nil                # the moving floor they stand on
    @near = -1               # the hook the rope would catch (its place in hooks)
  end

  def press_jump
    @buffer = BUFFER
  end

  # The rope key: let go, or catch the hook in reach, or lash out.
  def press_rope
    if @rope
      drop
    elsif @near >= 0
      @ax = @hooks[@near] * 256
      @ay = @hooks[@near + 1] * 256
      @rope = true
      @hook = @near
      @carry = 0
      @throw = THROW
      @did = :rope
      @taut = false
      @whip = 0
    elsif @whip == 0
      @whip = WHIP
      @did = :whip
    end
  end

  # Struck: thrown back (dir: which way) and up. On the rope they hold on.
  def knock(dir, up)
    return if @rope
    @vx = dir * 420
    @vy = -up
    @ground = false
    @held = false
    @whip = 0
  end

  # The floor or the hook they are on moved by (dx, dy) pixels / 256. On a
  # hook they swing as if it stood still, and are off with its speed added.
  def carried(dx, dy)
    if @rope
      @ax += dx
      @ay += dy
      @carry = dx / 2          # a frame is two steps
      move(dx, dy) if @throw == 0
    else
      vy = @vy
      on = @on
      move(dx, 0) if dx != 0 && !wall?((@x + dx + (dx > 0 ? HALF : -HALF) * 256) / 4096)
      @y += dy
      @vy = vy
      @on = on
      @ground = true
    end
  end

  # @native
  #: () -> void
  def drop
    @vx += @carry if @rope
    @carry = 0
    @rope = false
    @throw = 0
  end

  # dx, dy: -1, 0, 1 (dy 1 is down); jump: whether the jump key is down.
  def step(dx, dy, jump)
    told = go(dx, dy, jump ? true : false)
    @on = nil
    return if told == 0
    @did = :jump if told & 1 != 0
    @did = :leap if told & 2 != 0
    land_on_moving if told & 4 != 0 && @floors.size > 0
  end

  # step, but for what only Ruby can do. Gives what it did: 1 a jump, 2 a leap
  # off the rope, 4 as shift.
  # @native
  #: (int32, int32, bool) -> int32
  def go(dx, dy, jump)
    @buffer -= 1 if @buffer > 0
    @whip -= 1 if @whip > 0
    if @throw > 0
      @throw -= 1
      hold if @throw == 0
    end
    blow if @windy
    if @rope && @throw == 0
      swing(dx, dy)
    else
      run(dx, jump)
    end
  end

  # The hook to catch from here: in reach, higher than the hand, not behind,
  # nothing in between; of those the one most ahead and up. Once a frame.
  # @native
  #: () -> int32
  def look_for_hook
    return @near if @rope
    hx = @x / 256
    hy = @y / 256 - HAND
    best = -1
    score = 0
    i = 0
    n = @hooks.size
    while i < n
      dx = (@hooks[i] - hx) * @face
      dy = hy - @hooks[i + 1]
      if dx > -20 && dx < REACH && dy > 12 && dy < REACH && dx * dx + dy * dy <= REACH * REACH
        s = 1000 + dx * 2 - (dx - dy).abs
        if s > score && clear?(hx, hy, @hooks[i], @hooks[i + 1])
          best = i
          score = s
        end
      end
      i += 2
    end
    @near = best
  end

  private

  def look_at(map)
    @hooks = map.hooks
    @windy = map.wind
    @cells = map.cells
    @w = map.w
    @h = map.h
  end

  # at, solid? and ledge? are RrMap's, on the same String: a marked method
  # calls only those of its own class.
  # @native
  #: (int32, int32) -> int32
  def at(x, y)
    return 35 if x < 0 || x >= @w
    return 32 if y < 0 || y >= @h
    @cells.getbyte(y * @w + x)
  end

  # @native
  #: (int32, int32) -> bool
  def solid?(x, y)
    c = at(x, y)
    c == 35 || c == 37 || c == 38 || c == 124
  end

  # @native
  #: (int32, int32) -> bool
  def ledge?(x, y)
    c = at(x, y)
    c == 61 || c == 126 || c == 33 || c == 110 || c == 78 || c == 123
  end

  # @native
  #: (int32, int32, int32, int32) -> bool
  def clear?(x0, y0, x1, y1)
    k = 1
    while k < 12
      return false if solid?((x0 + (x1 - x0) * k / 12) / 16, (y0 + (y1 - y0) * k / 12) / 16)
      k += 1
    end
    true
  end

  # @native
  #: (int32, bool) -> int32
  def run(dx, jump)
    told = 0
    if dx != 0
      @face = dx if @whip == 0
      a = @ground ? ACC : AIR
      if @vx * dx < RUN          # faster than running (off the rope): keep it
        @vx += dx * a
        @vx += dx * a if @vx * dx < 0
        @vx = dx * RUN if @vx * dx > RUN
      end
    elsif @ground
      @vx = slower(@vx, STOP)
    end
    if @vx.abs > RUN
      @vx = slower(@vx, @ground ? STOP : AIR_DRAG)
    end
    @coyote = @ground ? COYOTE : (@coyote > 0 ? @coyote - 1 : 0)
    if @buffer > 0 && @coyote > 0
      @vy = -JUMP
      told = 1
      @buffer = 0
      @coyote = 0
      @held = true
    end
    if @held && !jump
      @vy = @vy * 2 / 5 if @vy < -300      # let go early: a low jump
      @held = false
    end
    @held = false if @vy >= 0
    @vy += GRAVITY
    @vy = FALL if @vy > FALL
    told | shift(@vx, @vy)
  end

  # The wind of the square the body is in: 60 <, 62 >, 85 up.
  # @native
  #: () -> void
  def blow
    c = at(@x / 4096, (@y / 256 - 10) / 16)
    if c == 60 || c == 62
      d = c - 61
      @vx += d * (@rope ? BLOW_ROPE : (@ground ? BLOW_GROUND : BLOW)) if @vx * d < BLOWN
    elsif c == 85
      @vy -= @rope ? LIFT_ROPE : LIFT if @vy > -LIFTED
    end
  end

  # @native
  #: (int32, int32) -> int32
  def slower(v, by)
    return 0 if v.abs <= by
    v > 0 ? v - by : v + by
  end

  # The rope is on the hook: it is as long as the way there, and taken in a
  # little if that lifts the feet off the ground.
  # @native
  #: () -> void
  def hold
    @len = length(@x - @ax, @y - HAND * 256 - @ay)
    @len = ROPE_MIN * 256 if @len < ROPE_MIN * 256
    @reel_in = @ground ? 16 : 0
  end

  # Math.sqrt(x * x + y * y).to_i, the same with a float32's few digits.
  # @native
  #: (int32, int32) -> int32
  def length(x, y)
    n = x * x + y * y #: int64
    r = Math.sqrt(n.to_f).to_i
    r -= 1 while r * r > n
    r += 1 while (r + 1) * (r + 1) <= n
    r
  end

  # @native
  #: (int32, int32) -> int32
  def swing(dx, dy)
    if @buffer > 0
      @buffer = 0
      drop
      @vy -= LEAP
      @vy = -JUMP - 200 if @vy < -JUMP - 200
      @held = false
      return 2 | shift(@vx, @vy)
    end
    @face = dx if dx != 0
    if @reel_in > 0
      @reel_in -= 1
      dy = -1
    end
    @len -= REEL if dy < 0 && @len > ROPE_MIN * 256 + REEL
    @len += REEL if dy > 0 && @len < REACH * 256 && !@ground
    # the push works along the swing: none at the ends, all at the bottom
    @vx += dx * PUSH if @y - HAND * 256 > @ay
    @vy += GRAVITY
    nx = @x + @vx
    ny = @y + @vy
    rx = nx - @ax
    ry = ny - HAND * 256 - @ay
    d = length(rx, ry)
    if d > @len
      ux = rx * 1024 / d
      uy = ry * 1024 / d
      nx = @ax + ux * @len / 1024
      ny = @ay + HAND * 256 + uy * @len / 1024
      out = (@vx * ux + @vy * uy) / 1024
      if out > 0
        along = (@vy * ux - @vx * uy) / 1024
        unless @taut
          # the rope goes tight: the fall is turned into the swing
          v = length(@vx, @vy) * 15 / 16
          along = along < 0 || (along == 0 && @face > 0) ? -v : v
          @taut = true
        end
        along = -ROPE_MAX_V if along < -ROPE_MAX_V
        along = ROPE_MAX_V if along > ROPE_MAX_V
        @vx = -along * uy / 1024
        @vy = along * ux / 1024
      end
    elsif d < @len - 512
      @taut = false
    end
    shift(nx - @x, ny - @y)
  end

  # Moves by (mx, my), sideways first; stone stops it. No more than a square
  # at a time, so nothing is jumped through.
  def move(mx, my)
    held = shift(mx, my) == 0
    @on = nil
    land_on_moving unless held || @floors.size == 0
  end

  # move, but for the floors that move: 4 when nothing held the feet, so one of
  # those may.
  # @native
  #: (int32, int32) -> int32
  def shift(mx, my)
    @was = @y / 256
    if mx != 0
      nx = @x + mx
      edge = mx > 0 ? nx / 256 + HALF : nx / 256 - HALF
      tx = edge / 16
      if wall?(tx)
        @x = (mx > 0 ? tx * 16 - HALF - 1 : tx * 16 + 16 + HALF) * 256
        @vx = @rope && @throw == 0 ? -@vx / 3 : 0
      else
        @x = nx
      end
    end
    @ground = false
    ny = @y + my
    if my >= 0
      @feet = ny / 256
      ty = @feet / 16
      if floor?(ty, @was)
        @y = ty * 16 * 256
        @vy = 0
        @ground = true
      else
        @y = ny
        return 4
      end
    else
      ty = (ny / 256 - TALL) / 16
      if solid?((@x / 256 - HALF) / 16, ty) || solid?((@x / 256 + HALF) / 16, ty)
        @y = (ty * 16 + 16 + TALL) * 256
        @vy = 0 if @vy < 0
      else
        @y = ny
      end
    end
    0
  end

  def land_on_moving
    x = @x / 256
    i = 0
    while i < @floors.size
      f = @floors[i]
      if (x - f.x).abs < f.half + HALF && @feet >= f.top && @was <= f.top + 4
        @y = f.top * 256
        @vy = 0
        @ground = true
        @on = f
        return
      end
      i += 1
    end
  end

  # Is stone in column tx where the body is?
  # @native
  #: (int32) -> bool
  def wall?(tx)
    y = @y / 256 - 1
    solid?(tx, y / 16) || solid?(tx, (y - 10) / 16) || solid?(tx, (y - TALL + 2) / 16)
  end

  # Is there ground at row ty for feet that were at pixel was?
  # @native
  #: (int32, int32) -> bool
  def floor?(ty, was)
    l = (@x / 256 - HALF) / 16
    r = (@x / 256 + HALF) / 16
    return true if solid?(l, ty) || solid?(r, ty)
    was <= ty * 16 && (ledge?(l, ty) || ledge?(r, ty))
  end
end
