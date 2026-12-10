# dungeon_tale engine: the geometry of the first-person view, and where
# each baked panel sits in a look's atlas.
#
# Frame d is the outline of the cell boundary d cells ahead (frame 0 is the
# view's own edge). The walls of the cell at depth d lie between frame d
# and frame d + 1.
#
# A "look" (tools/bake_look.rb) is one PNG holding, for these frames:
#   panel 0                   the background: ceiling and floor
#   front(kind, f)            a wall facing us at frame f (1..DEPTH)
#   side(kind, d, left)       a wall along the corridor at depth d
# for each kind of wall (WALL, DOOR, GATE). Pure Ruby with no drawing, so
# the PC's baking tool and the device lay the atlas out the same way.
class DtLayout
  DEPTH = 4                              # cells drawn ahead, this one included
  SCALE = [1000, 600, 360, 216, 130]     # frame size per depth, per mille
  KINDS = 3                              # WALL, DOOR, GATE (DtFloor kinds 1..3)
  ATLAS_W = 512
  VIEW_W = 252                           # the view's size on the screen
  VIEW_H = 168

  attr_reader :width, :height, :atlas_height, :x0, :y0, :x1, :y1

  def initialize(width = VIEW_W, height = VIEW_H)
    @width = width
    @height = height
    @x0 = Array.new(DEPTH + 1, 0)
    @y0 = Array.new(DEPTH + 1, 0)
    @x1 = Array.new(DEPTH + 1, 0)
    @y1 = Array.new(DEPTH + 1, 0)
    cx = width / 2
    cy = height / 2
    i = 0
    while i <= DEPTH
      hw = width * SCALE[i] / 2000
      hh = height * SCALE[i] / 2000
      @x0[i] = cx - hw
      @x1[i] = cx + hw - 1
      @y0[i] = cy - hh
      @y1[i] = cy + hh - 1
      i += 1
    end
    # Per panel: where it goes in the view (sx, sy), its size, and where it
    # sits in the atlas (ax, ay).
    @sx = []
    @sy = []
    @pw = []
    @ph = []
    build_panels
    pack
  end

  def panel_count
    @sx.length
  end

  # Panel numbers.
  def background
    0
  end

  def front(kind, f)
    1 + (kind - 1) * DEPTH + (f - 1)
  end

  def side(kind, d, left)
    1 + KINDS * DEPTH + ((kind - 1) * DEPTH + d) * 2 + (left ? 0 : 1)
  end

  # Where panel i goes in the view, its size, and where it is in the atlas.
  def view_x(i) = @sx[i]
  def view_y(i) = @sy[i]
  def panel_w(i) = @pw[i]
  def panel_h(i) = @ph[i]
  def atlas_x(i) = @ax[i]
  def atlas_y(i) = @ay[i]

  private

  def build_panels
    add(0, 0, @width, @height)
    kind = 1
    while kind <= KINDS
      f = 1
      while f <= DEPTH
        add(@x0[f], @y0[f], @x1[f] - @x0[f] + 1, @y1[f] - @y0[f] + 1)
        f += 1
      end
      kind += 1
    end
    kind = 1
    while kind <= KINDS
      d = 0
      while d < DEPTH
        h = @y1[d] - @y0[d] + 1
        add(@x0[d], @y0[d], @x0[d + 1] - @x0[d], h)         # left
        add(@x1[d + 1] + 1, @y0[d], @x1[d] - @x1[d + 1], h) # right
        d += 1
      end
      kind += 1
    end
  end

  def add(x, y, w, h)
    @sx << x
    @sy << y
    @pw << w
    @ph << h
  end

  # Shelf packing, tallest panels first (ties in panel order): left to
  # right, a new shelf when the row is full.
  def pack
    n = @pw.length
    order = Array.new(n) { |i| i }.sort do |a, b|
      @ph[a] == @ph[b] ? a <=> b : @ph[b] <=> @ph[a]
    end
    @ax = Array.new(n, 0)
    @ay = Array.new(n, 0)
    x = 0
    y = 0
    shelf = 0
    k = 0
    while k < n
      i = order[k]
      if x + @pw[i] > ATLAS_W
        x = 0
        y += shelf
        shelf = 0
      end
      @ax[i] = x
      @ay[i] = y
      x += @pw[i]
      shelf = @ph[i] if @ph[i] > shelf
      k += 1
    end
    @atlas_height = y + shelf
  end
end
