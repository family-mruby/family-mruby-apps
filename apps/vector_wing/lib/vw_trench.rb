# Vector Wing: the trench of stage 3. Its mouth comes out of the fog and
# passes the ship; from then on there is a wall on either side.

class VwTrench
  GROUND = -60
  WALL_X = 180
  WALL_Y = 110               # the walls' top
  FAR = 1500
  NEAR = 12
  RIB = 120                  # from one upright on a wall to the next
  RIBS = 13
  LINES = 6 + RIBS * 2 + 4
  COLOR = 0x53
  PARKED = -1000

  attr_reader :on, :z        # z: where its mouth is (NEAR once inside)

  def initialize
    @on = false
    @a = Array.new(LINES * 6, PARKED)
  end

  def stop
    @on = false
    @z = FAR
  end

  def start(z)
    @on = true
    @z = z
    @phase = 0
  end

  # Moves on by d; true while the mouth is still ahead.
  def step(d)
    return false unless @on
    @phase = (@phase + d) % RIB
    return false if @z == NEAR
    @z -= d
    @z = NEAR if @z < NEAR
    true
  end

  def draw(g, cam)
    return 0 unless @on
    k = 0
    s = -1
    while s <= 1
      x = s * WALL_X
      k = line(k, x, GROUND, @z, x, GROUND, FAR)
      k = line(k, x, 25, @z, x, 25, FAR)
      k = line(k, x, WALL_Y, @z, x, WALL_Y, FAR)
      z = RIB - @phase
      i = 0
      while i < RIBS
        y = z < @z ? GROUND : WALL_Y     # nothing before the mouth
        k = line(k, x, GROUND, z, x, y, z)
        z += RIB
        i += 1
      end
      # the mouth: its upright, and the edge going off to the side
      z = @z == NEAR ? PARKED : @z
      k = line(k, x, GROUND, z, x, WALL_Y, z)
      k = line(k, x, WALL_Y, z, s * 480, WALL_Y, z)
      s += 2
    end
    g.draw_lines3d(@a, cam, COLOR)
  end

  def line(k, x0, y0, z0, x1, y1, z1)
    a = @a
    a[k] = x0
    a[k + 1] = y0
    a[k + 2] = z0
    a[k + 3] = x1
    a[k + 4] = y1
    a[k + 5] = z1
    k + 6
  end
end
