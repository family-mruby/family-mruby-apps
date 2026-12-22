# Vector Wing: the stage 1 boss, a big tank on the ground.
#
# It comes out of the fog and keeps ahead of the ship, swaying. Two guns on
# the front corners of its hull shoot at the ship; while either stands, the
# turret is armoured. With both gone the turret takes hits and shoots three
# at a time; when it breaks the tank blows up piece by piece.
# Its shapes (lib/vw_data.rb) are drawn 1.5 times their size; the numbers
# here are the drawn ones.
# The app gives it: shoot_from, explode, add_score, alive?, se and boss_done.

class VwBoss
  GROUND = -60
  SCALE = 384                # 1.5x
  GUN_HP = 10
  TURRET_HP = 30
  GUN_X = 96                 # the guns stand on the hull at x +-96
  GUN_Z = -45                # and this far in front of its middle
  TOP = GROUND + 60          # the hull's top
  GUN_Y = TOP + 15           # the middle of a gun (and its barrel)
  TURRET_Y = TOP + 20        # the middle of the turret (and its barrel)
  HULL_W = 120               # the hull's half width
  HOLD_Z = 460               # how far ahead it stays
  HULL_C = 0x92
  TURRET_C = 0xB4
  GUN_C = 0xE3
  ARMOUR_C = 0xDB            # what a hit on the armour flashes

  attr_reader :on

  def dying?
    @on && @dying > 0
  end

  def initialize(app, sin)
    @app = app
    @sin = sin
    @hull = FmrbGfx::Mesh.new(VwData::HULL[0], VwData::HULL[1], HULL_C)
    @turret = FmrbGfx::Mesh.new(VwData::TURRET[0], VwData::TURRET[1], TURRET_C)
    @gun = FmrbGfx::Mesh.new(VwData::GUN[0], VwData::GUN[1], GUN_C)
    @gun_hp = [0, 0]
    @gun_flash = [0, 0]
    @on = false
  end

  def start
    @on = true
    @x = 0
    @y = TOP - 10
    @z = 1900
    @t = 0
    @hold = -1               # frames since it reached HOLD_Z (-1: not yet)
    @gun_hp[0] = GUN_HP
    @gun_hp[1] = GUN_HP
    @gun_flash[0] = 0
    @gun_flash[1] = 0
    @turret_hp = TURRET_HP
    @tflash = 0
    @armour_hit = false
    @dying = 0
    @fire = 60
    @side = 0
  end

  def stop
    @on = false
  end

  def hp
    @gun_hp[0] + @gun_hp[1] + @turret_hp
  end

  def hp_max
    GUN_HP * 2 + TURRET_HP
  end

  def armoured?
    @gun_hp[0] > 0 || @gun_hp[1] > 0
  end

  def gun_x(s)
    s == 0 ? @x - GUN_X : @x + GUN_X
  end

  def step
    return unless @on
    @t += 1
    sn = @sin
    if @hold < 0
      @z -= 12
      @hold = 0 if @z <= HOLD_Z
    else
      @hold += 1
      h = @hold
      @z = HOLD_Z - sn[h & 255] * 50 / 256
      @x = sn[(h * 2) & 255] * 70 / 256
    end
    @tflash -= 1 if @tflash > 0
    @gun_flash[0] -= 1 if @gun_flash[0] > 0
    @gun_flash[1] -= 1 if @gun_flash[1] > 0
    if @dying > 0
      blow_up(VwData::HULL, HULL_C, VwData::TURRET, TURRET_C, @y)
      return
    end
    return if @hold < 0 || !@app.alive?
    @fire -= 1
    return if @fire > 0
    if armoured?
      @side = 1 - @side
      @side = 1 - @side if @gun_hp[@side] <= 0
      @app.shoot_from(gun_x(@side), GUN_Y, @z + GUN_Z - 80, 0)
      @fire = 34
    else
      z = @z - 130
      @app.shoot_from(@x, TURRET_Y, z, 0)
      @app.shoot_from(@x, TURRET_Y, z, -50)
      @app.shoot_from(@x, TURRET_Y, z, 50)
      @fire = 42
    end
  end

  # One frame of the end: pieces a and b burst by turns around the middle,
  # then the stage is won.
  def blow_up(a, a_color, b, b_color, y)
    @dying -= 1
    if @dying % 6 == 0
      big = ((@dying / 6) & 1) == 1
      s = big ? a : b
      @app.explode(s[0], s[1], @x + rand(181) - 90, y - 20 + rand(40), @z + rand(81) - 40,
                   big ? a_color : b_color)
    end
    return if @dying > 0
    @on = false
    @app.boss_done
  end

  # A bomb went off: n shots' worth, on what can be hurt now. Not while the
  # boss is still coming.
  def bomb(n)
    return unless @on && @hold >= 0
    while n > 0 && @dying == 0
      bomb_hit
      n -= 1
    end
  end

  def bomb_hit
    if @gun_hp[0] > 0
      hit_gun(0)
    elsif @gun_hp[1] > 0
      hit_gun(1)
    else
      hit_turret
    end
  end

  def hit_gun(s)
    @gun_hp[s] -= 1
    @gun_flash[s] = 3
    @app.se(:hit)
    return if @gun_hp[s] > 0
    @app.explode(VwData::GUN[0], VwData::GUN[1], gun_x(s), GUN_Y, @z + GUN_Z, GUN_C)
    @app.add_score(1000)
  end

  def hit_turret
    @tflash = 3
    @armour_hit = false
    @turret_hp -= 1
    @app.se(:hit)
    return if @turret_hp > 0
    @app.explode(VwData::TURRET[0], VwData::TURRET[1], @x, TURRET_Y, @z + 15, TURRET_C)
    @app.add_score(5000)
    @dying = 90
  end

  # A shot at (sx, sy) reaching depth sz this frame (swept back by reach).
  # True when the tank took it (a part, or the hull, which only stops it).
  def hit(sx, sy, sz, reach)
    return false unless @on && @dying == 0
    return false if sz < @z - 130 || sz - reach > @z + 90
    s = 0
    while s < 2
      if @gun_hp[s] > 0 && (sx - gun_x(s)).abs < 22 && (sy - GUN_Y).abs < 22
        hit_gun(s)
        return true
      end
      s += 1
    end
    if (sx - @x).abs < 50 && (sy - TURRET_Y).abs < 24
      if armoured?
        @tflash = 3
        @armour_hit = true
        @app.se(:armour)
      else
        hit_turret
      end
      return true
    end
    (sx - @x).abs < HULL_W + 4 && sy < TOP + 4
  end

  def draw(g, cam)
    return 0 unless @on
    n = g.draw_mesh(@hull, cam, @x, GROUND, @z, scale: SCALE,
                    color: @dying > 0 && (@t & 2) == 0 ? 0xFF : nil)
    return n if @dying > 0
    tc = nil
    tc = (@armour_hit ? ARMOUR_C : 0xFF) if @tflash > 0
    n += g.draw_mesh(@turret, cam, @x, TOP, @z + 15, yaw: @sin[(@t * 2) & 255] / 8,
                     scale: SCALE, color: tc)
    s = 0
    while s < 2
      if @gun_hp[s] > 0
        n += g.draw_mesh(@gun, cam, gun_x(s), TOP, @z + GUN_Z, scale: SCALE,
                         color: @gun_flash[s] > 0 ? 0xFF : nil)
      end
      s += 1
    end
    n
  end
end
