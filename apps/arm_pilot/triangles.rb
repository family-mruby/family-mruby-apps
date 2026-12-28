# The rest of faces.rb: the faces that show, put in order from the farthest on
# and cut into triangles. A file of its own since the compiler needs room for a
# whole file at once, and the app has little.
class ArmFaces
  # Triangles handed over at a time: what one drawing command holds.
  BATCH = 10

  # @rbs @first_corner: Array[int32]
  # @rbs @corners: Array[int32]
  # @rbs @x: Array[int32]
  # @rbs @y: Array[int32]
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

  # @native
  #: () -> void
  def drawn_as_ruby
    1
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
