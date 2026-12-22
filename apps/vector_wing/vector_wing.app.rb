# Vector Wing: a wireframe 3D rail shooter (step 1: the drawing).
#
# The 3D work is the firmware's: shapes are FmrbGfx::Mesh (points and edges
# held in C), the view is an FmrbGfx::Camera3D, and @gfx.draw_mesh /
# draw_lines3d turn, cut, project, fog and draw in one call each. Ruby only
# keeps where things are. Angles are 1024 a turn, scale 256 is 1x.
#
# Keys: arrows move, S adds test cubes (to see how many lines a frame
# affords), Esc quits.

class VectorWingApp < FmrbApp
  FRAME_MS = 33
  GROUND = -60               # the ground's height
  GRID = 60                  # grid spacing
  FAR = 1500                 # how far the grid reaches
  GRID_X = 480               # the grid's half width
  CROSS = 25                 # FAR / GRID: cross lines on the ground
  LONG = 17                  # 2 * GRID_X / GRID + 1: lines into the distance
  SHIP_Z = 130               # the ship's distance ahead of the camera
  SPEED = 12                 # how far the world moves a frame
  LIMIT_X = 120              # how far the ship may go
  LIMIT_Y_LO = -40
  LIMIT_Y_HI = 60
  ROLL_STEP = 28             # about 10 degrees of roll a step (1024 a turn)
  CUBES_MAX = 128

  def on_create
    @w = @user_area_width
    @h = @user_area_height
    @cam = FmrbGfx::Camera3D.new(focal: 220, cx: @w / 2, cy: @h * 2 / 5,
                                 near: 12, far: 2000,
                                 fog_near: 500, fog_far: FAR, fog_color: 0)
    @ship = FmrbGfx::Mesh.new(
      [0, 0, 34,  -32, -4, -8,  32, -4, -8,  0, 9, -6,  0, -5, -10,  -12, -2, -8,  12, -2, -8],
      [0, 1, 0, 2, 0, 3, 0, 4, 1, 5, 2, 6, 5, 3, 6, 3, 5, 4, 6, 4, 1, 3, 2, 3],
      0x1F)
    @cube = FmrbGfx::Mesh.new(
      [-20, -20, -20, 20, -20, -20, 20, 20, -20, -20, 20, -20,
       -20, -20, 20, 20, -20, 20, 20, 20, 20, -20, 20, 20],
      [0, 1, 1, 2, 2, 3, 3, 0, 4, 5, 5, 6, 6, 7, 7, 4, 0, 4, 1, 5, 2, 6, 3, 7],
      0xE8)
    @grid = Array.new((CROSS + LONG) * 6, 0)
    fill_long_lines
    @x = 0
    @y = 0
    @roll = 0                  # -2..2 steps
    @scroll = 0
    @held = {}
    @cubes = 0
    @frames = 0
    @fps_t = Machine.board_millis
    @fps = 0
    @spent = 0
    @sum = 0
    @max = 0
    @avg = 0
    @top = 0
    @due = Machine.board_millis
    @gfx.set_font(:default)
  end

  def on_event(ev)
    case ev[:type]
    when :key_down
      sc = ev[:scancode]
      @held[sc] = true
      @cubes = (@cubes + 16) % (CUBES_MAX + 16) if sc == FmrbConst::KEY_S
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
    @spent = t1 - t0
    @sum += @spent
    @max = @spent if @spent > @max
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

  def step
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
    @scroll = (@scroll + SPEED) % GRID
    # the camera follows the ship halfway, so the ship moves on the screen too
    @cam.move_to(@x / 2, @y / 2 + 20, 0)
  end

  def draw
    clear_user_area(FmrbGfx::BLACK)
    g = @gfx
    cam = @cam
    n = draw_grid(g, cam)
    n += draw_cubes(g, cam)
    n += g.draw_mesh(@ship, cam, @x, @y, SHIP_Z, roll: -@roll * ROLL_STEP)
    g.draw_text(4, 4, "fps #{@fps}  ms #{@avg} max #{@top}  lines #{n}  cubes #{@cubes}", 0xFF)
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
    CROSS + LONG               # lines handed over (some may fall outside the view)
  end

  # Test load: cubes standing on the grid, flowing with it.
  def draw_cubes(g, cam)
    n = 0
    i = 0
    while i < @cubes
      x = (i % 8 - 4) * 70 + 35
      z = (i / 8) * 120 + 200 - (@scroll * 3) % 120
      n += g.draw_mesh(@cube, cam, x, GROUND + 20, z, yaw: i * 64)
      i += 1
    end
    n
  end
end
