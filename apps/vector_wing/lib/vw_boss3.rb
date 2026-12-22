# Vector Wing: the last boss, the fortress's core at the end of the trench.
#
# A wheel of four blades turns before it and stops the shots that meet one:
# only those through a gap reach the core. Three lives: the wheel turns
# slowly; then fast, now one way, now the other; then it breaks, and the
# core comes loose, sways, shoots three at a time and sends chasers.

class VwCore < VwBoss
  LIFE = 34                  # of each of the three
  MID_Y = 25
  STAY_Z = 480
  WHEEL_Z = -70              # the wheel stands this far before the core
  WHEEL_R = 92
  CORE_R = 46
  BLADE = 600                # how much of a quarter (1024) a blade fills
  CORE_SCALE = 460           # the wobble's octahedron, 1.8 times
  WHEEL_C = 0x9B
  FRAME_C = 0x53
  CORE_C = [0xFC, 0xF0, 0xE0]

  def initialize(app, sin)
    @app = app
    @sin = sin
    @wheel = FmrbGfx::Mesh.new(VwData::WHEEL[0], VwData::WHEEL[1], WHEEL_C)
    @frame = FmrbGfx::Mesh.new(VwData::FRAME[0], VwData::FRAME[1], FRAME_C)
    @core = FmrbGfx::Mesh.new(VwData::ENEMY[1][0], VwData::ENEMY[1][1], CORE_C[0])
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
    @phase = 0
    @life = LIFE
    @angle = 0
    @flash = 0
    @blocked = 0
    @dying = 0
    @fire = 50
    @volley = 0
  end

  def hp
    @life + (2 - @phase) * LIFE
  end

  def hp_max
    LIFE * 3
  end

  def step
    return unless @on
    @t += 1
    @flash -= 1 if @flash > 0
    @blocked -= 1 if @blocked > 0
    if @hold < 0
      @z -= 12
      @hold = 0 if @z <= STAY_Z
    elsif @phase == 2
      @hold += 1
      @x = @sin[(@hold * 2) & 255] * 80 / 256
      @y = MID_Y - 5 + @sin[(@hold * 3) & 255] * 22 / 256
    end
    if @phase == 0
      @angle += 5
    else
      @angle += @t % 240 < 120 ? 11 : -11
    end
    if @dying > 0
      blow_up(VwData::WHEEL, WHEEL_C, VwData::FRAME, CORE_C[2], @y)
      return
    end
    return if @hold < 0 || !@app.alive?
    @fire -= 1
    shoot if @fire <= 0
  end

  def shoot
    z = @z - 100
    if @phase == 0
      @app.shoot_from(@x, @y, z, 0)
      @fire = 40
    elsif @phase == 1
      @app.shoot_from(@x, @y, z, -35)
      @app.shoot_from(@x, @y, z, 35)
      @fire = 40
    else
      @app.shoot_from(@x, @y, z, 0)
      @app.shoot_from(@x, @y, z, -55)
      @app.shoot_from(@x, @y, z, 55)
      @volley += 1
      @app.launch_chaser(@x, @y, z) if @volley % 2 == 0
      @fire = 44
    end
  end

  def hit(sx, sy, sz, reach)
    return false unless @on && @dying == 0
    return false if sz < @z + WHEEL_Z || sz - reach > @z + CORE_R
    dx = sx - @x
    dy = sy - @y
    r2 = dx * dx + dy * dy
    if @phase < 2 && r2 < WHEEL_R * WHEEL_R && blade?(dx, dy)
      @blocked = 3
      @app.se(:armour)
      return true
    end
    return false if r2 > CORE_R * CORE_R
    take_hit
    true
  end

  # Is a blade at (dx, dy) from the middle? The blades repeat every quarter
  # turn, so the angle is taken four times over.
  def blade?(dx, dy)
    a = (Math.atan2(dy, dx) * 163).to_i - @angle      # 163: 1024 / 2 pi
    ((a * 4) & 1023) < BLADE
  end

  def bomb_hit
    take_hit
  end

  def take_hit
    @life -= 1
    @app.se(:hit)
    @flash = 3
    return if @life > 0
    if @phase == 2
      @app.explode(VwData::ENEMY[1][0], VwData::ENEMY[1][1], @x, @y, @z, 0xFF)
      @app.add_score(12_000)
      @dying = 120
      return
    end
    @phase += 1
    @life = LIFE
    @fire = 60
    @app.add_score(2000)
    @app.explode(VwData::ENEMY[1][0], VwData::ENEMY[1][1], @x, @y, @z - 40, CORE_C[@phase - 1])
    return if @phase == 1
    @hold = 0
    @app.explode(VwData::WHEEL[0], VwData::WHEEL[1], @x, @y, @z + WHEEL_Z, WHEEL_C)
  end

  def draw(g, cam)
    return 0 unless @on
    n = g.draw_mesh(@frame, cam, 0, MID_Y, @z + 20,
                    color: @dying > 0 && (@t & 2) == 0 ? 0xFF : nil)
    return n if @dying > 0
    n += g.draw_mesh(@core, cam, @x, @y, @z, yaw: @t * 12, scale: CORE_SCALE,
                     color: @flash > 0 ? 0xFF : CORE_C[@phase])
    if @phase < 2
      n += g.draw_mesh(@wheel, cam, @x, @y, @z + WHEEL_Z, roll: @angle,
                       color: @blocked > 0 ? 0xDB : nil)
    end
    n
  end
end
