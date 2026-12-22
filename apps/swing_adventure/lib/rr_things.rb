# Swing Adventure: shows what is in RrWorld (sprites on the map's canvas) and
# the marks at the top of the screen. A sprite not needed waits off the
# screen; coins, cherries and jewels in sight share a few.

class RrThings
  OFF = -600
  W = RrArt::THING_W
  H = RrArt::THING_H
  # what is drawn of an item's 32x32: the see-through rim costs time to lay
  # over the screen. [left, top, width, height]
  COIN_R = [10, 10, 12, 12]
  CHERRY_R = [5, 5, 22, 22]
  JEWEL_R = [6, 9, 20, 14]
  HEART_R = [9, 10, 14, 12]
  COINS = 22                 # as many as one screen may show
  OTHERS = 4

  WISPS = 12                 # streaks that show the wind
  PILLAR_R = [108, 0, 32, 96]

  # canvas; things, items, spikes, boss: the sheets' SpriteImages
  def initialize(canvas, things, items, spikes, boss)
    @c = canvas
    @things = things
    @items = items
    @spikes = spikes
    @ledges = []
    @hooks = []
    @stones = []
    @pillars = []
    @foes = []
    @boss = RrBossView.new(canvas, boss, items)
    @wisps = Array.new(WISPS) { sprite(items, 6) }
    @wx = Array.new(WISPS, 0)
    @wy = Array.new(WISPS, 0)
    @wt = Array.new(WISPS, 0)        # frames left, 0: none
    @wk = Array.new(WISPS, 0)        # the wind's square: 60 <, 62 >, 85 up
    @dice = 7
    @coins = Array.new(COINS) { item(COIN_R) }
    @coin_n = 0
    @cherries = Array.new(OTHERS) { item(CHERRY_R) }
    @cherry_n = 0
    @jewels = Array.new(OTHERS) { item(JEWEL_R) }
    @jewel_n = 0
    @puffs = Array.new(RrWorld::FX) { sprite(@things, 7) }
    @glints = Array.new(RrWorld::FX) { sprite(@items, 7) }
    @tick = 0
    @hearts = Array.new(RrWorld::HEALTH) { |i| mark(15 + i * 14, 8, RrArt::HEART, HEART_R) }
    @slots = Array.new(3) { |i| mark(390 - i * 22, 7, RrArt::NO_JEWEL, JEWEL_R) }
    @coin_mark = mark(68, 8, RrArt::COIN, COIN_R)
    @text = SpriteImage.new(canvas, width: 64, height: 10, transparent_color: SwingAdventureApp::KEY, use_transparent: true)
    @text_s = SpriteInstance.new(canvas, @text, x: 86, y: 9, z: 20)
    @health = -1
    @purse = -1
    @found = -1
  end

  def sprite(image, z) = SpriteInstance.new(@c, image, x: OFF, y: OFF, z: z)

  def item(r)
    s = sprite(@items, 2)
    s.source_rect = r
    s
  end

  # Picture n of items.png, the part r of it, to stay on the top of the screen.
  def mark(x, y, n, r)
    s = SpriteInstance.new(@c, @items, x: x, y: y, z: 20)
    s.source_rect = [n * 32 + r[0], r[1], r[2], r[3]]
    s
  end

  LEDGE_R = [0, 8, 32, 16]
  HOOK_R = [8, 8, 16, 16]

  # Another world: a sprite for each creature.
  def world=(w)
    @w = w
    @foes << sprite(@things, 3) while @foes.size < w.foes.size
    i = w.foes.size
    while i < @foes.size
      @foes[i].move(OFF, OFF)
      i += 1
    end
    @cells = Array.new(@foes.size, -1)
    @seen = Array.new(@foes.size, true)
    n = 0                            # moving floors, and the hooks after them
    w.movers.each { |m| n += 1 if m.hook < 0 }
    grow(@ledges, n) { cut(@items, 3, RrArt::LEDGE, LEDGE_R) }
    grow(@hooks, w.movers.size - n) { cut(@items, 1, RrArt::RUNNING_HOOK, HOOK_R) }
    grow(@stones, w.stones.size) do
      s = sprite(@spikes, 4)
      s.source_rect = [0, 0, 54, 52]
      s
    end
    grow(@pillars, w.pillars.size) do
      s = sprite(@spikes, 1)
      s.source_rect = PILLAR_R
      s
    end
    @boss.hide
    i = 0
    while i < WISPS
      @wt[i] = 0
      @wisps[i].move(OFF, OFF)
      i += 1
    end
    @calm = Array.new(@stones.size, 0)
  end

  # At least n sprites in a list; the ones over n wait off the screen.
  def grow(list, n)
    list << yield while list.size < n
    list.each_with_index { |s, i| s.move(OFF, OFF) if i >= n }
  end

  def cut(image, z, n, r)
    s = sprite(image, z)
    s.source_rect = [n * 32 + r[0], r[1], r[2], r[3]]
    s
  end

  def show_movers(vx, vy)
    a = 0
    b = 0
    i = 0
    n = @w.movers.size
    while i < n
      m = @w.movers[i]
      if m.hook < 0
        put(@ledges[a], m.x - 16 - vx, m.top - vy)
        a += 1
      else
        put(@hooks[b], m.x - 8 - vx, m.top - vy)
        b += 1
      end
      i += 1
    end
    i = 0
    n = @w.stones.size
    while i < n
      s = @w.stones[i]
      shake = s.t > RrWorld::STONE_HANG - 14 && s.t < RrWorld::STONE_HANG ? (s.t & 2) - 1 : 0
      put(@stones[i], s.x - 27 - vx + shake, s.y / 16 - vy)
      c = s.t > RrWorld::STONE_HANG - 14 && s.t < RrWorld::STONE_HANG + 34 ? 0 : 54      # awake, asleep
      if c != @calm[i]
        @calm[i] = c
        @stones[i].source_rect = [c, 0, 54, 52]
      end
      i += 1
    end
  end

  def show_pillars(vx, vy)
    i = 0
    n = @w.pillars.size
    while i < n
      l = @w.pillars[i]
      s = @pillars[i]
      x = l.x - 16 - vx
      y = l.top - vy
      if x > -32 && x < 426 && y > -96 && y < 240
        x += (l.t & 2) - 1 if l.t > 0 && l.t < RrWorld::PILLAR_HOLD
        s.move(x, y)
      elsif s.x != OFF
        s.move(OFF, OFF)
      end
      i += 1
    end
  end

  # Streaks at places of their own choosing, as long as there is wind there.
  def show_wind(map, vx, vy)
    i = 0
    while i < WISPS
      k = @wk[i]
      t = @wt[i]
      if t > 0
        t -= 1
        @wx[i] += (k - 61) * 7 if k != 85
        @wy[i] -= 6 if k == 85
        t = 0 if map.at(@wx[i] / 16, @wy[i] / 16) != k
        @wisps[i].move(OFF, OFF) if t == 0
      else
        @dice = (@dice * 1103 + 12345) & 0xFFFFF
        x = vx + (@dice >> 4) % 426
        y = vy + (@dice >> 9) % 240
        k = map.at(x / 16, y / 16)
        if k == 60 || k == 62 || k == 85
          @wisps[i].source_rect = [(k == 85 ? RrArt::WISP_UP : RrArt::WISP) * 32, 0, 32, 32] if k != @wk[i]
          @wk[i] = k
          @wx[i] = x
          @wy[i] = y
          t = 16 + (@dice & 7)
        end
      end
      @wt[i] = t
      @wisps[i].move(@wx[i] - 16 - vx, @wy[i] - 16 - vy) if t > 0
      i += 1
    end
  end

  # In sight there, else off the screen.
  def put(s, x, y)
    if x > -56 && x < 430 && y > -54 && y < 244
      s.move(x, y)
    elsif s.x != OFF
      s.move(OFF, OFF)
    end
  end

  def show(map, vx, vy)
    @tick += 1
    show_pillars(vx, vy) if @w.pillars.size > 0
    show_wind(map, vx, vy) if map.wind
    @boss.show(@w.boss, vx, vy) if @w.boss
    show_movers(vx, vy) if @w.movers.size + @w.stones.size > 0
    show_foes(vx, vy)
    if (@tick & 3) == 0
      f = @tick >> 2
      turn(@coins, @coin_n, RrArt::COIN + (f & 3), COIN_R)
      turn(@cherries, @cherry_n, RrArt::CHERRY + (f >> 1) % 5, CHERRY_R)
      turn(@jewels, @jewel_n, RrArt::JEWEL + ((f >> 1) & 3), JEWEL_R)
    end
    @coin_n = lay(@coins, @coin_n, @w.coins, vx, vy, COIN_R)
    @cherry_n = lay(@cherries, @cherry_n, @w.cherries, vx, vy, CHERRY_R)
    @jewel_n = lay(@jewels, @jewel_n, @w.jewels, vx, vy, JEWEL_R)
    show_fx(vx, vy)
    marks
  end

  private

  def turn(sprites, n, picture, r)
    q = [picture * 32 + r[0], r[1], r[2], r[3]]
    i = 0
    while i < n
      sprites[i].source_rect = q
      i += 1
    end
  end

  # Puts the ones in sight under the first sprites; was: how many before.
  def lay(sprites, was, list, vx, vy, r)
    dx = r[2] / 2
    dy = r[3] / 2
    n = 0
    m = list.size
    i = RrWorld.first(list, vx - 16)
    while i < m
      x = list[i] - vx
      break if x >= 442               # they lie left to right
      if n < sprites.size
        y = list[i + 1] - vy
        if y > -16 && y < 256
          sprites[n].move(x - dx, y - dy)
          n += 1
        end
      end
      i += 2
    end
    i = n
    while i < was
      sprites[i].move(OFF, OFF)
      i += 1
    end
    n
  end

  def show_foes(vx, vy)
    i = 0
    n = @w.foes.size
    while i < n
      e = @w.foes[i]
      x = e.x / 16 - vx
      y = e.y / 16 - vy
      if e.on && x > -30 && x < 456 && y > -10 && y < 290
        c = cell(e)
        c += 100 if e.face > 0
        if c != @cells[i]
          @cells[i] = c
          @foes[i].source_rect = [c % 100 * W, c >= 100 ? H : 0, W, H]
        end
        @foes[i].move(x - W / 2, y - H)
        @seen[i] = true
      elsif @seen[i]
        @foes[i].move(OFF, OFF)
        @seen[i] = false
      end
      i += 1
    end
  end

  def cell(e)
    if e.kind == RrWorld::FROG
      return RrArt::FROG_HOP + (e.vy < 0 ? 0 : 1) if e.state == 1
      k = e.t % 90
      k > 60 && k < 84 ? RrArt::FROG + [1, 2, 3][(k - 60) / 8] : RrArt::FROG
    elsif e.kind == RrWorld::RUNNER
      RrArt::RUNNER + e.t / 3 % 6
    elsif e.kind == RrWorld::BAT
      e.state == 0 ? RrArt::BAT : RrArt::BAT + 1 + [0, 1, 2, 1][e.t / 3 & 3]
    elsif e.state == 1
      RrArt::EAGLE + (e.t > 8 ? 2 : 3)
    else
      RrArt::EAGLE + [0, 1, 3, 1][e.t / 5 & 3]
    end
  end

  def show_fx(vx, vy)
    i = 0
    while i < RrWorld::FX
      t = @w.fx_t[i]
      if t >= 0
        x = @w.fx_x[i] - vx
        y = @w.fx_y[i] - vy
        if @w.fx_kind[i] == 0
          @puffs[i].source_rect = [(RrArt::PUFF + t / 3) * W, 0, W, H] if t == 1 || t % 3 == 0
          @puffs[i].move(x - W / 2, y - H + 6)
        else
          @glints[i].source_rect = [(RrArt::GLINT + t / 3) * 32, 0, 32, 32] if t == 1 || t % 3 == 0
          @glints[i].move(x - 16, y - 16)
        end
        @fx_on = true
      elsif @fx_on
        @puffs[i].move(OFF, OFF)
        @glints[i].move(OFF, OFF)
      end
      i += 1
    end
  end

  def marks
    if @w.health != @health
      @health = @w.health
      i = 0
      while i < @hearts.size
        @hearts[i].source_rect = [(i < @health ? RrArt::HEART : RrArt::NO_HEART) * 32 + 9, 10, 14, 12]
        i += 1
      end
    end
    if @w.got_coins != @purse
      @purse = @w.got_coins
      t = "x #{@purse}"
      @text.draw do |g|
        g.fill_rect(0, 0, 64, 10, SwingAdventureApp::KEY)
        g.draw_text(1, 1, t, 0x24)
        g.draw_text(0, 0, t, 0xFF)
      end
    end
    return if @w.got_jewels == @found
    @found = @w.got_jewels
    i = 0
    while i < @slots.size
      @slots[i].source_rect = [(@slots.size - 1 - i < @found ? RrArt::JEWEL : RrArt::NO_JEWEL) * 32 + 6, 9, 20, 14]
      i += 1
    end
  end
end
