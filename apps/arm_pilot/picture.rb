# The arm as a 3D picture: lines (the firmware's draw_mesh and draw_lines3d) or
# filled faces (its fill_meshes), and between two readings of its angles the
# way from one to the other. Knows nothing of the arm's calls.
#
# It is drawn into an image of its own that is laid over the window at the
# place of the picture: what goes past its edge is cut there. There are two of
# them, one shown while the next picture is drawn into the other: the screen
# may be put together at any time, and one image showed it half drawn. place
# makes them, close gives them back.
class ArmPicture
  BACK = 0x25          # dark blue
  DESK = 0x72
  GRID = 0x96
  WIRE_GRID = 0x4A
  GUIDE = 0xE0
  IDLE_GUIDE = 0x92
  SHELL = 0xFF
  DARK = 0x49          # the links of the gripper
  WIRE_DARK = 0x92     # and as lines
  # orange, green, pink, blue
  THING_COLORS = [0xEC, 0x59, 0xEF, 0x57]
  # Where the light comes from, as the eye sees it: from the left, above and
  # behind it, however the picture is turned. How much is left on what looks
  # away (of 256), and the steps between: with four of them the shell stays
  # gray in RGB332, more would show it blue and yellow by turns.
  LIGHT = [-50, 80, -45]
  LIGHT_LEFT = 40
  LIGHT_STEPS = 4
  # The desk's lines, mm: forward from, to; to each side; from one to the next.
  NEAR = -200
  FAR = 400
  SIDE = 300
  STEP = 100
  TILT = [-1.45, -0.1] # the eye stays over the desk

  attr_reader :solids

  def initialize(gfx)
    @gfx = gfx
    @solids = ArmSolids.new
    @cam = FmrbGfx::Camera3D.new(near: 100)
    @arm = @solids.places
    ArmShapes.arm(SHELL, DARK).each_with_index { |m, i| @arm[i][0] = m }
    @parts = @arm # and the things
    @grid3 = grid
    @yaw = -0.8
    @pitch = -0.45
  end

  # Where the picture is in the window, and its size.
  def place(x, y, w, h)
    if @images.nil? || @w != w || @h != h
      close
      @images = [SpriteImage.new(@gfx, width: w, height: h), SpriteImage.new(@gfx, width: w, height: h)]
      @shown = SpriteInstance.new(@gfx, @images, x: x, y: y)
      @next = 1 # the one that is drawn into
      @w = w
      @h = h
      @solids.view(w, h)
      @cam.focal = @solids.focal.round
      @cam.cx = w / 2
      @cam.cy = h / 2
      turn(0, 0)
    end
    @shown.move(x, y)
    @shown.visible = true
  end

  def hide
    @shown.visible = false if @shown
  end

  def close
    return if @images.nil?
    @shown.destroy
    @images.each { |i| i.destroy }
    @images = @shown = nil
  end

  # The picture follows the hand that drags it, dots.
  def turn(dx, dy)
    @yaw += dx * 3.0 / @w
    @pitch -= dy * 3.0 / @w
    @pitch = TILT[0] if @pitch < TILT[0]
    @pitch = TILT[1] if @pitch > TILT[1]
    @solids.look(@yaw, @pitch)
    cy = Math.cos(@yaw)
    cp = Math.cos(@pitch)
    m = ArmSolids::MIDDLE
    e = ArmSolids::EYE * 10
    @cam.move_to((-10 * m[1] - e * Math.sin(@yaw) * cp).round, (10 * m[2] - e * Math.sin(@pitch)).round,
                 (10 * m[0] - e * cy * cp).round)
    @cam.turn_to((@yaw * ArmSolids::TURN).round, (@pitch * ArmSolids::TURN).round, 0)
    x, y, z = LIGHT
    s = Math.sin(@yaw)
    c = Math.cos(@yaw)
    @light = [(x * c + z * s).round, y, (z * c - x * s).round, LIGHT_LEFT, LIGHT_STEPS]
    @desk = corner(FAR, SIDE) + corner(FAR, -SIDE) + corner(NEAR, -SIDE) + corner(NEAR, SIDE)
    @grid = []
    i = 0
    while i < @grid3.size
      @grid += corner(@grid3[i + 2] / 10, @grid3[i] / -10)
      i += 3
    end
  end

  # What is on the desk, as the arm's motion tells it.
  def things=(list)
    parts = @arm.dup
    list.each do |t|
      next if t["pos"].nil? || t["size"].nil?
      place = ArmSolids.thing_place(t)
      color = THING_COLORS[(parts.size - @arm.size) % THING_COLORS.size]
      place[0] = ArmShapes.thing(t["shape"], t["size"], color)
      parts << place
    end
    @parts = parts
  end

  # The arm as it stands: six degrees, 0 (closed) to 100. nil: only the desk.
  def pose(angles, grip)
    @known = !angles.nil?
    @solids.pose(angles, grip) if angles
  end

  # Draws all of it. marks: name => where the hand was (m). live: the keys
  # steer the hand. The caller presents.
  def draw(fill, marks, live)
    start(fill, marks, live)
    step(nil)
  end

  # The same a piece at a time, for a caller that has something else to do
  # every few ms: start, then step until it returns true. Not to be
  # presented before that. The faces are one piece.
  def start(fill, marks, live)
    @fill = fill
    @marks = marks
    @live = live
    @done = 0
    @count = @known ? (fill ? 1 : @parts.size) + 1 : 0 # the last: the guides
    @images[@next].set_target
    backdrop
    @images[@next].reset_target
  end

  # Goes on until all is drawn or limit (Machine.board_millis) is reached.
  def step(limit)
    @images[@next].set_target
    while @done < @count && (limit.nil? || Machine.board_millis < limit)
      if @done == @count - 1
        guides
      else
        @fill ? faces : wire
      end
      @done += 1
    end
    @images[@next].reset_target
    return false if @done < @count
    @shown.frame = @next
    @next = 1 - @next
    true
  end

  def backdrop
    @gfx.fill_rect(0, 0, @w, @h, BACK)
    if @fill
      d = @desk
      @gfx.fill_triangles([d[0], d[1], d[2], d[3], d[4], d[5], d[0], d[1], d[4], d[5], d[6], d[7]], DESK)
      @gfx.draw_lines(@grid, GRID)
    else
      @gfx.draw_lines3d(@grid3, @cam, WIRE_GRID)
    end
  end

  # All of it at once: the firmware puts the faces in order.
  def faces
    @gfx.fill_meshes(@parts, @cam, light: @light)
  end

  # The next part as lines.
  def wire
    m, x, y, z, yaw, pitch, roll = @parts[@done]
    color = @done >= 8 && @done < 12 ? WIRE_DARK : nil
    @gfx.draw_mesh(m, @cam, x, y, z, yaw: yaw, pitch: pitch, roll: roll, color: color)
  end

  # How high the hand is: a line down to the desk and a cross there. The kept
  # places the same way, with their letters.
  def guides
    @marks.each do |name, t|
      next if t.nil?
      a = @solids.spot(t[0] * 1000.0, t[1] * 1000.0, t[2] * 1000.0)
      b = @solids.spot(t[0] * 1000.0, t[1] * 1000.0, 0.0)
      @gfx.draw_line(a[0], a[1], b[0], b[1], 0xFF)
      @gfx.draw_text(a[0] - 3, a[1] - 9, name, 0xFF)
    end
    x, y, z = @solids.tool
    color = @live ? GUIDE : IDLE_GUIDE
    lines = @solids.spot(x, y, z) + @solids.spot(x, y, 0.0)
    lines += @solids.spot(x - 25, y, 0.0) + @solids.spot(x + 25, y, 0.0)
    lines += @solids.spot(x, y - 25, 0.0) + @solids.spot(x, y + 25, 0.0)
    @gfx.draw_lines(lines, color)
  end

  # ------------------------------------------------------------ the shapes

  def corner(forward, left) = @solids.spot(forward, left, 0.0)

  # As draw_lines3d takes them: x right, y up, z away, 0.1 mm.
  def grid
    g = []
    v = NEAR
    while v <= FAR
      g += [-10 * SIDE, 0, 10 * v, 10 * SIDE, 0, 10 * v]
      v += STEP
    end
    v = -SIDE
    while v <= SIDE
      g += [10 * v, 0, 10 * NEAR, 10 * v, 0, 10 * FAR]
      v += STEP
    end
    g
  end
end

# The angles between two readings: the way to the newest one takes as long as
# the one before was ago.
class ArmGlide
  SHORT = 60
  LONG = 250

  attr_reader :now

  def initialize
    @from = @to = @now = nil
    @at = 0
    @span = SHORT
  end

  # values: six angles and the gripper.
  def take(values, ms)
    span = ms - @at
    @span = span < SHORT ? SHORT : (span > LONG ? LONG : span)
    @at = ms
    @from = @now || values
    @to = values
  end

  # Goes on to where it is at ms; false when it already was there.
  def go(ms)
    return false if @to.nil? || @now.equal?(@to)
    if @now.nil?
      @now = @to
      return true
    end
    k = (ms - @at) / @span.to_f
    if k >= 1.0 || @from == @to
      @now = @to
      return @from != @to
    end
    v = []
    i = 0
    while i < @to.size
      v << @from[i] + (@to[i] - @from[i]) * k
      i += 1
    end
    @now = v
    true
  end
end
