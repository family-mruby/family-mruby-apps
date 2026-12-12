# dungeon_tale engine: the first-person view and the automap.
#
# The view stamps the panels of a look -- an atlas baked on the PC by
# tools/bake_look.rb, laid out by DtLayout -- back to front: the
# background (ceiling and floor), then from the farthest cell in, the wall
# facing us and the walls on either side. Stairs are drawn over the floor.
# Doors stop the eye; gates do not, so what lies behind one is drawn first.
class DtView
  SEE_THROUGH = 0x01    # the atlas's transparent colour (load_bmp's)
  C_FRAME = 0x91
  C_HOLE = 0x00         # stairs down
  C_STEP = 0x6D         # stairs up
  C_MARK_EDGE = 0xB6

  def initialize(gfx, x, y, layout)
    @gfx = gfx
    @x = x
    @y = y
    @lay = layout
    @atlas = nil
  end

  # Draw with the look baked into the PNG at path.
  def use_look(path)
    @atlas.destroy if @atlas
    @atlas = SpriteImage.new(@gfx, width: DtLayout::ATLAS_W, height: @lay.atlas_height,
                             transparent_color: SEE_THROUGH, use_transparent: true)
    @atlas.load_bmp(path)
  end

  def draw(floor, px, py, dir)
    stamp(@lay.background)
    fx = DtFloor::DX[dir]
    fy = DtFloor::DY[dir]
    left = (dir + 3) & 3
    right = (dir + 1) & 3

    # How far can we see: up to the first wall or door ahead.
    far = 0
    while far < DtLayout::DEPTH - 1 && see_through?(floor.side(px + fx * far, py + fy * far, dir))
      far += 1
    end

    d = far
    while d >= 0
      cx = px + fx * d
      cy = py + fy * d
      front = floor.side(cx, cy, dir)
      stamp(@lay.front(front, d + 1)) if front != DtFloor::OPEN
      mark = floor.mark_at(cx, cy)
      draw_mark(d, mark) if mark
      draw_flank(floor, cx, cy, dir, left, d, true)
      draw_flank(floor, cx, cy, dir, right, d, false)
      d -= 1
    end
    @gfx.draw_rect(@x, @y, @lay.width, @lay.height, C_FRAME)
  end

  private

  def see_through?(kind)
    kind == DtFloor::OPEN || kind == DtFloor::GATE
  end

  # One side of the cell at depth d. Where we can see past it (open, or a
  # gate), first the wall facing us in the neighbouring cell; then the
  # side's own wall.
  def draw_flank(floor, cx, cy, dir, side, d, is_left)
    kind = floor.side(cx, cy, side)
    if see_through?(kind)
      beyond = floor.side(cx + DtFloor::DX[side], cy + DtFloor::DY[side], dir)
      draw_neighbour(beyond, d, is_left) if beyond != DtFloor::OPEN
    end
    stamp(@lay.side(kind, d, is_left)) if kind != DtFloor::OPEN
  end

  # The neighbouring cell's wall facing us, seen beside the corridor: the
  # edge of the front panel at frame d + 1 next to the corridor.
  def draw_neighbour(kind, d, is_left)
    l = @lay
    i = l.front(kind, d + 1)
    pw = l.panel_w(i)
    if is_left
      w = l.x0[d + 1] - l.x0[d]
      w = pw if w > pw
      src = l.atlas_x(i) + pw - w
      dst = l.x0[d + 1] - w
    else
      w = l.x1[d] - l.x1[d + 1]
      w = pw if w > pw
      src = l.atlas_x(i)
      dst = l.x1[d + 1] + 1
    end
    @gfx.draw_tile_raw(@atlas.id, src, l.atlas_y(i), w, l.panel_h(i), @x + dst, @y + l.view_y(i))
  end

  def stamp(i)
    l = @lay
    @gfx.draw_tile_raw(@atlas.id, l.atlas_x(i), l.atlas_y(i), l.panel_w(i), l.panel_h(i),
                       @x + l.view_x(i), @y + l.view_y(i))
  end

  # Stairs on the floor of the cell at depth d: a quad in the middle of
  # the floor, with two lines for steps.
  def draw_mark(d, mark)
    l = @lay
    yf = l.y1[d + 1]                      # far edge of the cell's floor
    yn = l.y1[d]                          # near edge
    ya = @y + lerp(yf, yn, 1, 4)
    yb = @y + lerp(yf, yn, 3, 4)
    # Left and right edges of the floor at those two rows.
    la = lerp(l.x0[d + 1], l.x0[d], 1, 4)
    ra = lerp(l.x1[d + 1], l.x1[d], 1, 4)
    lb = lerp(l.x0[d + 1], l.x0[d], 3, 4)
    rb = lerp(l.x1[d + 1], l.x1[d], 3, 4)
    ax0 = @x + lerp(la, ra, 1, 4)
    ax1 = @x + lerp(la, ra, 3, 4)
    bx0 = @x + lerp(lb, rb, 1, 4)
    bx1 = @x + lerp(lb, rb, 3, 4)
    fill = mark == "down" ? C_HOLE : C_STEP
    @gfx.fill_triangle(ax0, ya, ax1, ya, bx1, yb, fill)
    @gfx.fill_triangle(ax0, ya, bx1, yb, bx0, yb, fill)
    @gfx.draw_line(ax0, ya, ax1, ya, C_MARK_EDGE)
    @gfx.draw_line(ax1, ya, bx1, yb, C_MARK_EDGE)
    @gfx.draw_line(bx1, yb, bx0, yb, C_MARK_EDGE)
    @gfx.draw_line(bx0, yb, ax0, ya, C_MARK_EDGE)
    i = 1
    while i < 3
      y = lerp(ya, yb, i, 3)
      @gfx.draw_line(lerp(ax0, bx0, i, 3), y, lerp(ax1, bx1, i, 3), y, C_MARK_EDGE)
      i += 1
    end
  end

  def lerp(a, b, num, den)
    a + (b - a) * num / den
  end
