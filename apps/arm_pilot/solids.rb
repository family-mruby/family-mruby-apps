# Where the parts of the arm and of its gripper are for six joint angles, and
# where the eye is that looks at them. No drawing and no network in here
# (picture.rb draws, shapes.rb has the parts' shapes; doc/tools/test_solids.rb
# runs this on the PC).
#
# Millimetres; x is forward, y left, z up, the arm's base stands on z = 0. The
# joints' places are those of asterism examples/arm/lib/kinematics.rb.
class ArmSolids
  DEG = 0.017453292519943295
  TURN = 162.97466172610083 # 1024 / 2 pi
  JOINTS = 6
  GRIPPER = 7          # the frame after the base's (0) and the links' (1 to 6)

  # A joint in the link before it: its place, then its axes x, y, z.
  PLACES = [
    0.0, 0.0, 157.56, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0,
    0.0, 0.0, -1.0, 0.0, 0.0, -1.0, 1.0, 0.0, 0.0, 0.0, -1.0, 0.0,
    -110.4, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0,
    -96.0, 0.0, 64.62, 0.0, -1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0,
    0.0, -73.18, 0.0, 0.0, 0.0, 1.0, -1.0, 0.0, 0.0, 0.0, -1.0, 0.0,
    0.0, 45.6, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, -1.0, 0.0, 1.0, 0.0
  ]
  # The gripper on the flange: 34 mm out, turned about x by 1.579.
  GRIP_OUT = 34.0
  GRIP_C = -0.008203581187197832
  GRIP_S = 0.9999663500616933
  TOOL = [-0.6, 71.0, -8.2]     # between the fingertips, in the gripper
  CLOSED = -0.7        # rad, how the fingers' links stand at 0
  OPENING = 0.85       # and how much farther at 100
  # The parts that move in the gripper: which way they turn with it, and the
  # pin they turn on. Two links on each side; then the fingers, which hang on
  # the end of a link and stay parallel.
  PINS = [1, -12.0, 5.0, 1, -5.0, 27.0, -1, 12.0, 5.0, -1, 5.0, 27.0]
  LINK_X = -27.0       # from a link's pin to its other end, left; at right
  LINK_Y = 16.0        # x is the other way

  EYE = 1100.0         # mm from the middle of the picture
  MIDDLE = [80.0, 0.0, 140.0]
  SEEN = 500.0         # mm that fill the smaller side of the picture

  attr_reader :places, :focal, :yaw, :pitch

  # places: each part of the arm as FmrbGfx#fill_meshes takes it, [mesh, x, y, z
  # (0.1 mm), yaw, pitch, roll (1024 a turn)]: the base, the six links, the
  # palm, the four links of the gripper, the two fingers. The meshes are the
  # caller's to put in; pose writes the numbers.
  def initialize
    @f = Array.new(12 * (GRIPPER + 1), 0.0)
    @f[3] = @f[7] = @f[11] = 1.0
    @places = Array.new(14) { [nil, 0, 0, 0, 0, 0, 0] }
    @eye = Array.new(12, 0.0)
    view(100, 100)
    look(0.0, 0.0)
  end

  # The size of the picture.
  def view(w, h)
    @w = w
    @tall = h
    @focal = (w < h ? w : h) * EYE / SEEN
  end

  # Turns the eye round the middle: yaw + looks to the right, pitch + up
  # (radians).
  def look(yaw, pitch)
    @yaw = yaw
    @pitch = pitch
    cy = Math.cos(yaw)
    sy = Math.sin(yaw)
    cp = Math.cos(pitch)
    sp = Math.sin(pitch)
    # what is right, up and away on the screen, then where the origin is
    e = [-sy, -cy, 0.0, -cy * sp, sy * sp, cp, cy * cp, -sy * cp, sp]
    i = 0
    while i < 3
      a = e[3 * i]
      b = e[3 * i + 1]
      c = e[3 * i + 2]
      @eye[3 * i] = a
      @eye[3 * i + 1] = b
      @eye[3 * i + 2] = c
      @eye[9 + i] = -(a * MIDDLE[0] + b * MIDDLE[1] + c * MIDDLE[2])
      i += 1
    end
    @eye[11] += EYE
  end

  # The six angles in degrees, the gripper 0 (closed) to 100.
  def pose(angles, grip)
    i = 0
    while i < JOINTS
      a = angles[i] * DEG
      joint(12 * i, Math.cos(a), Math.sin(a))
      i += 1
    end
    grip_frame
    i = 1
    while i <= GRIPPER
      k = 12 * i
      stand(@places[i], k, @f[k], @f[k + 1], @f[k + 2], 1.0, 0.0)
      i += 1
    end
    fingers(CLOSED + OPENING * grip / 100.0)
  end

  # The frame after the one at p, turned about its own z: x and y mix.
  def joint(p, c, s)
    f = @f
    t = PLACES
    tx = t[p]
    ty = t[p + 1]
    tz = t[p + 2]
    xa = t[p + 3]
    xb = t[p + 4]
    xd = t[p + 5]
    ya = t[p + 6]
    yb = t[p + 7]
    yd = t[p + 8]
    za = t[p + 9]
    zb = t[p + 10]
    zd = t[p + 11]
    last = p + 3
    while p < last
      a = f[p + 3]
      b = f[p + 6]
      d = f[p + 9]
      x = a * xa + b * xb + d * xd
      y = a * ya + b * yb + d * yd
      f[p + 12] = f[p] + a * tx + b * ty + d * tz
      f[p + 15] = x * c + y * s
      f[p + 18] = y * c - x * s
      f[p + 21] = a * za + b * zb + d * zd
      p += 1
    end
  end

  def grip_frame
    f = @f
    k = 72
    while k < 75
      y = f[k + 6]
      z = f[k + 9]
      f[k + 12] = f[k] + z * GRIP_OUT
      f[k + 15] = f[k + 3]
      f[k + 18] = y * GRIP_C + z * GRIP_S
      f[k + 21] = z * GRIP_C - y * GRIP_S
      k += 1
    end
  end

  def fingers(angle)
    c = Math.cos(angle)
    s = Math.sin(angle)
    k = 12 * GRIPPER
    i = 0
    while i < 4
      way = PINS[3 * i]
      p = point(GRIPPER, PINS[3 * i + 1], PINS[3 * i + 2], 0.0)
      stand(@places[8 + i], k, p[0], p[1], p[2], c, s * way)
      i += 1
    end
    palm = @places[GRIPPER]
    i = 0
    while i < 2
      way = i == 0 ? 1 : -1
      # the other end of the link on this side's first pin
      x = (LINK_X * c - LINK_Y * s) * way
      y = LINK_X * s + LINK_Y * c
      p = point(GRIPPER, PINS[6 * i + 1] + x, PINS[6 * i + 2] + y, 0.0)
      put(@places[12 + i], p[0], p[1], p[2], palm[4], palm[5], palm[6])
      i += 1
    end
  end

  # A place of a frame's part, turned about the frame's z by the angle whose
  # cos and sin are c and s.
  def stand(place, k, x, y, z, c, s)
    f = @f
    ax = f[k + 3] * c + f[k + 6] * s
    ay = f[k + 4] * c + f[k + 7] * s
    up = f[k + 5] * c + f[k + 8] * s
    if up > 0.99999 || up < -0.99999
      yaw = 0.0
      roll = Math.atan2(f[k + 10], f[k + 7] * c - f[k + 4] * s)
      pitch = up > 0.0 ? 1.5707963 : -1.5707963
    else
      yaw = Math.atan2(-ay, ax)
      roll = Math.atan2(f[k + 5] * s - f[k + 8] * c, f[k + 11])
      pitch = Math.atan2(up, Math.sqrt(ax * ax + ay * ay))
    end
    put(place, x, y, z, (yaw * TURN).round, (pitch * TURN).round, (roll * TURN).round)
  end

  def put(place, x, y, z, yaw, pitch, roll)
    place[1] = (y * -10).round
    place[2] = (z * 10).round
    place[3] = (x * 10).round
    place[4] = yaw
    place[5] = pitch
    place[6] = roll
  end

  # A point of a frame, in the world.
  def point(frame, x, y, z)
    k = 12 * frame
    f = @f
    [f[k] + f[k + 3] * x + f[k + 6] * y + f[k + 9] * z,
     f[k + 1] + f[k + 4] * x + f[k + 7] * y + f[k + 10] * z,
     f[k + 2] + f[k + 5] * x + f[k + 8] * y + f[k + 11] * z]
  end

  def tool = point(GRIPPER, TOOL[0], TOOL[1], TOOL[2])

  # Where a point of the world is in the picture.
  def spot(x, y, z)
    e = @eye
    k = @focal / (e[6] * x + e[7] * y + e[8] * z + e[11])
    [(@w / 2 + (e[0] * x + e[1] * y + e[2] * z + e[9]) * k).round,
     (@tall / 2 - (e[3] * x + e[4] * y + e[5] * z + e[10]) * k).round]
  end

  # A thing on the desk as the arm's motion tells it (metres), as in places.
  def self.thing_place(t)
    p = t["pos"]
    w, x, y, z = t["quat"] || [1.0, 0.0, 0.0, 0.0]
    ax = 1.0 - 2 * (y * y + z * z)
    ay = 2.0 * (x * y + w * z)
    up = 2.0 * (x * z - w * y)
    if up > 0.99999 || up < -0.99999
      yaw = 0.0
      roll = Math.atan2(2.0 * (y * z - w * x), 1.0 - 2 * (x * x + z * z))
    else
      yaw = Math.atan2(-ay, ax)
      roll = Math.atan2(-2.0 * (y * z + w * x), 1.0 - 2 * (x * x + y * y))
    end
    pitch = Math.atan2(up, Math.sqrt(ax * ax + ay * ay))
    [nil, (p[1] * -10000).round, (p[2] * 10000).round, (p[0] * 10000).round,
     (yaw * TURN).round, (pitch * TURN).round, (roll * TURN).round]
  end
end
