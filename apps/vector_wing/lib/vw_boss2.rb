# Vector Wing: the stage 2 boss, a battleship lying across the way.
#
# Four gun turrets stand on it, two above and two below. They must go in
# order: the one that blinks takes hits, the others are armoured (all that
# are left shoot by turns). With the last gone the bridge opens: it takes
# hits, shoots three at a time and sends chasers.
# It sways far enough that its ends come within the ship's reach.
# Besides what the tank uses, the app gives it launch_chaser.

class VwBattleship < VwBoss
  PLACES = [[-120, 1], [-52, -1], [120, 1], [52, -1]]   # x, above or below; in order
  GUN_LIFE = 8
  BRIDGE_LIFE = 30
  MID_Y = 12
  GUN_UP = 24                # a turret's middle over the hull's
  GUN_DOWN = -28
  BRIDGE_UP = 27
  STAY_Z = 480
  SHIP_C = 0x92
  BRIDGE_C = 0xFC
  CLOSED_C = 0x6D

  def initialize(app, sin)
    @app = app
    @sin = sin
    @hull = FmrbGfx::Mesh.new(VwData::BATTLESHIP[0], VwData::BATTLESHIP[1], SHIP_C)
    @bridge = FmrbGfx::Mesh.new(VwData::TURRET[0], VwData::TURRET[1], BRIDGE_C)
    @gun = FmrbGfx::Mesh.new(VwData::GUN[0], VwData::GUN[1], GUN_C)
    @on = false
    @dying = 0
  end

  def start
    @on = true
    @x = 0
    @y = MID_Y
    @z = 1900
    @t = 0
    @hold = -1
    @next = 0                # the turret that takes hits (4: the bridge)
    @life = GUN_LIFE
    @flash = 0
    @armour = 0              # frames left of the armour's flash
    @dying = 0
    @fire = 60
    @turn = 0
    @volley = 0
  end

  def hp
    return @life if @next == 4
    @life + (3 - @next) * GUN_LIFE + BRIDGE_LIFE
  end

  def hp_max
    GUN_LIFE * 4 + BRIDGE_LIFE
  end

  def gun_y(i)
    @y + (PLACES[i][1] > 0 ? GUN_UP : GUN_DOWN)
  end

  def step
    return unless @on
    @t += 1
    if @hold < 0
      @z -= 12
      @hold = 0 if @z <= STAY_Z
    else
      @hold += 1
      @x = @sin[@hold & 255] * 90 / 256
      @y = MID_Y + @sin[(@hold * 3) & 255] * 8 / 256
    end
    @flash -= 1 if @flash > 0
    @armour -= 1 if @armour > 0
    if @dying > 0
      blow_up(VwData::BATTLESHIP, SHIP_C, VwData::TURRET, BRIDGE_C, @y)
      return
    end
    return if @hold < 0 || !@app.alive?
    @fire -= 1
    return if @fire > 0
    if @next < 4
      @turn = (@turn + 1) % (4 - @next)
      i = @next + @turn
      @app.shoot_from(@x + PLACES[i][0], gun_y(i), @z - 55, 0)
      @fire = 34
    else
      y = @y + BRIDGE_UP
      @app.shoot_from(@x, y, @z - 95, 0)
      @app.shoot_from(@x, y, @z - 95, -50)
      @app.shoot_from(@x, y, @z - 95, 50)
      @volley += 1
      @app.launch_chaser(@x, y, @z - 40) if @volley % 3 == 0
      @fire = 44
    end
  end

  def hit(sx, sy, sz, reach)
    return false unless @on && @dying == 0
    return false if sz < @z - 60 || sz - reach > @z + 30
    i = @next
    while i < 4
      if (sx - @x - PLACES[i][0]).abs < 22 && (sy - gun_y(i)).abs < 18
        if i == @next
          take_hit
        else
          @armour = 3
          @app.se(:armour)
        end
        return true
      end
      i += 1
    end
    if (sx - @x).abs < 34 && (sy - @y - BRIDGE_UP).abs < 17
      if @next == 4
        take_hit
      else
        @armour = 3
        @app.se(:armour)
      end
      return true
    end
    sx > @x - 190 && sx < @x + 185 && sy > @y - 20 && sy < @y + 16
  end

  def bomb_hit
    take_hit
  end

  def take_hit
    @life -= 1
    @app.se(:hit)
    @flash = 3
    return if @life > 0
    if @next == 4
      @app.explode(VwData::TURRET[0], VwData::TURRET[1], @x, @y + BRIDGE_UP, @z, BRIDGE_C)
      @app.add_score(8000)
      @dying = 90
    else
      @app.explode(VwData::GUN[0], VwData::GUN[1], @x + PLACES[@next][0], gun_y(@next), @z, GUN_C)
      @app.add_score(1000)
      @next += 1
      @life = @next == 4 ? BRIDGE_LIFE : GUN_LIFE
    end
  end

  def draw(g, cam)
    return 0 unless @on
    c = nil
    c = ARMOUR_C if @armour > 0
    c = 0xFF if @dying > 0 && (@t & 2) == 0
    n = g.draw_mesh(@hull, cam, @x, @y, @z, color: c)
    return n if @dying > 0
    c = CLOSED_C
    c = @flash > 0 ? 0xFF : nil if @next == 4
    n += g.draw_mesh(@bridge, cam, @x, @y + 14, @z, color: c)
    i = @next
    while i < 4
      c = nil
      if i == @next          # the one to shoot blinks
        c = 0xFC if (@t & 8) == 0
        c = 0xFF if @flash > 0
      end
      if PLACES[i][1] > 0
        n += g.draw_mesh(@gun, cam, @x + PLACES[i][0], @y + 14, @z, color: c)
      else                   # hangs upside down
        n += g.draw_mesh(@gun, cam, @x + PLACES[i][0], @y - 18, @z, roll: 512, color: c)
      end
      i += 1
    end
    n
  end
end
