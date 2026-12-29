# The arm as a 3D picture: lines (the firmware's draw_mesh and draw_lines3d) or
# filled faces (its fill_meshes), and between two readings of its angles the
# way from one to the other. Knows nothing of the arm's calls.
#
# It is drawn into an image of its own that is laid over the window at the
# place of the picture: what goes past its edge is cut there. There are two of
# them, one shown while the next picture is drawn into the other: the screen
# may be put together at any time, and one image showed it half drawn. place
# makes them, close gives them back.
#
# There are three ways to work the faces out, to be compared: the firmware's C
# (:c, the usual one), and faces.rb as machine code (:aot) or as Ruby (:ruby),
# which send what comes out with fill_triangles. Those two are read when they
# are first asked for. The picture they make is the same, dot for dot.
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
  WAYS = { c: "C", aot: "PicoAOT", ruby: "Ruby" }
  GRAIN = { aot: 64, ruby: 16 } # faces put in order at a time (ArmFaces)

  attr_reader :solids, :way, :meter
  attr_accessor :loading # the way that is about to be read, or nil
  attr_writer :big     # the font of the screen is the one of 16 dots

  def initialize(gfx)
    @gfx = gfx
    @solids = ArmSolids.new
    @cam = FmrbGfx::Camera3D.new(near: 100)
    @arm = @solids.places
    ArmShapes.arm(SHELL, DARK).each_with_index { |m, i| @arm[i][0] = m }
    @parts = @arm # and the things
    @things = []
    @grid3 = grid
    @way = :c
    @faces = nil       # the ArmFaces in use; nil: fill_meshes
    @ways = {}         # those there are
    @meter = ArmMeter.new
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
    @x = x
    @y = y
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

  # ------------------------------------------------------------ the ways

  def ready?(way) = way == :c || !@ways[way].nil?

  # Reads what the way needs, some tenths of a second. false: there is no
  # machine code to be had, so what was read is the way :ruby.
  def read_way(dir, way)
    if @data.nil?
      require "#{dir}/face_data"
      as_shapes do
        # what making them leaves is much for the room there is
        GC.start
        arm = ArmShapes.arm(SHELL, DARK)
        GC.start
        @data = ArmFaceData.new(arm, thing_shapes)
      end
    end
    work_rows(false)
    faces = ArmFaceData.read_faces(dir, way)
    work_rows(true)
    faces = faces.new(@data, GRAIN[way])
    made = faces.machine?
    @ways[made ? :aot : :ruby] = faces unless made.nil?
    made == (way == :aot)
  end

  def way=(way)
    @way = way
    @faces = @ways[way]
    @meter.reset
  end

  def work_rows(there)
    @data.work_rows(there)
    @ways.each_value { |f| f.take(@data) }
  end

  # The things on the desk for the ways that have shapes of their own.
  def give_things
    as_shapes { @data.put_things(thing_shapes) }
    @ways.each_value { |f| f.take(@data) }
  end

  def thing_shapes = @things.map { |t, color| ArmShapes.thing(t["shape"], t["size"], color) }

  # shapes.rb makes ArmShapes of its shapes meanwhile.
  def as_shapes
    ArmShapes.kind = ArmShape
    yield
  ensure
    ArmShapes.kind = nil
  end

  # The button in the corner with the way's name and its numbers: whether
  # (x, y) of the window is on it.
  def button?(x, y)
    @fill && @button && x >= @x && x < @x + @button[0] && y >= @y && y < @y + @button[1]
  end

  # Whether it shows something older than the numbers there are, or there are
  # none yet.
  def old_numbers? = @fill && (@told != numbers || @meter.text == ArmMeter::NONE)

  def numbers = @loading ? [WAYS[@loading], "loading"] : [WAYS[@way], @meter.text]

  def draw_numbers
    @told = numbers
    name, text = @told
    line = @big ? 16 : 8 * @gfx.current_text_size
    w = [@gfx.text_width(name), @gfx.text_width(text)].max + 5
    @button = [w, 2 * line + 5]
    @gfx.fill_rect(0, 0, w, @button[1], BACK)
    @gfx.draw_rect(0, 0, w, @button[1], GRID)
    @gfx.draw_text(3, 3, name, 0xFF)
    @gfx.draw_text(3, 3 + line, text, 0xFF)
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
    @things = []
    list.each do |t|
      next if t["pos"].nil? || t["size"].nil?
      place = ArmSolids.thing_place(t)
      color = THING_COLORS[(parts.size - @arm.size) % THING_COLORS.size]
      place[0] = ArmShapes.thing(t["shape"], t["size"], color)
      parts << place
      @things << [t, color]
    end
    @parts = parts
    give_things if @data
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
  # presented before that. The faces are one piece when the firmware works them
  # out.
  def start(fill, marks, live)
    @fill = fill
    @marks = marks
    @live = live
    @done = 0
    @count = @known ? (fill ? 1 : @parts.size) + 1 : 0 # the last: the guides
    if fill && @faces
      @data.look(@cam, @w, @h, @light)
      @data.put_places(@parts)
      @faces.start
    end
    @images[@next].set_target
    backdrop
    @images[@next].reset_target
  end

  # Goes on until all is drawn or limit (Machine.board_millis) is reached.
  # Without a limit it is wanted at once: the firmware does it, whatever the way.
  def step(limit)
    @images[@next].set_target
    while @done < @count && (limit.nil? || Machine.board_millis < limit)
      if @done == @count - 1
        guides
        draw_numbers if @fill
      elsif !@fill
        wire
      elsif @faces && limit
        next unless @faces.step(@gfx, limit)
      else
        faces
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

