# rpg_demo engine: RdView, the map on the screen and the people on it.
#
# The map is drawn on a canvas of its own, a ring a square bigger than the
# screen each way: TileRing stamps only the squares that come into sight and
# set_viewport slides the shown part over the ring, so walking redraws almost
# nothing. People are sprites on that canvas, placed relative to the view.
#
# A frame is: look_at (stamp the squares coming into sight), place the
# people, show (slide the viewport, present). The screen's compositor runs on
# its own (every 33 ms at most, firmware display_local) whenever a present or
# a viewport change asks it, even between two commands of a frame; a sprite
# move does not ask. In this order a composite caught mid-frame shows the
# last frame whole (new squares are on the hidden side), never the map
# slid with the people still where they were.
#
# See-through pixels of the baked PNGs load as RGB332 0x01 (tools/rgb332.rb),
# so every image here is keyed on KEY.
class RdView
  TILE = 16
  W = 426
  H = 240
  RING_W = W / TILE + 2          # 28 squares: the screen's 26.6 and one to spare
  RING_H = H / TILE + 1          # 16
  PERSON_W = 16
  PERSON_H = 24                  # a person's head pokes up to 8 px above the square
  FRAMES = 8                     # cells of a look: down, up, left, right; two steps each
  KEY = 0x01

  attr_reader :view_x, :view_y

  # app: the FmrbApp (it makes the canvas); gfx: its own, presented to
  # composite the screen.
  def initialize(app, gfx, scenario)
    @gfx = gfx
    @sc = scenario
    @canvas = app.create_canvas_gfx(width: RING_W * TILE, height: RING_H * TILE)
    @sheets = []
    # Every look is a row of chars.png; a person shows one cell of it.
    path = scenario.gfx("chars.png")
    @chars = SpriteImage.new(@canvas, width: PERSON_W * FRAMES, height: TileSheet.picture_height(path),
                             transparent_color: KEY, use_transparent: true)
    @chars.load_bmp(path)
    @ring = nil
    @view_x = 0
    @view_y = 0
  end

  # Show another map: the whole view is stamped on the next show.
  def map=(map)
    @ring = TileRing.new(map.tiles, sheet(map.tileset), tiles_w: RING_W, tiles_h: RING_H)
  end

  # The view's top-left goes to map pixel (x, y) at the next show: stamp
  # the squares that come into sight (people placed after this are placed
  # for this view).
  def look_at(x, y)
    @view_x = x
    @view_y = y
    @canvas.present(0, 0) if @ring.ensure_view(x, y, W, H)
  end

  # Square (x, y) of the map changed (a door or chest opened): stamp it
  # again on the next look_at.
  def refresh(x, y)
    @ring.invalidate(x, y)
  end

  # Slide the viewport to the view and composite the screen (after the
  # people were placed).
  def show
    @canvas.set_viewport(@view_x % (RING_W * TILE), @view_y % (RING_H * TILE), W, H)
    @gfx.present
  end

  # A sprite for a person of the given look, out of sight until placed
  # (which sets its z).
  def person(look_row)
    # Far off the screen: until source_rect is set it shows the whole sheet,
    # and the screen may be drawn before that (while a map loads).
    s = SpriteInstance.new(@canvas, @chars, x: -1024, y: -1024, z: 0)
    s.source_rect = [0, look_row * PERSON_H, PERSON_W, PERSON_H]
    s
  end

  # Move a person's sprite to map pixel (x, y) (the top-left of its square)
  # showing the given cell of its look. The lower on the map, the nearer:
  # a head that pokes above its square goes behind the feet of the one
  # below. tie (0..7) orders those on the same row (the party's leader first).
  def place(sprite, x, y, frame, tie = 0)
    r = sprite.source_rect
    sprite.source_rect = [frame * PERSON_W, r[1], PERSON_W, PERSON_H] if r[0] != frame * PERSON_W
    z = y * 8 + tie
    sprite.z = z if sprite.z != z
    sprite.move(x - @view_x, y - (PERSON_H - TILE) - @view_y)
  end

  private

  def sheet(tileset)
    @sheets[tileset] ||= TileSheet.new(@canvas, @sc.tiles_path(tileset), cols: 16,
                                       source: @sc.tiles_path(tileset), transparent_color: KEY)
  end
end
