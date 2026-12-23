# Swing Adventure: where the screen is over the stage, in whole pixels.
#
# A camera that comes after the explorer with a delay makes one seasick, so
# this one never eases sideways: the explorer has a window on the screen,
# and the camera stands still while they are inside it and moves exactly as
# they do at its edge, so turning round moves nothing at first. While they
# keep going one way the window slides back a little, too slowly to notice
# (a pixel every other frame), and more of the way ahead comes in sight. On
# the rope the window is wide, so a swing to and fro does not swing the
# scenery; after it the window closes again while they move on.
#
# Up and down it stands still for jumps. Only landing on ground too high or
# too low on the screen moves it, gently, and only as far as needed.

class RrCamera
  W = 426
  H = 240
  LEFT = 194                 # the window: the explorer's x on the screen
  RIGHT = 232
  LEAD = 44                  # how far it slides back
  STEADY = 20                # frames one way before it begins to
  ROPE_LEFT = 104
  ROPE_RIGHT = 322
  CLOSE = 1                  # pixels a frame the window closes by
  TOP = 56                   # in the air, the feet's y on the screen
  BOTTOM = 196
  LAND_TOP = 120             # on the ground
  LAND_BOTTOM = 178
  RISE = 4                   # the most it moves a frame after a landing

  attr_reader :x, :y

  # @rbs @x: int32
  # @rbs @y: int32
  # @rbs @left: int32
  # @rbs @right: int32
  # @rbs @lead: int32
  # @rbs @steady: int32
  # @rbs @was: int32
  # @rbs @max_x: int32
  # @rbs @max_y: int32

  def initialize
    @x = 0
    @y = 0
    @left = LEFT
    @right = RIGHT
    @lead = 0
    @steady = 0                # frames going one way: + right, - left
    size(W, H)
  end

  # The stage's size in pixels.
  def size(w, h)
    @max_x = w - W
    @max_y = h - H
  end

  # At once to the explorer, feet at (px, py), looking the way they face.
  def jump_to(px, py, face)
    @lead = face * LEAD
    @steady = 0
    @was = px
    @left = LEFT - @lead
    @right = RIGHT - @lead
    @x = (px - (face > 0 ? @right : @left)).clamp(0, @max_x)
    @y = (py - LAND_BOTTOM).clamp(0, @max_y)
  end

  # A frame on: the feet, on the ground or not, on the rope or not.
  # @native
  #: (int32, int32, bool, bool) -> void
  def follow(px, py, ground, rope)
    moved = px - @was
    @was = px
    if rope
      @steady = 0
      @left = ROPE_LEFT
      @right = ROPE_RIGHT
    else
      lead(moved)
      # to its place, but never by moving the scenery against the explorer
      s = px - @x
      l = LEFT - @lead
      r = RIGHT - @lead
      if @left > l
        @left = l
      elsif @left < l && (s > @left + CLOSE || moved < 0)
        @left += CLOSE
      end
      if @right < r
        @right = r
      elsif @right > r && (s < @right - CLOSE || moved > 0)
        @right -= CLOSE
      end
    end
    s = px - @x
    if s < @left
      @x = px - @left
    elsif s > @right
      @x = px - @right
    end
    @x = @max_x if @x > @max_x
    @x = 0 if @x < 0
    s = py - @y
    if s < TOP
      @y = py - TOP
    elsif s > BOTTOM
      @y = py - BOTTOM
    elsif ground
      d = s < LAND_TOP ? s - LAND_TOP : (s > LAND_BOTTOM ? s - LAND_BOTTOM : 0)
      most = d.abs < 6 ? 1 : RISE
      d /= 6 if d.abs >= 6
      d = most if d > most
      d = -most if d < -most
      @y += d
    end
    @y = @max_y if @y > @max_y
    @y = 0 if @y < 0
  end

  private

  # @native
  #: (int32) -> void
  def lead(moved)
    if moved > 0
      @steady = @steady < 0 ? 1 : @steady + 1
      @lead += 1 if @steady > STEADY && @lead < LEAD && (@steady & 1) == 0
    elsif moved < 0
      @steady = @steady > 0 ? -1 : @steady - 1
      @lead -= 1 if @steady < -STEADY && @lead > -LEAD && (@steady & 1) == 0
    end
  end
end
