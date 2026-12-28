# The arm's faces worked out here, not by the firmware's fill_meshes: the same
# steps in the same whole numbers, so the same triangles in the same order
# and the same colors come out (doc/tools/test_faces.rb compares them). It is
# there to show what the ways to run it cost: painters.rb reads this file
# twice, once so that the marked methods (# @native) become machine code, and
# once so that they stay Ruby.
#
# The arrays are ArmFaceData's (face_data.rb): numbers in rows, since a marked
# method takes nothing else. Units as in the firmware: 0.1 mm, 16ths of that
# for what is seen from the eye, 1024 a turn, 16384 for 1.0 in a direction.
#
# Two things the firmware does are not here, since nothing of the arm needs them:
# a face that reaches behind the eye or more than BAND dots out of the picture is
# not cut but left out.
class ArmFaces
  # Triangles handed over at a time: what one drawing command holds.
  BATCH = 10
  BAND = 512
  NEAR = 1600          # as the camera's near: 100, in 16ths

  # @rbs @sine: Array[int32]
  # @rbs @eye: Array[int32]
  # @rbs @light: Array[int32]
  # @rbs @places: Array[int32]
  # @rbs @r: Array[int32]
  # @rbs @view: Array[int32]
  # @rbs @first_point: Array[int32]
  # @rbs @first_face: Array[int32]
  # @rbs @first_corner: Array[int32]
  # @rbs @tone: Array[int32]
  # @rbs @points: Array[int32]
  # @rbs @planes: Array[int32]
  # @rbs @corners: Array[int32]
  # @rbs @x: Array[int32]
  # @rbs @y: Array[int32]
  # @rbs @z: Array[int32]
  # @rbs @depth: Array[int32]
  # @rbs @color: Array[int32]
  # @rbs @order: Array[int32]
  # @rbs @tri: Array[int32]
  # @rbs @tint: Array[int32]
  # @rbs @n: int32
  # @rbs @gap: int32
  # @rbs @i: int32
  # @rbs @at: int32
  # @rbs @given: int32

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

  # Whether the marked methods are machine code: that gives nil here.
  # @native
  #: () -> void
  def as_ruby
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

  # ------------------------------------------------------- which faces show

  # Puts the part's faces that look at the eye behind the others in order,
  # with their depth and their color.
  # @native
  #: (int32) -> void
  def choose(part)
    ex = @view[12]
    ey = @view[13]
    ez = @view[14]
    f = @first_face[part]
    last = @first_face[part + 1]
    while f < last
      p = 4 * f
      if @planes[p] * ex + @planes[p + 1] * ey + @planes[p + 2] * ez > @planes[p + 3] * 16
        z = middle(f)
        if z > 0
          @depth[f] = z
          @color[f] = shade(p, @tone[part])
          @order[@n] = f
          @n += 1
        end
      end
      f += 1
    end
  end

  # How deep the middle of a face is; 0: it is not in the picture.
  # @native
  #: (int32) -> int32
  def middle(f)
    w = @eye[9]
    h = @eye[10]
    i = @first_corner[f]
    last = @first_corner[f + 1]
    n = last - i
    sum = 0 #: int64
    out = 15 # beyond the left, right, upper, lower edge: a bit each
    while i < last
      c = @corners[i]
      z = @z[c]
      return 0 if z < NEAR
      sum += z
      x = @x[c]
      y = @y[c]
      return 0 if x < -BAND || y < -BAND || x >= w + BAND || y >= h + BAND
      side = 0
      if x < 0
        side = 1
      elsif x >= w
        side = 2
      end
      if y < 0
        side += 4
      elsif y >= h
        side += 8
      end
      out &= side
      i += 1
    end
    return 0 if out != 0
    sum / n
  end

  # A color (RGB332) in the light, for the face whose plane is at p.
  # @native
  #: (int32, int32) -> int32
  def shade(p, color)
    away = 268435456 - (@planes[p] * @view[15] + @planes[p + 1] * @view[16] + @planes[p + 2] * @view[17]) #: int64
    away = 0 if away < 0
    steps = @light[5]
    level = (away * (256 - @light[4]) * steps + 68719476736) >> 37
    return color if level <= 0
    return 0 if level >= steps
    left = steps - level
    half = steps / 2
    c = ((((color >> 5) & 7) * left + half) / steps) << 5
    c |= ((((color >> 2) & 7) * left + half) / steps) << 2
    c |= ((color & 3) * left + half) / steps
    # 1 is what the desktop takes for see-through
    c == 1 && color != 1 ? 2 : c
  end

  # ------------------------------------------------------- the farthest first

  # Shell's sort, a few faces at a time. As deep: in the order they were in.
  # @native
  #: () -> void
  def begin_sort
    @gap = 1
    while @gap < @n / 3
      @gap = 3 * @gap + 1
    end
    @i = @gap
  end

  # Puts count more in their place; true when all are.
  # @native
  #: (int32) -> bool
  def sort(count)
    n = @n
    gap = @gap
    i = @i
    while count > 0 && gap > 0
      if i >= n
        gap /= 3
        i = gap
      else
        f = @order[i]
        z = @depth[f]
        j = i
        while j >= gap
          g = @order[j - gap]
          d = @depth[g]
          break if d > z || (d == z && g < f)
          @order[j] = g
          j -= gap
        end
        @order[j] = f
        i += 1
      end
      count -= 1
    end
    @gap = gap
    @i = i
    gap == 0
  end

  # ------------------------------------------------------- the triangles

  # Puts the next BATCH triangles into tri and tint; how many, 0 at the end. The
  # last batch is filled up with its last triangle, which changes nothing.
  # @native
  #: () -> int32
  def batch
    k = 0
    while k < BATCH && @at < @n
      k = cut(@order[@at], k)
    end
    if k > 0
      i = k
      while i < BATCH
        j = 0
        while j < 6
          @tri[6 * i + j] = @tri[6 * k - 6 + j]
          j += 1
        end
        @tint[i] = @tint[k - 1]
        i += 1
      end
    end
    k
  end

  # A face from its topmost corner down its two sides, always on to the higher
  # of the two next corners. k: the triangles in the batch, before and after.
  # What does not go into it any more comes with the next one: given is how
  # many of the face are out.
  # @native
  #: (int32, int32) -> int32
  def cut(f, k)
    first = @first_corner[f]
    n = @first_corner[f + 1] - first
    color = @color[f]
    top = 0
    i = 1
    while i < n
      top = i if @y[@corners[first + i]] < @y[@corners[first + top]]
      i += 1
    end
    l = top
    r = top
    t = 0
    i = 1
    while i < n
      l2 = l + 1 < n ? l + 1 : 0
      r2 = r > 0 ? r - 1 : n - 1
      left = @y[@corners[first + l2]] <= @y[@corners[first + r2]]
      m = left ? l2 : r2
      if l != r && m != l && m != r
        a = @corners[first + l]
        b = @corners[first + r]
        c = @corners[first + m]
        # one without any width shows nothing its neighbors do not
        if (@x[b] - @x[a]) * (@y[c] - @y[a]) != (@x[c] - @x[a]) * (@y[b] - @y[a])
          if t >= @given
            return k if k == BATCH
            put(k, color, a, b, c)
            k += 1
            @given += 1
          end
          t += 1
        end
      end
      if left
        l = l2
      else
        r = r2
      end
      i += 1
    end
    if t == 0
      # seen from its edge: the line it is
      return k if k == BATCH
      put(k, color, @corners[first + top], @corners[first + (top + n / 3) % n], @corners[first + (top + 2 * n / 3) % n])
      k += 1
    end
    @given = 0
    @at += 1
    k
  end

  # @native
  #: (int32, int32, int32, int32, int32) -> void
  def put(k, color, a, b, c)
    i = 6 * k
    @tri[i] = @x[a]
    @tri[i + 1] = @y[a]
    @tri[i + 2] = @x[b]
    @tri[i + 3] = @y[b]
    @tri[i + 4] = @x[c]
    @tri[i + 5] = @y[c]
    @tint[k] = color
  end
end