# How long a picture takes and how many come in a second, over TELL_MS each.
# The time is all this app works for one, from the angles to the call that
# shows it: where the parts are, the backdrop, the faces, the guides, the
# commands to draw them. Not in it: what the app does between two pieces of a
# picture, and what the drawing side needs later on. The number a second is that
# of the pictures shown, whatever held them up.
class ArmMeter
  TELL_MS = 700
  NONE = "- ms"
  STILL_MS = 300       # nothing to draw for so long: the time is not counted

  attr_reader :text

  def initialize
    reset
  end

  def reset
    @text = NONE
    @work = 0
    rest
  end

  def rest
    @us = @n = 0
    @since = nil
  end

  # us more for the picture that is made.
  def add(us)
    @work += us
  end

  # It is shown now (board_millis).
  def shown(ms)
    @last = ms
    if @since.nil?
      # nothing to count from
      @since = ms
      @text = took(@work) if @text == NONE
    else
      @us += @work
      @n += 1
      if ms - @since >= TELL_MS
        @text = format("%s %.1ffps", took(@us / @n), @n * 1000.0 / (ms - @since))
        @us = @n = 0
        @since = ms
      end
    end
    @work = 0
  end

  # There was nothing to draw.
  def idle(ms)
    rest if @since && ms - @last > STILL_MS
  end

  def took(us) = us < 100_000 ? format("%.1fms", us / 1000.0) : "#{(us / 1000.0).round}ms"
end

# The angles between two readings: the way to the newest one takes as long as
# the one before was ago. Readings may come more often than pictures: each one
# goes on from where the way before had got to by then, not from what the last
# picture showed, or the picture would fall behind the more, the more of them
# come, and creep on after the arm rests.
class ArmGlide
  LONG = 250
  QUICK = 40           # at most, when it is to be seen soon: the hand is steered

  attr_reader :now

  def initialize
    @from = @to = @now = @told = nil
    @at = 0
    @span = 1
  end

  # values: six angles and the gripper.
  def take(values, ms, quick = false)
    walk(ms)
    span = ms - @at
    most = quick ? QUICK : LONG
    @span = span < 1 ? 1 : (span > most ? most : span)
    @at = ms
    @from = @now || values
    @to = values
  end

  # Goes on to where it is at ms; false when the last call told the same.
  def go(ms)
    walk(ms)
    return false if @now == @told
    @told = @now
    true
  end

  private

  def walk(ms)
    return if @to.nil? || @now.equal?(@to)
    k = (ms - @at) / @span.to_f
    if @now.nil? || k >= 1.0 || @from == @to
      @now = @to
      return
    end
    return if k <= 0.0
    v = []
    i = 0
    while i < @to.size
      v << @from[i] + (@to[i] - @from[i]) * k
      i += 1
    end
    @now = v
  end
end
