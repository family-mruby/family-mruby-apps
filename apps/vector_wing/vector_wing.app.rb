# Vector Wing: a wireframe 3D rail shooter (step 1: the drawing).
#
# The world is drawn with draw_line only. Everything 3D is integer maths here:
# a point is (x, y, z) in world units, the camera looks down +z, and a point
# projects to (CX + x * FOCAL / z, CY - y * FOCAL / z). Lines whose ends both
# lie behind the near plane are skipped; a line crossing it is cut there.
#
# Keys: arrows move, S adds test cubes (to find how many lines a frame
# affords), Esc quits.

# A wireframe shape: points [x, y, z, ...] and edges [a, b, ...] (point
# numbers), one colour.
class VwModel
  attr_reader :pts, :edges, :color

  def initialize(pts, edges, color)
    @pts = pts
    @edges = edges
    @color = color
  end
end

# Projects and draws. Holds the screen buffers for one model's points so a
# point is projected once a frame however many edges use it.
class VwView
  FOCAL = 220
  NEAR = 12
  attr_accessor :cam_x, :cam_y, :dry
  attr_reader :lines

  def initialize(gfx, cx, cy)
    @gfx = gfx
    @cx = cx
    @cy = cy
    @cam_x = 0
    @cam_y = 0
    @lines = 0
    @wx = Array.new(64, 0)        # world (camera-relative) coordinates of a model's points
    @wy = Array.new(64, 0)
    @wz = Array.new(64, 0)
    @sx = Array.new(64, 0)        # their screen positions (when in front of the near plane)
    @sy = Array.new(64, 0)
  end

  def start_frame
    @lines = 0
  end

  # A line between two camera-relative points, cut at the near plane.
  def line3(x0, y0, z0, x1, y1, z1, color)
    if z0 < NEAR
      return if z1 < NEAR
      t = (NEAR - z0) * 256 / (z1 - z0)
      x0 += (x1 - x0) * t / 256
      y0 += (y1 - y0) * t / 256
      z0 = NEAR
    elsif z1 < NEAR
      t = (NEAR - z1) * 256 / (z0 - z1)
      x1 += (x0 - x1) * t / 256
      y1 += (y0 - y1) * t / 256
      z1 = NEAR
    end
    sx0 = @cx + x0 * FOCAL / z0
    sy0 = @cy - y0 * FOCAL / z0
    sx1 = @cx + x1 * FOCAL / z1
    sy1 = @cy - y1 * FOCAL / z1
    @gfx.draw_line(sx0, sy0, sx1, sy1, color) unless @dry
    @lines += 1
  end

  # A world line (camera offset applied).
  def wline(x0, y0, z0, x1, y1, z1, color)
    line3(x0 - @cam_x, y0 - @cam_y, z0, x1 - @cam_x, y1 - @cam_y, z1, color)
  end

  # A level line across the view at depth z (the ground grid's cross lines).
  def hline(x0, x1, y, z, color)
    return if z < NEAR
    sy = @cy - (y - @cam_y) * FOCAL / z
    @gfx.draw_line(@cx + (x0 - @cam_x) * FOCAL / z, sy, @cx + (x1 - @cam_x) * FOCAL / z, sy, color) unless @dry
    @lines += 1
  end

  # A model at (ox, oy, oz), rolled by (rc, rs) = cos, sin * 256 about z.
  # Each point is moved and projected once; an edge with both ends in front
  # is drawn from those, and only one crossing the near plane is cut.
  def model(m, ox, oy, oz, rc = 256, rs = 0)
    pts = m.pts
    n = pts.size
    wx = @wx
    wy = @wy
    wz = @wz
    sx = @sx
    sy = @sy
    cx = @cx
    cy = @cy
    ox -= @cam_x
    oy -= @cam_y
    i = 0
    k = 0
    while k < n
      x = pts[k]
      y = pts[k + 1]
      px = (x * rc - y * rs) / 256 + ox
      py = (x * rs + y * rc) / 256 + oy
      pz = pts[k + 2] + oz
      wx[i] = px
      wy[i] = py
      wz[i] = pz
      if pz >= NEAR
        sx[i] = cx + px * FOCAL / pz
        sy[i] = cy - py * FOCAL / pz
      end
      i += 1
      k += 3
    end
    e = m.edges
    c = m.color
    g = @gfx
    dry = @dry
    drawn = 0
    i = 0
    n = e.size
    while i < n
      a = e[i]
      b = e[i + 1]
      if wz[a] >= NEAR && wz[b] >= NEAR
        g.draw_line(sx[a], sy[a], sx[b], sy[b], c) unless dry
        drawn += 1
      else
        line3(wx[a], wy[a], wz[a], wx[b], wy[b], wz[b], c)
      end
      i += 2
    end
    @lines += drawn
  end
