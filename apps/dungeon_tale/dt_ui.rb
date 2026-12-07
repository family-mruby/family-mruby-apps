# dungeon_tale: the parts of the screen beside the view -- the party's
# list, the menu buttons, and the monsters drawn over the view.

# The party, one block per member: name and job, HP, MP and status. The
# member being asked for an order is marked.
class DtPartyPanel
  ROW_H = 33
  C_TEXT = 0xFF
  C_DIM = 0x92
  C_DEAD = 0xA0
  C_LOW = 0xF4          # HP at a quarter or less
  C_MARK = 0x0A
  C_STATUS = {"poison" => 0x1C, "sleep" => 0x5F}

  # tags: status -> its short word ({"poison" => "毒", ...}).
  def initialize(gfx, x, y, w, tags)
    @gfx = gfx
    @x = x
    @y = y
    @w = w
    @tags = tags
  end

  def draw(party, actor)
    g = @gfx
    members = party.members
    g.fill_rect(@x, @y, @w, ROW_H * members.length, FmrbGfx::BLACK)
    i = 0
    while i < members.length
      m = members[i]
      y = @y + i * ROW_H
      g.fill_round_rect(@x, y, @w, ROW_H - 2, 3, C_MARK) if i == actor
      g.draw_text(@x + 4, y + 2, m.name, m.alive? ? C_TEXT : C_DEAD)
      job = "#{m.job} Lv#{m.level}"
      g.draw_text(@x + @w - 4 - g.text_width(job), y + 2, job, C_DIM)
      hp_color = !m.alive? ? C_DEAD : (m.hp * 4 <= m.max_hp ? C_LOW : C_TEXT)
      g.draw_text(@x + 4, y + 17, "HP #{m.hp}/#{m.max_hp}", hp_color)
      g.draw_text(@x + 92, y + 17, "MP #{m.mp}", C_DIM) if m.max_mp > 0
      if m.status
        tag = @tags[m.status]
        g.draw_text(@x + @w - 4 - g.text_width(tag), y + 17, tag, C_STATUS[m.status])
      end
      i += 1
    end
  end
end

# Up to six buttons, two columns by three rows, for a menu (see
# dt_battle.rb): its labels in order, then "back" in the last slot when
# the menu can be cancelled (such a menu has five labels at most).
# Slots are numbered left to right, top down.
class DtMenuPad
  SLOTS = 6
  GAP = 4
  C_ON = 0x2D
  C_OFF = 0x24
  C_TEXT = 0xFF
  C_OFF_TEXT = 0x6D
  C_BACK = 0x49
  C_CURSOR = 0xFC

  def initialize(gfx, x, y, w, h)
    @gfx = gfx
    @x = x
    @y = y
    @bw = (w - GAP) / 2
    @bh = (h - 2 * GAP) / 3
  end

  # The slot "back" takes.
  def back_slot
    SLOTS - 1
  end

  def draw(menu, cursor, back_label)
    labels = menu.labels
    last = menu.cancellable? ? back_slot : SLOTS
    i = 0
    while i < labels.length && i < last
      on = menu.enabled?(i)
      button(i, labels[i], on ? C_ON : C_OFF, on ? C_TEXT : C_OFF_TEXT)
      i += 1
    end
    button(back_slot, back_label, C_BACK, C_TEXT) if menu.cancellable?
    @gfx.draw_rect(slot_x(cursor) - 1, slot_y(cursor) - 1, @bw + 2, @bh + 2, C_CURSOR)
  end

  # The slot at screen point (px, py), or nil.
  def slot_at(px, py)
    i = 0
    while i < SLOTS
      x = slot_x(i)
      y = slot_y(i)
      return i if px >= x && px < x + @bw && py >= y && py < y + @bh
      i += 1
    end
    nil
  end

  private

  def button(i, label, fill, fg)
    @gfx.draw_button(slot_x(i), slot_y(i), @bw, @bh, label, fill, fg)
  end

  def slot_x(i) = @x + (i & 1) * (@bw + GAP)
  def slot_y(i) = @y + (i >> 1) * (@bh + GAP)
end

# The monsters over the view: each group's picture (from the strip baked
# by tools/bake_monsters.rb), twice its size, and a list of the groups.
class DtFoeView
  SIZE = 32             # a picture in the strip
  SCALE = 2
  LINE_H = 14
  C_TEXT = 0xFF
  C_BOX = 0x49

  def initialize(gfx, x, y, w, h, path, count)
    @gfx = gfx
    @x = x
    @y = y
    @w = w
    @h = h
    @strip = SpriteImage.new(gfx, width: SIZE * count, height: SIZE,
                             transparent_color: 0x01, use_transparent: true)
    @strip.load_bmp(path)
  end

  def draw(groups)
    shown = groups.select { |g| g.living > 0 }
    return if shown.empty?
    g = @gfx
    box_h = 4 + LINE_H * shown.length
    g.fill_rect(@x + 1, @y + 1, @w - 2, box_h, FmrbGfx::BLACK)
    g.draw_line(@x + 1, @y + box_h + 1, @x + @w - 2, @y + box_h + 1, C_BOX)
    span = @w / shown.length
    size = SIZE * SCALE
    top = @y + @h - size - 16
    i = 0
    while i < shown.length
      grp = shown[i]
      g.draw_text(@x + 6, @y + 3 + i * LINE_H, "#{grp.name}  #{grp.living}", C_TEXT)
      dx = @x + span * i + (span - size) / 2
      g.draw_tile_scaled_raw(@strip.id, grp.sprite * SIZE, 0, SIZE, SIZE, dx, top, SCALE, 0, 0, 0, 0)
      i += 1
    end
  end
end
