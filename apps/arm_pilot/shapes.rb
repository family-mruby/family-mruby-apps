# The shapes of the arm's parts, of its gripper and of the things on the desk,
# each a FmrbGfx::Mesh. The arm is a myCobot 280: round tubes, about as thick
# as each other, joined end to end and bent through a right angle at the
# joints. No drawing in here (picture.rb) and no angles (solids.rb).
#
# Given in millimetres along the axes of the part's own frame (solids.rb): x
# forward, y left and z up when nothing is turned. mesh makes the firmware's x
# right, y up, z away and 0.1 mm of them.
#
# A piece is [points, lines, faces]: three numbers a point, two points a line,
# and a face's points counter-clockwise from outside. The faces of the whole
# arm are put in order one by one, by the middle of their depth, so none of
# them is long, and an end that goes on in the next tube is left open.
module ArmShapes
  # The corners of eight flat sides round a tube.
  COS8 = [0.9238795, 0.3826834, -0.3826834, -0.9238795, -0.9238795, -0.3826834, 0.3826834, 0.9238795]
  SIN8 = [0.3826834, 0.9238795, 0.9238795, 0.3826834, -0.3826834, -0.9238795, -0.9238795, -0.3826834]
  ROUND = 1.04         # eight sides then look as wide as the round tube
  BEND = 18.3          # mm of a corner that go into its bend (a radius of 25),
  MIDWAY = 6.7         # and how far the bend's middle stays inside of it
  FIRST = 1            # which ends of a tube are closed
  LAST = 2

  # What a shape becomes: FmrbGfx::Mesh, or what is made the same way
  # (face_data.rb).
  def self.kind=(kind)
    @kind = kind
  end

  # The base, the six links, the palm, the gripper's four links, its two
  # fingers: the order of ArmSolids#places. The numbers were measured on the
  # maker's model of the arm.
  def self.arm(shell, dark)
    x = [1.0, 0.0, 0.0]
    y = [0.0, 1.0, 0.0]
    left = [-0.8603, 0.5098] # a gripper's link at 0, from pin to pin
    right = [0.8603, 0.5098]
    [
      mesh(shell, wall(outline(55.0, 75.0, 0), 0.0, 5.0), wall(outline(50.0, 60.0, 14.0), 5.0, 107.0)),
      mesh(shell, tube([0.0, 0.0, -64.0, 0.0, 0.0, 0.0, 0.0, -34.0, 0.0], 23.5, x, 0)),
      mesh(shell, tube([0.0, 0.0, 33.0, 0.0, 0.0, 62.0, -110.4, 0.0, 62.0, -110.4, 0.0, 30.0], 23.0, y, LAST)),
      mesh(shell, tube([0.0, 0.0, 30.0, 0.0, 0.0, -3.0, -96.0, 0.0, -3.0, -96.0, 0.0, 30.0], 20.0, y, 0)),
      mesh(shell, tube([0.0, 0.0, -34.0, 0.0, 0.0, 0.0, 0.0, -35.0, 0.0], 19.0, x, 0)),
      # this one is straight, and the one before ends in its side
      mesh(shell, tube([0.0, 0.0, -38.0, 0.0, 0.0, -12.0], 19.0, x, 0), tube([0.0, -21.6, 0.0, 0.0, 34.0, 0.0], 19.0, x, FIRST)),
      mesh(shell, tube([0.0, 0.0, -12.0, 0.0, 0.0, 2.0], 19.0, x, LAST)),
      mesh(shell, wall([29.0, -32.0, 29.0, 14.0, 17.0, 30.0, -17.0, 30.0, -29.0, 14.0, -29.0, -32.0], -13.0, 16.0),
           wall(outline(29.0, 12.5, 0), 16.0, 38.0)),
      # what of the links is inside the palm is left out
      mesh(dark, bar(left, 20.0, 5.0, -3.0, 2.0)), mesh(dark, bar(left, 10.0, 4.5, -16.0, 0.0)),
      mesh(dark, bar(right, 20.0, 5.0, -3.0, 2.0)), mesh(dark, bar(right, 10.0, 4.5, -16.0, 0.0)),
      mesh(shell, wall([-4.0, -4.0, 4.0, -4.0, 14.0, 28.0, 5.0, 28.0], -13.0, -3.0),
           wall([6.0, 28.0, 19.0, 28.0, 19.0, 53.0, 6.0, 53.0], -19.0, 2.0)),
      mesh(shell, wall([-4.0, -4.0, 4.0, -4.0, -5.0, 28.0, -14.0, 28.0], -13.0, -3.0),
           wall([-19.0, 28.0, -6.0, 28.0, -6.0, 53.0, -19.0, 53.0], -19.0, 2.0))
    ]
  end

  # A thing on the desk: its shape's name and its size (metres).
  def self.thing(shape, size, color)
    x = size[0] * 500.0
    y = size[1] * 500.0
    z = size[2] * 500.0
    case shape
    when "cylinder"
      rim = []
      8.times { |i| rim << COS8[i] * x << SIN8[i] * x }
      mesh(color, wall(rim, -z, z))
    when "sphere" then mesh(color, ball(x))
    else mesh(color, wall(outline(x, y, 0), -z, z))
    end
  end

  def self.mesh(color, one, more = nil)
    points, lines, faces = one
    if more
      k = points.size / 3
      points += more[0]
      more[1].each { |v| lines << v + k }
      more[2].each { |face| faces << face.map { |v| v + k } }
    end
    out = []
    i = 0
    n = points.size
    while i < n
      out << points[i + 1] * -10 << points[i + 2] * 10 << points[i] * 10
      i += 3
    end
    (@kind || FmrbGfx::Mesh).new(out, lines, color, faces: faces)
  end

  # A tube along the line of points (three numbers each) that lie in a plane.
  # side: the direction across that plane. closed: FIRST, LAST, both or 0.
  def self.tube(line, r, side, closed)
    line = bend(line)
    n = line.size / 3
    points = []
    lines = []
    faces = []
    r *= ROUND
    sx, sy, sz = side
    k = 0 # the ring's first point
    i = 0
    while i < n
      b = i < n - 1 ? along(line, i) : along(line, i - 1)
      a = i > 0 ? along(line, i - 1) : b
      # across the middle of the two directions, in the plane; longer where
      # the tube turns
      d = [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
      k2 = 2.0 * r / (d[0] * d[0] + d[1] * d[1] + d[2] * d[2])
      ux = (d[1] * sz - d[2] * sy) * k2
      uy = (d[2] * sx - d[0] * sz) * k2
      uz = (d[0] * sy - d[1] * sx) * k2
      x = line[3 * i]
      y = line[3 * i + 1]
      z = line[3 * i + 2]
      ring = i == 0 || i == n - 1 || i % 3 == 2 # the ends, and across each bend
      j = 0
      while j < 8
        c = COS8[j]
        t = SIN8[j] * r
        points << x + ux * c + sx * t << y + uy * c + sy * t << z + uz * c + sz * t
        e = k + j
        m = j == 7 ? k : e + 1
        lines << e << m if ring
        if i > 0
          faces << [e - 8, e, m, m - 8]
          lines << e - 8 << e # all eight: the outline is among those that show
        end
        j += 1
      end
      k += 8
      i += 1
    end
    k -= 8
    faces << [0, 1, 2, 3, 4, 5, 6, 7] if closed & FIRST != 0
    faces << [k + 7, k + 6, k + 5, k + 4, k + 3, k + 2, k + 1, k] if closed & LAST != 0
    [points, lines, faces]
  end

  # The line with its corners rounded: three points instead of each.
  def self.bend(line)
    n = line.size / 3
    out = line[0, 3]
    i = 1
    while i < n - 1
      a = along(line, i - 1)
      b = along(line, i)
      [[-BEND, 0.0], [-MIDWAY, MIDWAY], [0.0, BEND]].each do |back, on|
        j = 0
        while j < 3
          out << line[3 * i + j] + a[j] * back + b[j] * on
          j += 1
        end
      end
      i += 1
    end
    out + line[-3, 3]
  end

  # One long, from point i of the line to the next.
  def self.along(line, i)
    x = line[3 * i + 3] - line[3 * i]
    y = line[3 * i + 4] - line[3 * i + 1]
    z = line[3 * i + 5] - line[3 * i + 2]
    l = Math.sqrt(x * x + y * y + z * z)
    [x / l, y / l, z / l]
  end

  # Upright from low to high over an outline (two numbers a point,
  # counter-clockwise seen from above), closed below and above.
  def self.wall(outline, low, high)
    points = []
    lines = []
    faces = []
    n = outline.size / 2
    bottom = []
    top = []
    i = 0
    while i < n
      a = outline[2 * i]
      b = outline[2 * i + 1]
      points << a << b << low << a << b << high
      p = 2 * i
      q = 2 * ((i + 1) % n)
      faces << [p, q, q + 1, p + 1]
      lines << p << q << p + 1 << q + 1 << p << p + 1
      bottom.unshift(p)
      top << p + 1
      i += 1
    end
    faces << bottom << top
    [points, lines, faces]
  end

  # From -x to x and -y to y, the corners cut off by c.
  def self.outline(x, y, c)
    return [x, -y, x, y, -x, y, -x, -y] if c == 0
    [x, c - y, x, y - c, x - c, y, c - x, y, -x, y - c, -x, c - y, c - x, -y, x - c, -y]
  end

  # A link of the gripper: flat, along way, from start mm after its pin at 0
  # to its other pin, w to each side.
  def self.bar(way, start, w, low, high)
    a = way[0]
    b = way[1]
    l = 31.4 + w
    wall([a * start + b * w, b * start - a * w, a * l + b * w, b * l - a * w,
          a * l - b * w, b * l + a * w, a * start - b * w, b * start + a * w], low, high)
  end

  def self.ball(r)
    points = [0, 0, -r]
    lines = []
    faces = []
    3.times do |i|
      z = (i - 1) * 0.7071068 * r
      w = i == 1 ? r : r * 0.7071068
      8.times do |j|
        points << COS8[j] * w << SIN8[j] * w << z
        a = 1 + 8 * i + j
        b = 1 + 8 * i + (j + 1) % 8
        lines << a << b
        faces << (i == 0 ? [0, b, a] : [a - 8, b - 8, b, a])
        faces << [a, b, 25] if i == 2
      end
    end
    points << 0 << 0 << r
    [points, lines, faces]
  end
end
