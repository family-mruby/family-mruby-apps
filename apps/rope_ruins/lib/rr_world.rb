# Rope and Ruins: what lives and lies in a stage: the creatures, the coins,
# cherries and jewels, the floors that fall, and what they do to the
# explorer. One step a frame (30 a second). No drawing here (lib/rr_things.rb
# does it), so it can be tried on the PC.

class RrFoe
  attr_accessor :kind, :x, :y, :vx, :vy, :face, :state, :t, :home_x, :home_y, :on, :to_x, :to_y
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
  WIDE = [11, 13, 12]        # half the width that hurts
  TALL = [18, 17, 24]

  attr_reader :foes, :coins, :cherries, :jewels, :health, :safe, :got_coins, :got_jewels, :beaten
  attr_reader :fx_kind, :fx_x, :fx_y, :fx_t, :changed

  # changed: squares of falling floors whose look changed, x, y flat; the one
  # who shows them empties it.
  def initialize(map)
    @map = map
    @coins = map.coins.dup           # x, y, flat; a taken one's y is -1000
    @cherries = map.cherries.dup
    @jewels = map.jewels.dup
    @got_coins = 0
    @got_jewels = 0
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
    @foes = []
    i = 0
    while i < map.foes.size
      @foes << RrFoe.new
      i += 3
    end
    again
  end

  # Starting from a flag: everyone is back, whole; what was taken stays taken.
  def again
    f = @map.foes
    i = 0
    while i < @foes.size
      e = @foes[i]
      c = f[i * 3]
      e.kind = c == "f" ? FROG : (c == "w" ? RUNNER : EAGLE)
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

  # A frame. True when the explorer is out of health.
  def step(pl)
    px = pl.x / 256
    py = pl.y / 256
    @safe -= 1 if @safe > 0
    lash(pl, px, py) if pl.whip > 4 && pl.whip < RrPlayer::WHIP - 3
    i = 0
    n = @foes.size
    while i < n
      e = @foes[i]
      i += 1
      next unless e.on
      far = (e.x / 16 - px).abs
      next if far > 420
      if e.kind == FROG
        frog(e, px, py)
      elsif e.kind == RUNNER
        runner(e)
      else
        eagle(e, px, py)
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

  private

  def hurt(pl, dir, up)
    @health -= 1
    @safe = SAFE
    pl.knock(dir, up)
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
          effect(0, e.x / 16, e.y / 16)
        end
      end
      i += 1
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

  def take(px, py)
    n = touch(@coins, px, py, 14)
    if n >= 0
      @got_coins += 1
      effect(1, @coins[n], @coins[n + 1])
      @coins[n + 1] = -1000
    end
    n = touch(@jewels, px, py, 17)
    if n >= 0
      @got_jewels += 1
      effect(1, @jewels[n], @jewels[n + 1])
      @jewels[n + 1] = -1000
    end
    n = touch(@cherries, px, py, 16)
    if n >= 0 && @health < HEALTH
      @health += 1
      effect(1, @cherries[n], @cherries[n + 1])
      @cherries[n + 1] = -1000
    end
  end

  # Where the first of a list (x, y, flat, left to right) at x or beyond is.
  def self.first(list, x)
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

  # The one of a list within r of the explorer's middle, or -1.
  def touch(list, px, py, r)
    y = py - 13
    i = RrWorld.first(list, px - r)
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
