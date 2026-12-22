# Vector Wing: a wireframe 3D rail shooter (step 2: shots, enemies, hits).
#
# The 3D work is the firmware's: shapes are FmrbGfx::Mesh (points and edges
# held in C), the view is an FmrbGfx::Camera3D, and @gfx.draw_mesh /
# draw_lines3d turn, cut, project, fog and draw in one call each. Ruby only
# keeps where things are. Angles are 1024 a turn, scale 256 is 1x.
#
# The world: the camera looks down +z, the ship flies at a fixed z and moves
# in x and y; enemies come from the far fog toward the camera.
#
# Keys: arrows move, Z or Space shoots (hold for more), Enter starts again
# after the game is over, D shows the frame timing, Esc quits.

# One enemy: its kind, where it is, where it started (bx, by), and its clock
# (t counts frames; below 0 it is waiting its turn in a formation).
class VwEnemy
  attr_accessor :on, :kind, :x, :y, :z, :bx, :by, :t, :hp, :fire, :flash, :phase

  def initialize
    @on = false
    @kind = 0
    @x = 0
    @y = 0
    @z = 0
    @bx = 0
    @by = 0
    @t = 0
    @hp = 0
    @fire = 0
    @flash = 0
    @phase = 0
  end
end

class VectorWingApp < FmrbApp
  FRAME_MS = 33
  GROUND = -60               # the ground's height
  GRID = 60                  # grid spacing
  FAR = 1500                 # how far the grid reaches (and where the fog is whole)
  GRID_X = 480               # the grid's half width
  CROSS = 25                 # FAR / GRID: cross lines on the ground
  LONG = 17                  # 2 * GRID_X / GRID + 1: lines into the distance
  SHIP_Z = 130               # the ship's distance ahead of the camera
  SPEED = 12                 # how far the world moves a frame
  LIMIT_X = 120              # how far the ship may go
  LIMIT_Y_LO = -40
  LIMIT_Y_HI = 60
  ROLL_STEP = 28             # about 10 degrees of roll a step (1024 a turn)
  SPAWN_Z = 1700             # enemies start in the fog

  SHOTS = 12
  SHOT_SPEED = 48
  SHOT_LEN = 90
  SHOT_GAP = 5               # frames between shots while the key is held
  ENEMIES = 16
  BULLETS = 16
  BULLET_SPEED = 22          # how far an enemy bullet comes a frame
  DEBRIS = 160               # flying lines at once
  FX_MAX = SHOTS * 3 + BULLETS * 3 + DEBRIS
  SHIELD_MAX = 4
  LIVES = 3
  PARKED = -1000             # a line with both ends here lies behind the camera

  # enemy kinds
  DART = 0                   # comes straight
  WOBBLE = 1                 # sways side to side
  GUNNER = 2                 # slows down and shoots
  WING = 3                   # five in a line, weaving
  RADIUS = [22, 26, 28, 22]
  HP = [1, 1, 3, 1]
  SCORE = [100, 150, 300, 200]
  COLOR = [0xE0, 0xF0, 0xE3, 0xFC]
  WAVES = [DART, WOBBLE, DART, WING, GUNNER, WOBBLE, WING, GUNNER]

  SHIP_PTS = [0, 0, 34,  -32, -4, -8,  32, -4, -8,  0, 9, -6,  0, -5, -10,  -12, -2, -8,  12, -2, -8]
  SHIP_EDGES = [0, 1, 0, 2, 0, 3, 0, 4, 1, 5, 2, 6, 5, 3, 6, 3, 5, 4, 6, 4, 1, 3, 2, 3]
  SHAPES = [
    # dart: a pyramid pointing at the player
    [[0, 0, -30,  -18, -12, 15,  18, -12, 15,  18, 12, 15,  -18, 12, 15],
     [0, 1, 0, 2, 0, 3, 0, 4, 1, 2, 2, 3, 3, 4, 4, 1]],
    # wobble: an octahedron
    [[25, 0, 0,  -25, 0, 0,  0, 25, 0,  0, -25, 0,  0, 0, 25,  0, 0, -25],
     [0, 2, 0, 3, 0, 4, 0, 5, 1, 2, 1, 3, 1, 4, 1, 5, 2, 4, 4, 3, 3, 5, 5, 2]],
    # gunner: a flat box with a barrel
    [[-28, -8, -20,  28, -8, -20,  28, 8, -20,  -28, 8, -20,
      -28, -8, 20,  28, -8, 20,  28, 8, 20,  -28, 8, 20,  0, 0, -20,  0, 0, -45],
     [0, 1, 1, 2, 2, 3, 3, 0, 4, 5, 5, 6, 6, 7, 7, 4, 0, 4, 1, 5, 2, 6, 3, 7, 8, 9]],
    # wing: a chevron with a fin
    [[0, 0, -22,  -28, 0, 14,  28, 0, 14,  0, 0, 8,  0, 10, 6],
     [0, 1, 0, 2, 1, 3, 2, 3, 0, 4, 1, 4, 2, 4]]
  ]

  def on_create
    @w = @user_area_width
    @h = @user_area_height
    @cam = FmrbGfx::Camera3D.new(focal: 220, cx: @w / 2, cy: @h * 2 / 5,
                                 near: 12, far: 2000,
                                 fog_near: 500, fog_far: FAR, fog_color: 0)
    @ship = FmrbGfx::Mesh.new(SHIP_PTS, SHIP_EDGES, 0x1F)
    @meshes = []
    i = 0
    while i < SHAPES.size
      @meshes << FmrbGfx::Mesh.new(SHAPES[i][0], SHAPES[i][1], COLOR[i])
      i += 1
    end
    @sin = Array.new(256, 0)   # sin * 256, 256 a turn
    i = 0
    while i < 256
      @sin[i] = (Math.sin(i * 3.14159265 / 128) * 256).round
      i += 1
    end
    @grid = Array.new((CROSS + LONG) * 6, 0)
    fill_long_lines
    @enemies = Array.new(ENEMIES) { VwEnemy.new }
    @shx = Array.new(SHOTS, 0)
    @shy = Array.new(SHOTS, 0)
    @shz = Array.new(SHOTS, 0)
    @shon = Array.new(SHOTS, false)
    @bx = Array.new(BULLETS, 0)      # x and y are 16 times finer
    @by = Array.new(BULLETS, 0)
    @bz = Array.new(BULLETS, 0)
    @bvx = Array.new(BULLETS, 0)
    @bvy = Array.new(BULLETS, 0)
    @bon = Array.new(BULLETS, false)
    # debris: 10 numbers a line -- middle (x y z), speed (x y z),
    # half its length (x y z, 16 times finer), frames left
    @d = Array.new(DEBRIS * 10, 0)
    @dc = Array.new(DEBRIS, 0)
    @dnext = 0
    @dtime = 0                   # frames until every debris line is gone
    # every loose 3D line of a frame (shots, bullets, debris) goes in one call
    @fx = Array.new(FX_MAX * 6, PARKED)
    @fxc = Array.new(FX_MAX, 0xFF)
    @fxp = 0
    @ret = Array.new(32, 0)
    @held = {}
    @debug = false
    @tick = 0
    @scroll = 0
    @frames = 0
    @fps_t = Machine.board_millis
    @fps = 0
    @sum = 0
    @max = 0
    @avg = 0
    @top = 0
    @due = Machine.board_millis
    reset_game
    @gfx.set_font(:default)
  end

  def reset_game
    @score = 0
    @lives = LIVES
    @shield = SHIELD_MAX
    @inv = 60
    @flash = 0
    @dead = 0
    @over = false
    @x = 0
    @y = 0
    @roll = 0
    @gap = 0
    @wave = 0
    @wave_t = 60
    i = 0
    while i < ENEMIES
      @enemies[i].on = false
      i += 1
    end
    i = 0
    while i < SHOTS
      @shon[i] = false
      i += 1
    end
    i = 0
    while i < BULLETS
      @bon[i] = false
      i += 1
    end
    GC.start
  end

  def on_event(ev)
    case ev[:type]
    when :key_down
      sc = ev[:scancode]
      @held[sc] = true
      @debug = !@debug if sc == FmrbConst::KEY_D
      reset_game if sc == FmrbConst::KEY_ENTER && @over
      stop if sc == FmrbConst::KEY_ESC
    when :key_up
      @held[ev[:scancode]] = false
    end
  end

  def on_update
    t0 = Machine.board_millis
    step
    draw
    t1 = Machine.board_millis
    spent = t1 - t0
    @sum += spent
    @max = spent if spent > @max
    @frames += 1
    if t1 - @fps_t >= 1000
      @fps = @frames * 1000 / (t1 - @fps_t)
      @avg = @sum / @frames
      @top = @max
      @sum = 0
      @max = 0
      @frames = 0
      @fps_t = t1
    end
    # Wait until the next frame is due, counted from when this one was due,
    # so time the system adds to a wait does not add up frame by frame.
    @due += FRAME_MS
    w = @due - Machine.board_millis
    if w < 1
      @due = Machine.board_millis    # fell behind: start counting again
      w = 1
    end
    w
  end

  # ---- moving -------------------------------------------------------------

  def step
    @tick += 1
    @scroll = (@scroll + SPEED) % GRID
    move_ship
    move_shots
    spawn_waves unless @over
    move_enemies
    move_bullets
    move_debris
    # the camera follows the ship halfway, so the ship moves on the screen too
    @cam.move_to(@x / 2, @y / 2 + 20, 0)
  end

  def alive?
    @dead == 0 && !@over
  end

  def move_ship
    @inv -= 1 if @inv > 0
    @flash -= 1 if @flash > 0
    if @dead > 0
      @dead -= 1
      respawn if @dead == 0
      return
    end
    return if @over
    dx = 0
    dy = 0
    dx -= 1 if @held[FmrbConst::KEY_LEFT]
    dx += 1 if @held[FmrbConst::KEY_RIGHT]
    dy += 1 if @held[FmrbConst::KEY_UP]
    dy -= 1 if @held[FmrbConst::KEY_DOWN]
    @x = (@x + dx * 5).clamp(-LIMIT_X, LIMIT_X)
    @y = (@y + dy * 4).clamp(LIMIT_Y_LO, LIMIT_Y_HI)
    target = dx * 2
    @roll += 1 if @roll < target
    @roll -= 1 if @roll > target
    @gap -= 1 if @gap > 0
    if @gap == 0 && (@held[FmrbConst::KEY_Z] || @held[FmrbConst::KEY_SPACE])
      fire(@x - 12)
      fire(@x + 12)
      @gap = SHOT_GAP
    end
  end

  def respawn
    if @lives <= 0
      @over = true
    else
      @shield = SHIELD_MAX
      @inv = 90
      @x = 0
      @y = 0
      @roll = 0
    end
    GC.start
  end

  def fire(x)
    i = 0
    while i < SHOTS
      unless @shon[i]
        @shon[i] = true
        @shx[i] = x
        @shy[i] = @y - 2
        @shz[i] = SHIP_Z + 20
        return
      end
      i += 1
    end
  end

  def move_shots
    i = 0
    while i < SHOTS
      if @shon[i]
        z = @shz[i] + SHOT_SPEED
        if z > FAR + 300
          @shon[i] = false
        else
          @shz[i] = z
          hit_enemy(i)
        end
      end
      i += 1
    end
  end

  # A shot sweeps from where it was to where it is this frame; an enemy is a
  # box of its radius.
  def hit_enemy(i)
    sx = @shx[i]
    sy = @shy[i]
    sz = @shz[i]
    es = @enemies
    k = 0
    while k < ENEMIES
      e = es[k]
      if e.on && e.t >= 0
        r = RADIUS[e.kind]
        ez = e.z
        if sz >= ez - r && sz - SHOT_SPEED - 20 <= ez + r &&
           (sx - e.x).abs < r + 4 && (sy - e.y).abs < r + 4
          @shon[i] = false
          e.hp -= 1
          if e.hp <= 0
            @score += SCORE[e.kind]
            kill_enemy(e)
          else
            e.flash = 3
          end
          return
        end
      end
      k += 1
    end
  end

  def kill_enemy(e)
    e.on = false
    s = SHAPES[e.kind]
    explode(s[0], s[1], e.x, e.y, e.z, COLOR[e.kind])
  end

  def spawn_waves
    @wave_t -= 1
    return if @wave_t > 0
    kind = WAVES[@wave % WAVES.size]
    @wave += 1
    case kind
    when DART      # three in a row, toward where the ship is
      j = 0
      while j < 3
        spawn(DART, @x + rand(81) - 40, @y + rand(41) - 20, SPAWN_Z + j * 150, 0)
        j += 1
      end
      @wave_t = 70
    when WOBBLE    # two, swaying against each other
      spawn(WOBBLE, -60, rand(60) - 10, SPAWN_Z, 0)
      spawn(WOBBLE, 60, rand(60) - 10, SPAWN_Z + 100, 128)
      @wave_t = 70
    when GUNNER
      spawn(GUNNER, rand(161) - 80, rand(50) + 10, SPAWN_Z, 0)
      @wave_t = 90
    else           # five wings, one after another on the same path
      base = rand(81) - 40
      j = 0
      while j < 5
        e = spawn(WING, base, 20, SPAWN_Z, 0)
        e.t = -j * 10 if e
        j += 1
      end
      @wave_t = 110
    end
  end

  def spawn(kind, x, y, z, phase)
    es = @enemies
    k = 0
    while k < ENEMIES
      e = es[k]
      unless e.on
        e.on = true
        e.kind = kind
        e.x = x
        e.y = y
        e.bx = x
        e.by = y
        e.z = z
        e.t = 0
        e.hp = HP[kind]
        e.fire = 30 + rand(30)
        e.flash = 0
        e.phase = phase
        return e
      end
      k += 1
    end
    nil
  end

  def move_enemies
    es = @enemies
    sn = @sin
    k = 0
    while k < ENEMIES
      e = es[k]
      if e.on
        t = e.t + 1
        e.t = t
        if t >= 0
          case e.kind
          when DART
            e.z -= 20
          when WOBBLE
            e.z -= 14
            e.x = e.bx + sn[(t * 4 + e.phase) & 255] * 70 / 256
          when GUNNER
            e.z -= e.z > 800 ? 14 : 4
            e.x = e.bx + sn[(t * 2) & 255] * 30 / 256
            e.fire -= 1
            if e.fire <= 0 && e.z > 300 && alive?
              shoot(e)
              e.fire = 40
            end
          else
            e.z -= 14
            e.x = e.bx + sn[(t * 3) & 255] * 90 / 256
            e.y = e.by + sn[(t * 3 + 64) & 255] * 35 / 256
          end
          e.flash -= 1 if e.flash > 0
          if e.z < 20
            e.on = false
          elsif alive? && (e.z - SHIP_Z).abs < 24
            r = RADIUS[e.kind]
            if (e.x - @x).abs < r + 26 && (e.y - @y).abs < r + 8
              kill_enemy(e)            # a crash: it breaks, no points
              damage(2)
            end
          end
        end
      end
      k += 1
    end
  end

  # An enemy bullet flies to where the ship is now.
  def shoot(e)
    i = 0
    while i < BULLETS
      unless @bon[i]
        n = (e.z - SHIP_Z) / BULLET_SPEED
        n = 1 if n < 1
        @bon[i] = true
        @bx[i] = e.x * 16
        @by[i] = e.y * 16
        @bz[i] = e.z - 40
        @bvx[i] = (@x - e.x) * 16 / n
        @bvy[i] = (@y - e.y) * 16 / n
        return
      end
      i += 1
    end
  end

  def move_bullets
    i = 0
    while i < BULLETS
      if @bon[i]
        @bx[i] += @bvx[i]
        @by[i] += @bvy[i]
        z = @bz[i] - BULLET_SPEED
        @bz[i] = z
        if z < 20
          @bon[i] = false
        elsif z <= SHIP_Z && z + BULLET_SPEED > SHIP_Z && alive? &&
              (@bx[i] / 16 - @x).abs < 20 && (@by[i] / 16 - @y).abs < 10
          @bon[i] = false
          damage(1)
        end
      end
      i += 1
    end
  end

  def damage(n)
    return if @inv > 0
    @shield -= n
    @flash = 6
    @inv = 20
    return if @shield > 0
    @shield = 0
    @lives -= 1
    explode(SHIP_PTS, SHIP_EDGES, @x, @y, SHIP_Z, 0x1F)
    @dead = 60
  end

  # Every edge of the shape becomes a loose line flying out from the middle.
  def explode(pts, edges, ox, oy, oz, color)
    d = @d
    n = edges.size
    i = 0
    while i < n
      a = edges[i] * 3
      b = edges[i + 1] * 3
      s = @dnext
      @dnext = (s + 1) % DEBRIS
      k = s * 10
      mx = (pts[a] + pts[b]) / 2
      my = (pts[a + 1] + pts[b + 1]) / 2
      mz = (pts[a + 2] + pts[b + 2]) / 2
      d[k] = ox + mx
      d[k + 1] = oy + my
      d[k + 2] = oz + mz
      d[k + 3] = mx / 3 + rand(7) - 3
      d[k + 4] = my / 3 + rand(7) - 1
      d[k + 5] = mz / 3 + rand(7) - 3 - SPEED / 2
      d[k + 6] = (pts[b] - pts[a]) * 8
      d[k + 7] = (pts[b + 1] - pts[a + 1]) * 8
      d[k + 8] = (pts[b + 2] - pts[a + 2]) * 8
      d[k + 9] = 30 + rand(6)
      @dc[s] = color
      i += 2
    end
    @dtime = 36                  # longer than any line lives
  end

  # The lines fly, fall a little and turn (half of them about z, half about x).
  def move_debris
    return if @dtime == 0        # nothing has broken lately: skip the table
    @dtime -= 1
    d = @d
    k = 0
    lim = DEBRIS * 10
    odd = false
    while k < lim
      life = d[k + 9]
      if life > 0
        d[k] += d[k + 3]
        d[k + 1] += d[k + 4]
        d[k + 2] += d[k + 5]
        d[k + 4] -= 1
        hy = d[k + 7]
        if odd
          hz = d[k + 8]
          d[k + 7] = (hy * 250 - hz * 56) / 256
          d[k + 8] = (hy * 56 + hz * 250) / 256
        else
          hx = d[k + 6]
          d[k + 6] = (hx * 250 - hy * 56) / 256
          d[k + 7] = (hx * 56 + hy * 250) / 256
        end
        d[k + 9] = life - 1
      end
      odd = !odd
      k += 10
    end
  end

  # ---- drawing ------------------------------------------------------------

  def draw
    clear_user_area(FmrbGfx::BLACK)
    g = @gfx
    cam = @cam
    n = draw_grid(g, cam)
    n += draw_enemies(g, cam)
    n += draw_fx(g, cam)
    if alive? && (@inv == 0 || (@tick & 2) == 0)
      n += g.draw_mesh(@ship, cam, @x, @y, SHIP_Z, roll: -@roll * ROLL_STEP,
                       color: @flash > 0 ? 0xFF : nil)
    end
    draw_reticle(g, cam) if alive?
    draw_hud(g, n)
    g.present
  end

  # The lines into the distance stay where they are: written once.
  def fill_long_lines
    a = @grid
    k = CROSS * 6
    x = -GRID_X
    while x <= GRID_X
      a[k] = x
      a[k + 1] = GROUND
      a[k + 2] = 12
      a[k + 3] = x
      a[k + 4] = GROUND
      a[k + 5] = FAR
      k += 6
      x += GRID
    end
  end

  # Cross lines flow toward the camera; the fog dims the far ones.
  def draw_grid(g, cam)
    a = @grid
    z = GRID - @scroll
    k = 0
    while k < CROSS * 6
      a[k] = -GRID_X
      a[k + 1] = GROUND
      a[k + 2] = z
      a[k + 3] = GRID_X
      a[k + 4] = GROUND
      a[k + 5] = z
      z += GRID
      k += 6
    end
    g.draw_lines3d(a, cam, 0x14)
  end

  def draw_enemies(g, cam)
    es = @enemies
    ms = @meshes
    sn = @sin
    n = 0
    k = 0
    while k < ENEMIES
      e = es[k]
      if e.on && e.t >= 0
        t = e.t
        c = e.flash > 0 ? 0xFF : nil
        case e.kind
        when DART
          n += g.draw_mesh(ms[DART], cam, e.x, e.y, e.z, roll: t * 24, color: c)
        when WOBBLE
          n += g.draw_mesh(ms[WOBBLE], cam, e.x, e.y, e.z, yaw: t * 16, color: c)
        when GUNNER
          n += g.draw_mesh(ms[GUNNER], cam, e.x, e.y, e.z, color: c)
        else       # leans into its turn
          n += g.draw_mesh(ms[WING], cam, e.x, e.y, e.z,
                           roll: -sn[(t * 3 + 64) & 255] / 2, color: c)
        end
      end
      k += 1
    end
    n
  end

  # Shots, enemy bullets and debris, one draw_lines3d with a colour a line.
  # The array keeps its size; lines not used this frame are put behind the
  # camera, where they are cut away.
  def draw_fx(g, cam)
    a = @fx
    c = @fxc
    j = 0
    i = 0
    while i < SHOTS
      if @shon[i]
        k = j * 6
        x = @shx[i]
        y = @shy[i]
        z = @shz[i]
        a[k] = x
        a[k + 1] = y
        a[k + 2] = z - SHOT_LEN
        a[k + 3] = x
        a[k + 4] = y
        a[k + 5] = z
        # a cross at its head, so it still shows far away
        a[k + 6] = x - 5
        a[k + 7] = y
        a[k + 8] = z
        a[k + 9] = x + 5
        a[k + 10] = y
        a[k + 11] = z
        a[k + 12] = x
        a[k + 13] = y - 5
        a[k + 14] = z
        a[k + 15] = x
        a[k + 16] = y + 5
        a[k + 17] = z
        c[j] = 0xFF
        c[j + 1] = 0xFF
        c[j + 2] = 0xFF
        j += 3
      end
      i += 1
    end
    col = (@tick & 2) == 0 ? 0xF3 : 0xFF
    i = 0
    while i < BULLETS
      if @bon[i]
        k = j * 6
        x = @bx[i] / 16
        y = @by[i] / 16
        z = @bz[i]
        a[k] = x - 6
        a[k + 1] = y
        a[k + 2] = z
        a[k + 3] = x + 6
        a[k + 4] = y
        a[k + 5] = z
        a[k + 6] = x
        a[k + 7] = y - 6
        a[k + 8] = z
        a[k + 9] = x
        a[k + 10] = y + 6
        a[k + 11] = z
        a[k + 12] = x
        a[k + 13] = y
        a[k + 14] = z - 6
        a[k + 15] = x
        a[k + 16] = y
        a[k + 17] = z + 6
        c[j] = col
        c[j + 1] = col
        c[j + 2] = col
        j += 3
      end
      i += 1
    end
    d = @d
    dc = @dc
    s = @dtime == 0 ? DEBRIS : 0
    while s < DEBRIS
      q = s * 10
      life = d[q + 9]
      if life > 0
        k = j * 6
        mx = d[q]
        my = d[q + 1]
        mz = d[q + 2]
        hx = d[q + 6] / 16
        hy = d[q + 7] / 16
        hz = d[q + 8] / 16
        a[k] = mx - hx
        a[k + 1] = my - hy
        a[k + 2] = mz - hz
        a[k + 3] = mx + hx
        a[k + 4] = my + hy
        a[k + 5] = mz + hz
        c[j] = life > 27 ? 0xFF : (life > 10 ? dc[s] : dim(dc[s], life))
        j += 1
      end
      s += 1
    end
    m = j
    p = @fxp
    @fxp = j
    while m < p
      k = m * 6
      a[k + 2] = PARKED
      a[k + 5] = PARKED
      m += 1
    end
    g.draw_lines3d(a, cam, c)
  end

  # A colour (RGB 3-3-2) darkened to level/11.
  def dim(c, level)
    r = (c >> 5) * level / 11
    gr = ((c >> 2) & 7) * level / 11
    b = (c & 3) * level / 11
    (r << 5) | (gr << 2) | b
  end

  # Two squares ahead of the ship: where its shots go.
  def draw_reticle(g, cam)
    a = @ret
    j = square(a, 0, cam.project(@x, @y, SHIP_Z + 400), 9)
    j = square(a, j, cam.project(@x, @y, SHIP_Z + 900), 5)
    g.draw_lines(a, 0x1C) if j == 32
  end

  def square(a, j, p, r)
    return j unless p
    x = p[0]
    y = p[1]
    a[j] = x - r
    a[j + 1] = y - r
    a[j + 2] = x + r
    a[j + 3] = y - r
    a[j + 4] = x + r
    a[j + 5] = y - r
    a[j + 6] = x + r
    a[j + 7] = y + r
    a[j + 8] = x + r
    a[j + 9] = y + r
    a[j + 10] = x - r
    a[j + 11] = y + r
    a[j + 12] = x - r
    a[j + 13] = y + r
    a[j + 14] = x - r
    a[j + 15] = y - r
    j + 16
  end

  def draw_hud(g, n)
    g.draw_text(4, 4, "SCORE #{@score}", 0xFF)
    g.draw_text(@w / 2 - 20, 4, "SHIP #{@lives}", 0xFF)
    x = @w - 4 - SHIELD_MAX * 14
    g.draw_text(x - 50, 4, "SHIELD", 0xFF)
    i = 0
    while i < SHIELD_MAX
      if i < @shield
        g.fill_rect(x + i * 14, 5, 11, 7, @shield == 1 ? 0xE0 : 0x1F)
      else
        g.draw_rect(x + i * 14, 5, 11, 7, 0x49)
      end
      i += 1
    end
    if @over
      g.draw_text(@w / 2 - 27, @h / 2 - 12, "GAME OVER", 0xFF)
      g.draw_text(@w / 2 - 45, @h / 2 + 4, "ENTER: PLAY AGAIN", 0xB6)
    end
    if @debug
      g.draw_text(4, @h - 12, "fps #{@fps}  ms #{@avg} max #{@top}  lines #{n}", 0xB6)
    end
  end
end
