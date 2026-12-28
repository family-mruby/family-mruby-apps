# The arm's faces worked out here, not by the firmware's fill_meshes: the same
# steps in the same whole numbers, so the same triangles in the same order
# and the same colors come out (doc/tools/test_faces.rb compares them). It is
# there to show what the ways to run it cost: face_data.rb reads this file,
# shown.rb and triangles.rb twice, once so that the marked methods (# @native)
# become machine code, and once so that they stay Ruby.
#
# The arrays are ArmFaceData's (face_data.rb): numbers in rows, since a marked
# method takes nothing else. Units as in the firmware: 0.1 mm, 16ths of that
# for what is seen from the eye, 1024 a turn, 16384 for 1.0 in a direction.
#
# Two things the firmware does are not here, since nothing of the arm needs them:
# a face that reaches behind the eye or more than BAND dots out of the picture is
# not cut but left out.
class ArmFaces
  NEAR = 1600          # as the camera's near: 100, in 16ths

  # @rbs @sine: Array[int32]
  # @rbs @eye: Array[int32]
  # @rbs @light: Array[int32]
  # @rbs @places: Array[int32]
  # @rbs @r: Array[int32]
  # @rbs @view: Array[int32]
  # @rbs @first_point: Array[int32]
  # @rbs @points: Array[int32]
  # @rbs @x: Array[int32]
  # @rbs @y: Array[int32]
  # @rbs @z: Array[int32]

  attr_reader :sent

  # grain: how many faces are put in order between two looks at the clock.
  def initialize(data, grain)
    @grain = grain
    @tri = Array.new(6 * BATCH, 0)
    @tint = Array.new(BATCH, 0)
    take(data)
  end

  def take(data)
    @parts = data.parts
    data.arrays.each { |name, a| instance_variable_set(name, a) }
    start
  end

  # Whether the marked methods are machine code: true, false, or nil when only
  # some files' are. As machine code a method without a value (void) gives nil.
  def machine?
    l = [placed_as_ruby, shown_as_ruby, drawn_as_ruby]
    return true if l == [nil, nil, nil]
    l == [1, 1, 1] ? false : nil
  end

  # @native
  #: () -> void
  def placed_as_ruby
    1
  end

  # From the beginning, for what is in the arrays now.
  def start
    @stage = 0
    @part = 0
    @n = @i = @at = @given = @sent = 0
    @gap = 1
  end

  # Works on until all is drawn (true) or limit (board_millis) is reached. It
  # looks at the clock after each part of the arm, each grain and each batch.
  def step(gfx, limit)
    begin
      case @stage
      when 0
        aim
        @stage = 1
      when 1
        turn(@part)
        see(@part)
        choose(@part)
        @part += 1
        if @part == @parts
          begin_sort
          @stage = 2
        end
      when 2 then @stage = 3 if sort(@grain)
      else
        k = batch
        return true if k == 0
        gfx.fill_triangles(@tri, @tint)
        @sent += k
      end
    end while limit.nil? || Machine.board_millis < limit
    false
  end

  # ------------------------------------------------------- where the parts are

  # @native
  #: (int32) -> int32
  def sin(a)
    b = a & 1023
    if b < 256
      @sine[b]
    elsif b < 512
      @sine[512 - b]
    elsif b < 768
      -@sine[b - 512]
    else
      -@sine[1024 - b]
    end
  end

  # Nine numbers from r[to]: a turn by roll, then pitch, then yaw.
  # @native
  #: (int32, int32, int32, int32) -> void
  def rotation(yaw, pitch, roll, to)
    sy = sin(yaw)
    cy = sin(yaw + 256)
    sp = sin(pitch)
    cp = sin(pitch + 256)
    sr = sin(roll)
    cr = sin(roll + 256)
    c = (-sp * sr) >> 14
    d = (-sp * cr) >> 14
    @r[to] = (cy * cr + sy * c) >> 14
    @r[to + 1] = (cy * -sr + sy * d) >> 14
    @r[to + 2] = (sy * cp) >> 14
    @r[to + 3] = (cp * sr) >> 14
    @r[to + 4] = (cp * cr) >> 14
    @r[to + 5] = sp
    @r[to + 6] = (-sy * cr + cy * c) >> 14
    @r[to + 7] = (sy * sr + cy * d) >> 14
    @r[to + 8] = (cy * cp) >> 14
  end

  # eye: its place, yaw, pitch and roll, focal length, middle and size of the
  # picture.
  # @native
  #: () -> void
  def aim
    rotation(@eye[3], @eye[4], @eye[5], 0)
  end

  # view, 18 numbers: how a point of the part is seen (nine and three), where
  # the eye is for the part, where the light comes from for it.
  # @native
  #: (int32) -> void
  def turn(part)
    p = 6 * part
    rotation(@places[p + 3], @places[p + 4], @places[p + 5], 9)
    dx = @places[p] - @eye[0]
    dy = @places[p + 1] - @eye[1]
    dz = @places[p + 2] - @eye[2]
    i = 0
    while i < 3
      a = @r[i]
      b = @r[3 + i]
      c = @r[6 + i]
      @view[3 * i] = (a * @r[9] + b * @r[12] + c * @r[15]) >> 14
      @view[3 * i + 1] = (a * @r[10] + b * @r[13] + c * @r[16]) >> 14
      @view[3 * i + 2] = (a * @r[11] + b * @r[14] + c * @r[17]) >> 14
      @view[9 + i] = (dx * a + dy * b + dz * c) >> 10
      a = @r[9 + i]
      b = @r[12 + i]
      c = @r[15 + i]
      # toward 0, as C divides
      s = -(dx * a + dy * b + dz * c) #: int64
      @view[12 + i] = s < 0 ? -(-s / 1024) : s / 1024
      s = @light[0] * a + @light[1] * b + @light[2] * c
      @view[15 + i] = s < 0 ? -(-s / @light[3]) : s / @light[3]
      i += 1
    end
  end

  # The part's points in the picture, and how deep they are.
  # @native
  #: (int32) -> void
  def see(part)
    a = @view[0]
    b = @view[1]
    c = @view[2]
    d = @view[3]
    e = @view[4]
    f = @view[5]
    g = @view[6]
    h = @view[7]
    k = @view[8]
    tx = @view[9]
    ty = @view[10]
    tz = @view[11]
    focal = @eye[6]
    cx = @eye[7]
    cy = @eye[8]
    i = @first_point[part]
    last = @first_point[part + 1]
    while i < last
      px = @points[3 * i]
      py = @points[3 * i + 1]
      pz = @points[3 * i + 2]
      z = ((px * g + py * h + pz * k) >> 10) + tz
      @z[i] = z
      if z >= NEAR
        x = ((px * a + py * b + pz * c) >> 10) + tx
        y = ((px * d + py * e + pz * f) >> 10) + ty
        @x[i] = x < 0 ? cx - -x * focal / z : cx + x * focal / z
        @y[i] = y < 0 ? cy + -y * focal / z : cy - y * focal / z
      end
      i += 1
    end
  end
end
