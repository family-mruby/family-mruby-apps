# Nova Front: a turn-based tactics game on a scrolling map.
#
# Step 1: the board and scrolling. A map is read from maps/*.json, the
# arrow keys move a cursor, the view follows it, and the bar at the bottom
# tells what lies under the cursor. The rules live in engine/ and draw
# nothing; this file draws and takes the keys.
NF_ROOT = "/app/usr/nova_front/"
%w[json board].each { |n| require NF_ROOT + "engine/" + n }

class NovaFrontApp < FmrbApp
  TILE = 16
  SHEET_COLS = 16
  CURSOR_TILE = 12
  VIEW_COLS = 26
  VIEW_ROWS = 13
  VIEW_X = 5           # (426 - 26 * 16) / 2
  VIEW_Y = 0
  BAR_Y = VIEW_ROWS * TILE
  BAR_H = 240 - BAR_Y
  MARGIN = 2           # cells kept between the cursor and the view's edge
  REPEAT_WAIT = 250    # ms a held key waits before it repeats
  REPEAT_EVERY = 70    # ms between repeats
  FRAME_MS = 20
  BLINK_MS = 400       # the cursor shows and hides this long each

  C_TEXT = 0xFF
  C_DIM = 0x92
  C_BAR = 0x25
  C_LINE = 0x6E
  C_STAR = 0xFC
  C_OWNER = [0xDB, 0xF2, 0x7F]
  OWNER_NAME = ["中立", "赤軍", "青軍"]

  # The arrow keys, in the order of DX / DY.
  DX = [0, 1, 0, -1]
  DY = [-1, 0, 1, 0]

  def on_create
    @gfx.set_font(:ja, 12)
    @board = NfBoard.new(read_json("data/terrain.json"), read_json("maps/m01.json"))
    @tiles = SpriteImage.new(@gfx, width: SHEET_COLS * TILE, height: 3 * TILE,
                             transparent_color: 0x01, use_transparent: true)
    @tiles.load_bmp(NF_ROOT + "gfx/tiles.png")
    @cam = NfCamera.new(VIEW_COLS, VIEW_ROWS, @board.w, @board.h)
    @cx = 4
    @cy = 2
    @cam.follow(@cx, @cy, MARGIN)
    @arrow_keys = [FmrbConst::KEY_UP, FmrbConst::KEY_RIGHT, FmrbConst::KEY_DOWN, FmrbConst::KEY_LEFT]
    @held = [false, false, false, false]
    @tapped = [false, false, false, false]
    @repeat_at = 0
    @cursor_on = true
    @blink_at = Machine.board_millis + BLINK_MS
    @redraw_all = true
  end

  def on_destroy
    @tiles.destroy if @tiles
  end

  # Only notes the keys; on_update moves (on_event runs on a smaller stack).
  def on_event(ev)
    t = ev[:type]
    return unless t == :key_down || t == :key_up
    code = ev[:scancode]
    i = 0
    while i < 4
      if @arrow_keys[i] == code
        @held[i] = t == :key_down
        @tapped[i] = true if t == :key_down
      end
      i += 1
    end
  end

  def on_update
    now = Machine.board_millis
    dir = -1
    i = 0
    while i < 4
      if @tapped[i]
        @tapped[i] = false
        dir = i
        @repeat_at = now + REPEAT_WAIT
      end
      i += 1
    end
    if dir < 0 && now >= @repeat_at
      i = 0
      while i < 4
        dir = i if @held[i]
        i += 1
      end
      @repeat_at = now + REPEAT_EVERY if dir >= 0
    end
    if dir >= 0
      move_cursor(DX[dir], DY[dir])
    elsif now >= @blink_at
      @blink_at = now + BLINK_MS
      @cursor_on = !@cursor_on
      draw_cell(@cx, @cy)
      @gfx.present
    end

    if @redraw_all
      @redraw_all = false
      @gfx.clear(FmrbGfx::BLACK)
      draw_view
      draw_bar
      @gfx.present
    end
    FRAME_MS     # on_update's answer is how long to sleep before the next call
  end

  private

  def read_json(name)
    NfJson.parse(::File.open(NF_ROOT + name, "r") { |f| f.read })
  end

  def move_cursor(dx, dy)
    nx = @cx + dx
    ny = @cy + dy
    return unless @board.inside?(nx, ny)
    ox = @cx
    oy = @cy
    @cx = nx
    @cy = ny
    @cursor_on = true     # shown at once after a move, then blinks again
    @blink_at = Machine.board_millis + BLINK_MS
    if @cam.follow(@cx, @cy, MARGIN)
      draw_view
    else
      draw_cell(ox, oy)
      draw_cell(@cx, @cy)
    end
    draw_bar
    @gfx.present
  end

  # Every cell the view shows, then the cursor.
  def draw_view
    y = 0
    while y < VIEW_ROWS
      x = 0
      while x < VIEW_COLS
        stamp(@board.tile(@cam.x + x, @cam.y + y), x, y)
        x += 1
      end
      y += 1
    end
    stamp(CURSOR_TILE, @cx - @cam.x, @cy - @cam.y) if @cursor_on
  end

  def draw_cell(bx, by)
    return unless @cam.shows?(bx, by)
    stamp(@board.tile(bx, by), bx - @cam.x, by - @cam.y)
    stamp(CURSOR_TILE, bx - @cam.x, by - @cam.y) if @cursor_on && bx == @cx && by == @cy
  end

  # Tile n of the sheet at view cell (vx, vy).
  def stamp(n, vx, vy)
    @gfx.draw_tile_raw(@tiles.id, (n % SHEET_COLS) * TILE, (n / SHEET_COLS) * TILE, TILE, TILE,
                       VIEW_X + vx * TILE, VIEW_Y + vy * TILE)
  end

  # The bar under the map: what lies under the cursor.
  def draw_bar
    @gfx.fill_rect(0, BAR_Y, 426, BAR_H, C_BAR)
    @gfx.fill_rect(0, BAR_Y, 426, 1, C_LINE)
    k = @board.terrain(@cx, @cy)
    o = @board.owner(@cx, @cy)
    n = @board.tile(@cx, @cy)
    @gfx.draw_tile_raw(@tiles.id, (n % SHEET_COLS) * TILE, (n / SHEET_COLS) * TILE, TILE, TILE,
                       VIEW_X + 3, BAR_Y + 8)
    @gfx.draw_text(VIEW_X + 26, BAR_Y + 3, k.name, C_TEXT)
    @gfx.draw_text(VIEW_X + 26, BAR_Y + 17, "守り", C_DIM)
    stars(VIEW_X + 54, BAR_Y + 21, k.defense)
    if k.tiles && k.tiles[1] != k.tiles[2]     # a base: someone can own it
      @gfx.draw_text(VIEW_X + 110, BAR_Y + 3, OWNER_NAME[o], C_OWNER[o])
    end
    where = "#{@cx},#{@cy}"
    @gfx.draw_text(421 - @gfx.text_width(where), BAR_Y + 17, where, C_DIM)
    @gfx.draw_text(421 - @gfx.text_width(@board.name), BAR_Y + 3, @board.name, C_TEXT)
  end

  def stars(x, y, n)
    i = 0
    while i < 4
      c = i < n ? C_STAR : C_LINE
      @gfx.fill_rect(x + i * 9, y, 7, 6, c)
      i += 1
    end
  end
end
