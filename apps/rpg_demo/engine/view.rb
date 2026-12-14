# rpg_demo engine: RdView, the map on the screen and the people on it.
#
# The map is drawn on a canvas of its own, a ring a square bigger than the
# screen each way: TileRing stamps only the squares that come into sight and
# set_viewport slides the shown part over the ring, so walking redraws almost
# nothing. People are sprites on that canvas, placed relative to the view.
#
# Colour 0 is see-through everywhere (tools/rgb332.rb): the board's sprites
# leave out colour 0 whatever their image's key, and TileSheet keys on 0 too.
class RdView
  TILE = 16
  W = 426
  H = 240
  RING_W = W / TILE + 2          # 28 squares: the screen's 26.6 and one to spare
  RING_H = H / TILE + 1          # 16
  PERSON_W = 16
  PERSON_H = 24                  # a person's head pokes 8 px above the square
  FRAMES = 8                     # down, up, left, right; two steps each

  attr_reader :view_x, :view_y

  # app: the FmrbApp (it makes the canvas); gfx: its own, presented to
  # composite the screen.
  def initialize(app, gfx, scenario)
    @gfx = gfx
    @sc = scenario
    @canvas = app.create_canvas_gfx(width: RING_W * TILE, height: RING_H * TILE)
    @sheets = []
    path = scenario.gfx("chars.png")
    @chars = SpriteImage.new(@canvas, width: PERSON_W * FRAMES, height: TileSheet.picture_height(path),
                             transparent_color: 0, use_transparent: true)
    @chars.load_bmp(path)
    @frames = {}                 # look row => its 8 SpriteImages
    @ring = nil
    @view_x = 0
    @view_y = 0
  end

  # Show another map: the whole view is stamped on the next show.
  def map=(map)
    @ring = TileRing.new(map.tiles, sheet(map.tileset), tiles_w: RING_W, tiles_h: RING_H)
  end

  # Put the view's top-left at map pixel (x, y) and slide the ring there.
  def look_at(x, y)
    @view_x = x
    @view_y = y
    @canvas.present(0, 0) if @ring.ensure_view(x, y, W, H)
    @canvas.set_viewport(x % (RING_W * TILE), y % (RING_H * TILE), W, H)
  end

  # Composite the screen (after people moved).
  def show
    @gfx.present
  end

  # A sprite for a person of the given look, standing at map pixel (x, y)
  # (the top-left of its square). z: higher is in front.
  def person(look_row, z)
    SpriteInstance.new(@canvas, frames(look_row), x: -PERSON_W, y: -PERSON_H, z: z)
  end

  # Move a person's sprite to map pixel (x, y) with the given frame.
  def place(sprite, x, y, frame)
    sprite.frame = frame
    sprite.move(x - @view_x, y - (PERSON_H - TILE) - @view_y)
  end

  private

  def sheet(tileset)
    @sheets[tileset] ||= TileSheet.new(@canvas, @sc.tiles_path(tileset), cols: 16,
                                       source: @sc.tiles_path(tileset))
  end

  # The 8 frames of one look, cut from chars.png once.
  def frames(row)
    f = @frames[row]
    return f if f
    f = []
    i = 0
    while i < FRAMES
      img = SpriteImage.new(@canvas, width: PERSON_W, height: PERSON_H,
                            transparent_color: 0, use_transparent: true)
      sx = i * PERSON_W
      img.draw do |g|
        g.fill_rect(0, 0, PERSON_W, PERSON_H, 0)
        g.draw_tile_raw(@chars.id, sx, row * PERSON_H, PERSON_W, PERSON_H, 0, 0)
      end
      f << img
      i += 1
    end
    @frames[row] = f
  end
end
