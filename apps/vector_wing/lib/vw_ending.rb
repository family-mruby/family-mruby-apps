# Vector Wing: the end. The ship flies on out of the trench, and then, from
# outside: it comes away from the fortress, past the camera, and the
# fortress blows up behind it. About ten seconds; the app's result follows.
# The app gives it: explode, leave_trench and ending_done.

class VwEnding
  CUT = 70                   # frames in the trench
  BURST = 190                # when the fortress goes
  LAST = 300
  FORT_Z = 900
  FORT_Y = 50
  FORT_C = 0x9B

  attr_reader :on

  def initialize(app, ship)
    @app = app
    @ship = ship
    @fort = FmrbGfx::Mesh.new(VwData::FORTRESS[0], VwData::FORTRESS[1], FORT_C)
    @on = false
  end

  def start(x, y, z)
    @on = true
    @t = 0
    @x = x
    @y = y
    @z = z
  end

  def stop
    @on = false
  end

  # The screen goes white for a moment at the cut and at the burst.
  def white?
    @on && (@t == CUT || @t == BURST || @t == BURST + 1)
  end

  def step
    @t += 1
    if @t < CUT
      @z += @t / 3
      @y += 1 if @y < 40
      burst(VwData::GUN, rand(301) - 150, rand(140) - 50, 300 + rand(500), 0xF0) if @t % 7 == 0
    elsif @t == CUT
      @app.leave_trench
      @x = 0
      @y = FORT_Y
      @z = FORT_Z - 40
    else
      @z -= 8 if @z > 20
      @x += 1
      @y += 1 if (@t & 1) == 0
      if @t < BURST
        burst(VwData::GUN, rand(241) - 120, FORT_Y + rand(81) - 40, FORT_Z - 100, 0xF0) if @t % 9 == 0
      elsif @t < BURST + 30 && (@t - BURST) % 8 == 0
        burst(VwData::FORTRESS, 0, FORT_Y, FORT_Z, @t == BURST ? 0xFC : 0xE0)
      end
    end
    return if @t < LAST
    @on = false
    @app.ending_done
  end

  def burst(shape, x, y, z, color)
    @app.explode(shape[0], shape[1], x, y, z, color)
  end

  def draw(g, cam)
    n = 0
    n += g.draw_mesh(@fort, cam, 0, FORT_Y, FORT_Z, yaw: @t * 2) if @t > CUT && @t < BURST
    if @t < CUT
      n += g.draw_mesh(@ship, cam, @x, @y, @z)
    elsif @z > 20            # half a turn: it flies toward the camera
      n += g.draw_mesh(@ship, cam, @x, @y, @z, yaw: 512, roll: 60)
    end
    n
  end
end