end

class VectorWingApp < FmrbApp
  FRAME_MS = 33
  GROUND = -60               # the ground's height
  GRID = 60                  # grid spacing
  FAR = 1500                 # how far the grid reaches
  GRID_X = 480               # the grid's half width
  SHIP_Z = 130               # the ship's distance ahead of the camera
  SPEED = 12                 # how far the world moves a frame
  LIMIT_X = 120              # how far the ship may go
  LIMIT_Y_LO = -40
  LIMIT_Y_HI = 60
  # cos, sin * 256 for the ship's roll: -2..2 steps of 10 degrees
  ROLL = [241, -88, 252, -44, 256, 0, 252, 44, 241, 88]

  def on_create
    @w = @user_area_width
    @h = @user_area_height
    @view = VwView.new(@gfx, @w / 2, @h * 2 / 5)
    @ship = VwModel.new(
      [0, 0, 34,  -32, -4, -8,  32, -4, -8,  0, 9, -6,  0, -5, -10,  -12, -2, -8,  12, -2, -8],
      [0, 1, 0, 2, 0, 3, 0, 4, 1, 5, 2, 6, 5, 3, 6, 3, 5, 4, 6, 4, 1, 3, 2, 3],
      0x1F)
    @cube = VwModel.new(
      [-20, -20, -20, 20, -20, -20, 20, 20, -20, -20, 20, -20,
       -20, -20, 20, 20, -20, 20, 20, 20, 20, -20, 20, 20],
      [0, 1, 1, 2, 2, 3, 3, 0, 4, 5, 5, 6, 6, 7, 7, 4, 0, 4, 1, 5, 2, 6, 3, 7],
      0xE8)
    @x = 0
    @y = 0
    @roll = 0                  # -2..2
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
      @cubes = (@cubes + 8) % 64 if sc == FmrbConst::KEY_S
      @view.dry = !@view.dry if sc == FmrbConst::KEY_D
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
    @view.cam_x = @x / 2
    @view.cam_y = @y / 2 + 20
  end

  def draw
    clear_user_area(FmrbGfx::BLACK)
    v = @view
    v.start_frame
    draw_grid(v)
    draw_cubes(v)
    r = (@roll + 2) * 2
    v.model(@ship, @x, @y, SHIP_Z, ROLL[r], ROLL[r + 1])
    @gfx.draw_text(4, 4, "fps #{@fps}  ms #{@avg} max #{@top}  lines #{v.lines}  cubes #{@cubes}#{@view.dry ? " dry" : ""}", 0xFF)
    @gfx.present
  end

  # Cross lines flow toward the camera; long lines run into the distance.
  def draw_grid(v)
    z = GRID - @scroll
    while z < FAR
      v.hline(-GRID_X, GRID_X, GROUND, z, z < FAR / 3 ? 0x14 : 0x0C)
      z += GRID
    end
    x = -GRID_X
    while x <= GRID_X
      v.wline(x, GROUND, VwView::NEAR, x, GROUND, FAR, 0x0C)
      x += GRID
    end
  end

  # Test load: cubes standing on the grid, flowing with it.
  def draw_cubes(v)
    i = 0
    while i < @cubes
      x = (i % 8 - 4) * 70 + 35
      z = (i / 8) * 180 + 200 - (@scroll * 3) % 180
      v.model(@cube, x, GROUND + 20, z)
      i += 1
    end
  end
end
