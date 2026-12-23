# Swing Adventure: what lives and lies in a stage: the creatures, the coins,
# cherries and jewels, the floors that fall, and what they do to the
# explorer. One step a frame (30 a second). No drawing here (lib/rr_things.rb
# does it), so it can be tried on the PC.

class RrFoe
  attr_accessor :kind, :x, :y, :vx, :vy, :face, :state, :t, :home_x, :home_y, :on, :to_x, :to_y
end

# A floor or a hook that goes to and fro between the ends of its track; x and
# top in pixels, the rest 16 to a pixel.
class RrMover
  attr_accessor :x, :top, :half, :px, :py, :x0, :y0, :x1, :y1, :to, :wait, :hook, :home_x, :home_y
end

# A spiked stone: hangs, trembles, falls, lies, goes up again.
class RrStone
  attr_accessor :x, :y, :home, :low, :t, :vy
end

# A pillar: trembles when stood on, sinks out of sight, comes up again. A
# floor to the explorer, as RrMover.
class RrPillar
  attr_accessor :x, :top, :half, :home, :t, :v
end

class RrWorld
  HEALTH = 3
  SAFE = 60                  # frames nothing hurts after a hurt
  WHIP_TO = 62               # how far ahead of the feet a lash reaches
  FX = 8
  SHAKE = 16                 # frames a falling floor holds
  GONE = 90                  # and stays away
  # kinds
  FROG = 0
  RUNNER = 1
  EAGLE = 2
  BAT = 3
  WIDE = [11, 13, 12, 9]     # half the width that hurts
  TALL = [18, 17, 24, 16]
  FLOOR_SPEED = 24           # 16 to a pixel, a frame
  HOOK_SPEED = 22
  REST = 14                  # frames at the end of a track
  STONE_H = 52
  STONE_W = 24               # half its width
  STONE_HANG = 46            # frames
  RISE = 100                 # how fast the water rises: 256 to a pixel, a frame
  RISE_FAR = 240             # this far under the explorer it comes twice as fast
  PILLAR_HOLD = 18           # frames a pillar only trembles
  PILLAR_LOW = 340           # how far it sinks
  PILLAR_BACK = 150          # frames from the first step until it is back
  CLOUD_BEAT = 160           # frames the clouds go round in
  CLOUD_THERE = 96           # of them one is there; the last THIN of these thin
  CLOUD_THIN = 26
  HEAD_START = 140           # how far under a flag it begins

  attr_reader :foes, :coins, :cherries, :jewels, :health, :safe, :got_coins, :got_jewels, :beaten
  attr_reader :fx_kind, :fx_x, :fx_y, :fx_t, :changed
  # movers; stones; water: the rising water's height in pixels, nil: none yet
  attr_reader :movers, :stones, :water, :pillars, :boss
  # what there was to hear in the last step (names of RrSound::SE)
  attr_reader :heard

  # changed: squares of falling floors whose look changed, x, y flat; the one
  # who shows them empties it. found: jewels taken on an earlier visit, a bit
  # each by their place in the map's list; those are gone and counted.
  def initialize(map, found = 0)
    @map = map
    @heard = []
    @coins = map.coins.dup           # x, y, flat; a taken one's y is -1000
    @cherries = map.cherries.dup
    @jewels = map.jewels.dup
    @got_coins = 0
    @got_jewels = 0
    i = 0
    while i < @jewels.size
      if found >> i / 2 & 1 == 1
        @jewels[i + 1] = -1000
        @got_jewels += 1
      end
      i += 2
    end
    @beaten = 0
    @health = HEALTH
    @safe = 0
    @floors = []                     # falling floors at work: x, y, frames, flat
    @changed = []
    @fx_kind = Array.new(FX, 0)      # 0 a puff, 1 a glint
    @fx_x = Array.new(FX, 0)
    @fx_y = Array.new(FX, 0)
    @fx_t = Array.new(FX, -1)
    @fx_n = 0
    @water = nil
    @wet = 0                         # the same, 256 to a pixel
    @movers = []
    @floors_moving = []
    t = map.tracks
    i = 0
    while i < t.size
      m = RrMover.new
      m.home_x = t[i + 1] * 16
      m.home_y = t[i + 2] * 16
      m.x0 = t[i + 3] * 16
      m.y0 = t[i + 4] * 16
      m.x1 = t[i + 5] * 16
      m.y1 = t[i + 6] * 16
      m.hook = t[i + 7]
      m.half = 16
      @movers << m
      @floors_moving << m if m.hook < 0
      i += 8
    end
    @pillars = []
    i = 0
    while i < map.pillars.size
      l = RrPillar.new
      l.x = map.pillars[i]
      l.home = map.pillars[i + 1]
      l.half = 16
      @pillars << l
      @floors_moving << l
      i += 2
    end
    @beat = 0
    @sky = [110, 110]                # what the clouds n and N are now
    @boss = map.boss ? RrBoss.new(map, map.hooks.size - 2) : nil
    @stones = []
    i = 0
    while i < map.stones.size
      s = RrStone.new
      s.x = map.stones[i]
      s.home = map.stones[i + 1]
      s.low = stone_floor(s.x, s.home)
      @stones << s
      i += 2
    end
    @foes = []
    i = 0
    while i < map.foes.size
      @foes << RrFoe.new
      i += 3
    end
    again
  end

  # Starting from a flag (at height y): everyone is back, whole; what was
  # taken stays taken. The rising water waits again, below the flag.
  def again(y = nil)
    @water = nil
    @wet = @map.rise ? @map.rise[1] * 256 : 0
    @wet = (y + HEAD_START) * 256 if y && @map.rise && (y + HEAD_START) * 256 < @wet
    i = 0
    while i < @movers.size
      m = @movers[i]
      m.px = m.home_x
      m.py = m.home_y
      m.to = 1
      m.wait = 0
      place(m)
      i += 1
    end
    i = 0
    while i < @stones.size
      s = @stones[i]
      s.y = s.home * 16
      s.t = -(i * 17 % 40)
      s.vy = 0
      i += 1
    end
    i = 0
    while i < @pillars.size
      l = @pillars[i]
      l.top = l.home
      l.t = 0
      l.v = 0
      i += 1
    end
    @beat = 0
    clouds if @map.clouds.size > 0
    @boss.again if @boss
    f = @map.foes
    i = 0
    while i < @foes.size
      e = @foes[i]
      c = f[i * 3]
      e.kind = c == "f" ? FROG : (c == "w" ? RUNNER : (c == "e" ? EAGLE : BAT))
      e.home_x = e.x = f[i * 3 + 1] * 16
      e.home_y = e.y = f[i * 3 + 2] * 16
      e.vx = 0
      e.vy = 0
      e.face = -1
      e.state = 0
      e.t = i * 13
      e.on = true
      i += 1
    end
    while @floors.size > 0
      restore(@floors[0], @floors[1])
      3.times { @floors.shift }
    end
    @health = HEALTH
    @safe = 0
  end

  def heal
    @health = HEALTH
  end

  # The jewels taken by now, a bit each.
  def found
    n = 0
    i = 0
    while i < @jewels.size
      n |= 1 << i / 2 if @jewels[i + 1] == -1000
      i += 2
    end
    n
  end

  # A frame. True when the explorer is out of health.
  def step(pl)
    @heard.clear
    px = pl.x / 256
    py = pl.y / 256
    @safe -= 1 if @safe > 0
    pl.floors = @floors_moving
    return true if drown?(px, py)
    move_floors(pl)
    drop_stones(pl, px, py)
    sink(pl) if @pillars.size > 0
    if @map.clouds.size > 0
      @beat += 1
      clouds
    end
    if @boss
      @boss.step(self, pl, px, py)
      @boss.lash(self, pl, px, py) if pl.whip > 4 && pl.whip < RrPlayer::WHIP - 3
    end
    lash(pl, px, py) if pl.whip > 4 && pl.whip < RrPlayer::WHIP - 3
    i = 0
    n = @foes.size
    while i < n
      e = @foes[i]
      i += 1
      next unless e.on
      far = (e.x / 16 - px).abs
      next if far > 420 || (e.y / 16 - py).abs > 320
      if e.kind == FROG
        frog(e, px, py)
      elsif e.kind == RUNNER
        runner(e)
      elsif e.kind == EAGLE
        eagle(e, px, py)
      else
        bat(e, px, py)
      end
      if @safe == 0 && far < WIDE[e.kind] + 5
        d = py - e.y / 16              # the feet over (-) or under the creature's
        hurt(pl, e.x / 16 > px ? -1 : 1, 700) if d < 20 && d > -TALL[e.kind]
      end
    end
    take(px, py)
    floors(pl, px, py)
    hurt(pl, -pl.face, 1000) if @safe == 0 && @map.at(px / 16, (py - 4) / 16) == 94
    i = 0
    while i < FX
      if @fx_t[i] >= 0
        @fx_t[i] += 1
        @fx_t[i] = -1 if @fx_t[i] >= (@fx_kind[i] == 0 ? 18 : 12)
      end
      i += 1
    end
    @health <= 0
  end

  # The guardian's doing: a hurt, if one can be hurt now.
  def hit(pl, dir, up)
    hurt(pl, dir, up) if @safe == 0
  end

  # The guardian is beaten: the way out is open.
  def open_gate
    @heard << :gate
    g = @map.gates
    i = 0
    while i < g.size
      @map.set_floor(g[i], g[i + 1], 46)
      @changed << g[i] << g[i + 1]
      effect(0, g[i] * 16 + 8, g[i + 1] * 16 + 16)
      i += 2
    end
  end

  def effect(kind, x, y)
    k = @fx_n
    @fx_n = (k + 1) % FX
    @fx_kind[k] = kind
    @fx_x[k] = x
    @fx_y[k] = y
    @fx_t[k] = 0
  end

  # Where the first of a list (x, y, flat, left to right) at x or beyond is.
  # @native
  #: (Array[int32], int32) -> int32
  def first(list, x)
    a = 0
    b = list.size / 2
    while a < b
      m = (a + b) / 2
      if list[m * 2] < x
        a = m + 1
      else
        b = m
      end
    end
    a * 2
  end

  private

  def hurt(pl, dir, up)
    @heard << :hurt
    @health -= 1
    @safe = SAFE
    pl.knock(dir, up)
  end

  # ---- the water ----

  # The rising water a frame on. True when the explorer is in water.
  def drown?(px, py)
    r = @map.rise
    if r && (@water || px > r[0])
      far = @wet / 256 - py
      @wet -= far > RISE_FAR ? RISE * 2 : RISE if @wet > r[2] * 256
      @water = @wet / 256
      return true if py - 6 > @water
    end
    @map.at(px / 16, (py - 7) / 16) == 87
  end

  # ---- floors and hooks on a track ----

  def move_floors(pl)
    i = 0
    n = @movers.size
    while i < n
      m = @movers[i]
      i += 1
      if m.wait > 0
        m.wait -= 1
        next
      end
      v = (m.hook < 0 ? FLOOR_SPEED : HOOK_SPEED) * m.to
      x = m.px
      y = m.py
      if m.x1 > m.x0
        m.px = (x + v).clamp(m.x0, m.x1)
        turn(m) if m.px == (m.to > 0 ? m.x1 : m.x0)
      else
        m.py = (y - v).clamp(m.y0, m.y1)           # up first
        turn(m) if m.py == (m.to > 0 ? m.y0 : m.y1)
      end
      place(m)
      if m.hook < 0
        pl.carried(m.px / 16 * 256 - x / 16 * 256, m.py / 16 * 256 - y / 16 * 256) if pl.on == m && !pl.rope
      elsif pl.rope && pl.hook == m.hook
        pl.carried(m.px / 16 * 256 - x / 16 * 256, m.py / 16 * 256 - y / 16 * 256)
      end
    end
  end

  def turn(m)
    m.to = -m.to
    m.wait = REST
  end

  def place(m)
    m.x = m.px / 16
    m.top = m.py / 16 - 8
    return if m.hook < 0
    @map.hooks[m.hook] = m.x
    @map.hooks[m.hook + 1] = m.py / 16
  end

  # ---- pillars that sink, clouds that come and go ----

  def sink(pl)
    i = 0
    while i < @pillars.size
      l = @pillars[i]
      i += 1
      if l.t == 0
        if pl.on == l && !pl.rope
          l.t = 1
          @heard << :crack
        end
        next
      end
      l.t += 1
      if l.t >= PILLAR_BACK
        l.top = l.home
        l.t = 0
        l.v = 0
      elsif l.t > PILLAR_HOLD && l.top < l.home + PILLAR_LOW
        l.v += 5 if l.v < 72
        d = l.v / 16
        l.top += d
        pl.carried(0, d * 256) if pl.on == l && !pl.rope
      end
    end
  end

  # Half a beat apart, so for a moment both are there.
  def clouds
    k = 0
    while k < 2
      t = (@beat + k * CLOUD_BEAT / 2) % CLOUD_BEAT
      s = t >= CLOUD_THERE ? 125 : (t >= CLOUD_THERE - CLOUD_THIN ? 123 : 110)
      if s != @sky[k]
        @sky[k] = s
        c = @map.clouds
        i = 0
        while i < c.size
          if c[i + 2] == k
            @map.set_floor(c[i], c[i + 1], s)
            @changed << c[i] << c[i + 1]
          end
          i += 3
        end
      end
      k += 1
    end
  end

  # ---- the spiked stones ----

  # How low the top of a stone hung at (x, y) comes: until it meets ground.
  def stone_floor(x, y)
    row = (y + STONE_H) / 16
    row += 1 until row >= @map.h || ground?((x - 20) / 16, row) || ground?(x / 16, row) || ground?((x + 20) / 16, row)
    row * 16 - STONE_H
  end

  def drop_stones(pl, px, py)
    i = 0
    while i < @stones.size
      s = @stones[i]
      i += 1
      s.t += 1
      if s.t == STONE_HANG
        s.vy = 24
      elsif s.t > STONE_HANG && s.vy > 0
        s.y += s.vy
        s.vy += 14
        if s.y >= s.low * 16
          s.y = s.low * 16
          s.vy = 0
        end
      elsif s.t > STONE_HANG + 34
        s.y -= 24
        if s.y <= s.home * 16
          s.y = s.home * 16
          s.t = 0
        end
      end
      next if @safe > 0 || (px - s.x).abs >= STONE_W + 4
      y = s.y / 16
      hurt(pl, px < s.x ? -1 : 1, 600) if py > y + 6 && py - 22 < y + STONE_H - 4
    end
  end

  # What stands in the whip's way goes up in a puff.
  def lash(pl, px, py)
    i = 0
    while i < @foes.size
      e = @foes[i]
      if e.on
        d = (e.x / 16 - px) * pl.face
        h = py - e.y / 16
        if d > -4 && d < WHIP_TO + WIDE[e.kind] && h < 28 && h > -TALL[e.kind] - 2
          e.on = false
          @beaten += 1
          @heard << :hit
          effect(0, e.x / 16, e.y / 16)
        end
      end
      i += 1
    end
  end

  def take(px, py)
    n = touch(@coins, px, py, 14)
    if n >= 0
      @got_coins += 1
      @heard << :coin
      effect(1, @coins[n], @coins[n + 1])
      @coins[n + 1] = -1000
    end
    n = touch(@jewels, px, py, 17)
    if n >= 0
      @got_jewels += 1
      @heard << :jewel
      effect(1, @jewels[n], @jewels[n + 1])
      @jewels[n + 1] = -1000
    end
    n = touch(@cherries, px, py, 16)
    if n >= 0 && @health < HEALTH
      @health += 1
      @heard << :cherry
      effect(1, @cherries[n], @cherries[n + 1])
      @cherries[n + 1] = -1000
    end
  end

  # The one of a list within r of the explorer's middle, or -1.
  # @native
  #: (Array[int32], int32, int32, int32) -> int32
  def touch(list, px, py, r)
    y = py - 13
    i = first(list, px - r)
    n = list.size
    while i < n && list[i] < px + r
      return i if (list[i] - px).abs < r && (list[i + 1] - y).abs < r + 5
      i += 2
    end
    -1
  end

  # ---- floors that fall ----

  def floors(pl, px, py)
    if pl.ground
      y = py / 16
      stand_on((px - RrPlayer::HALF) / 16, y)
      stand_on((px + RrPlayer::HALF) / 16, y)
    end
    f = @floors
    i = 0
    while i < f.size
      t = f[i + 2] += 1
      if t == SHAKE
        @map.set_floor(f[i], f[i + 1], 46)
        @changed << f[i] << f[i + 1]
      elsif t >= SHAKE + GONE
        restore(f[i], f[i + 1])
        3.times { f.delete_at(i) }
        next
      end
      i += 3
    end
  end

  def stand_on(x, y)
    return if @map.at(x, y) != 126
    @map.set_floor(x, y, 33)
    @heard << :crack
    @changed << x << y
    @floors << x << y << 0
  end

  def restore(x, y)
    @map.set_floor(x, y, 126)
    @changed << x << y
  end

  # ---- the creatures (places are 16 to a pixel) ----

  def ground?(x, y) = @map.solid?(x, y) || @map.ledge?(x, y)

  # Sits; when the explorer comes near, hops at them, but not off its ledge.
  def frog(e, px, py)
    e.t += 1
    if e.state == 0
      dx = px - e.x / 16
      e.face = dx < 0 ? -1 : 1 if dx.abs < 130
      if dx.abs < 130 && (py - e.y / 16).abs < 70 && e.t > 34
        to = e.x / 16 + e.face * 44
        ok = ground?(to / 16, e.y / 256) && !@map.solid?(to / 16, e.y / 256 - 1)
        e.vx = ok ? e.face * 26 : 0
        e.vy = -72
        e.state = 1
      end
    else
      e.x += e.vx unless @map.solid?((e.x + e.vx + e.face * 160) / 256, e.y / 256 - 1)
      e.vy += 6
      e.y += e.vy
      if e.vy > 0 && ground?(e.x / 256, e.y / 256)
        e.y = e.y / 256 * 256
        e.state = 0
        e.t = 0
      end
    end
  end

  # Runs to the end of its ledge and back.
  def runner(e)
    e.t += 1
    nx = e.x + e.face * 22
    a = (nx + e.face * 176) / 256
    b = e.y / 256
    if @map.solid?(a, b - 1) || !ground?(a, b)
      e.face = -e.face
    else
      e.x = nx
    end
  end

  # Hangs from the ceiling; when the explorer comes near it flutters after
  # them for a while, then goes home. Its place is its feet's, as for all.
  def bat(e, px, py)
    e.t += 1
    x = e.x / 16
    y = e.y / 16
    if e.state == 0
      return if (px - x).abs > 105 || py < y - 10 || py > y + 170 || e.t < 20
      e.state = 1
      e.t = 0
      e.vx = 0
      e.vy = 30
    elsif e.state == 1
      e.vx = (e.vx + (px > x ? 2 : -2)).clamp(-27, 27)
      e.vy = (e.vy + (py - 6 > y ? 2 : -2)).clamp(-22, 22)
      e.face = e.vx > 0 ? 1 : -1
      e.x += e.vx
      e.y += e.vy + (e.t % 20 < 10 ? 10 : -10)
      if e.t > 200
        e.state = 2
        e.t = 0
      end
    else
      dx = e.home_x - e.x
      dy = e.home_y - e.y
      e.face = dx > 0 ? 1 : -1
      e.x += dx.clamp(-26, 26)
      e.y += dy.clamp(-26, 26)
      if dx == 0 && dy == 0
        e.state = 0
        e.t = 0
      end
    end
  end

  # Hangs in the air; dives at who passes below, and goes home.
  def eagle(e, px, py)
    e.t += 1
    case e.state
    when 0
      e.y = e.home_y + (e.t % 48 < 24 ? e.t % 24 : 24 - e.t % 24) * 4
      dx = px - e.x / 16
      dy = py - 12 - e.y / 16
      e.face = dx < 0 ? -1 : 1
      if e.t > 40 && dx.abs < 120 && dy > 6 && dy < 150
        e.state = 1
        e.t = 0
        d = Math.sqrt(dx * dx + dy * dy).to_i + 1
        e.vx = dx * 72 / d             # 4.5 pixels a frame, to where they are now
        e.vy = dy * 72 / d
        e.to_x = d * 16 / 72 + 6       # frames it dives
      end
    when 1
      if e.t > 8                       # it draws itself up first
        e.x += e.vx
        e.y += e.vy
        if e.t > 8 + e.to_x || @map.solid?(e.x / 256, e.y / 256)
          e.state = 2
          e.t = 0
        end
      end
    else
      dx = e.home_x - e.x
      dy = e.home_y - e.y
      e.face = dx < 0 ? -1 : 1 if dx.abs > 32
      e.x += dx.clamp(-34, 34)
      e.y += dy.clamp(-34, 34)
      if dx.abs < 34 && dy.abs < 34
        e.state = 0
        e.t = 0
      end
    end
  end
end
