# The middle of the way of faces.rb: which faces show, how deep they are and
# how bright. A file of its own as triangles.rb is.
class ArmFaces
  BAND = 512

  # @rbs @eye: Array[int32]
  # @rbs @light: Array[int32]
  # @rbs @view: Array[int32]
  # @rbs @first_face: Array[int32]
  # @rbs @first_corner: Array[int32]
  # @rbs @tone: Array[int32]
  # @rbs @planes: Array[int32]
  # @rbs @corners: Array[int32]
  # @rbs @x: Array[int32]
  # @rbs @y: Array[int32]
  # @rbs @z: Array[int32]
  # @rbs @depth: Array[int32]
  # @rbs @color: Array[int32]
  # @rbs @order: Array[int32]
  # @rbs @n: int32

  # @native
  #: () -> void
  def shown_as_ruby
    1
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
end