end

# The automap: the cells seen so far, around the party.
class DtMinimap
  C_BG = 0x00
  C_CELL = 0x29
  C_FRAME = 0x49
  C_WALL = 0xDB
  C_DOOR = 0xD0
  C_GATE = 0x5F
  C_PARTY = 0xFC
  C_UP = 0x1C
  C_DOWN = 0xE0

  def initialize(gfx, x, y, cells, size)
    @gfx = gfx
    @x = x
    @y = y
    @cells = cells    # odd: the party sits in the middle
    @size = size
  end

  def draw(floor, party)
    s = @size
    span = @cells * s
    @gfx.fill_rect(@x, @y, span, span, C_BG)
    half = @cells / 2
    row = 0
    while row < @cells
      col = 0
      while col < @cells
        mx = party.x - half + col
        my = party.y - half + row
        draw_cell(floor, mx, my, @x + col * s, @y + row * s) if floor.seen?(mx, my)
        col += 1
      end
      row += 1
    end
    draw_arrow(@x + half * s, @y + half * s, party.dir)
    @gfx.draw_rect(@x - 1, @y - 1, span + 2, span + 2, C_FRAME)
  end

  private

  def draw_cell(floor, mx, my, sx, sy)
    s = @size
    @gfx.fill_rect(sx, sy, s, s, C_CELL)
    mark = floor.mark_at(mx, my)
    @gfx.fill_rect(sx + 3, sy + 3, s - 6, s - 6, mark == "down" ? C_DOWN : C_UP) if mark
    edge(floor.side(mx, my, 0), sx, sy, sx + s - 1, sy)
    edge(floor.side(mx, my, 1), sx + s - 1, sy, sx + s - 1, sy + s - 1)
    edge(floor.side(mx, my, 2), sx, sy + s - 1, sx + s - 1, sy + s - 1)
    edge(floor.side(mx, my, 3), sx, sy, sx, sy + s - 1)
  end

  def edge(kind, ax, ay, bx, by)
    return if kind == DtFloor::OPEN
    color = case kind
            when DtFloor::DOOR then C_DOOR
            when DtFloor::GATE then C_GATE
            else C_WALL
            end
    @gfx.draw_line(ax, ay, bx, by, color)
  end

  def draw_arrow(sx, sy, dir)
    s = @size
    m = s / 2
    e = s - 3
    case dir
    when 0 then @gfx.fill_triangle(sx + m, sy + 2, sx + 2, sy + e, sx + e, sy + e, C_PARTY)
    when 1 then @gfx.fill_triangle(sx + e, sy + m, sx + 2, sy + 2, sx + 2, sy + e, C_PARTY)
    when 2 then @gfx.fill_triangle(sx + m, sy + e, sx + 2, sy + 2, sx + e, sy + 2, C_PARTY)
    else        @gfx.fill_triangle(sx + 2, sy + m, sx + e, sy + 2, sx + e, sy + e, C_PARTY)
    end
  end
end
