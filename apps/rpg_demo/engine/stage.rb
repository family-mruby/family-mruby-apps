# rpg_demo engine: RdStage, what a battle shows -- black ground, the
# monsters' fronts in a row and the party's strengths in boxes along the top.
#
# It borrows the map's canvas (an app has only two extra ones: the map's
# and the message window's): the map sprites are hidden while it is up, and
# the map is stamped afresh after (RdView#restore). The monsters are sprites
# of gfx/monsters.png (64x64 cells) or gfx/big.png (128x128, bosses).
# Its little waits (a flash, a blink) are the event fiber's (io.sleep).
class RdStage
  W = 426
  H = 240
  MON = 64
  BIG = 128
  MON_COLS = 8                   # cells to a row of monsters.png
  GAP = 16
  MON_Y = 78                     # the top of a row of small monsters
  BIG_Y = 50
  BOX_Y = 4                      # the party's boxes
  BOX_W = 100
  BOX_H = 50
  BOX_GAP = 4
  LINE_H = 14
  CHOICE_W = 110                 # what the choice box of monster names takes at the right
  Z = 50                         # in front of every map sprite

  def initialize(gfx, view, io, scenario)
    @gfx = gfx
    @view = view
    @c = view.canvas
    @io = io
    @sc = scenario
    @small = nil
    @big = nil
    @sprites = []
    @members = nil
  end

  def open(foes, members)
    @members = members
    @c.set_viewport(0, 0, W, H)
    flash(FmrbGfx::WHITE)
    flash(FmrbGfx::BLACK)
    flash(FmrbGfx::WHITE)
    @c.fill_rect(0, 0, W, H, FmrbGfx::BLACK)
    draw_party
    place(foes)
    show
  end

  # Monster i was struck: it blinks.
  def foe_hit(i)
    s = @sprites[i]
    n = 0
    while n < 2
      s.visible = false
      show
      @io.sleep(70)
      s.visible = true
      show
      @io.sleep(70)
      n += 1
    end
  end

  def foe_gone(i)
    @sprites[i].visible = false
    show
  end

  # A member was struck: the strengths change and the screen shakes.
  def party_hit
    draw_party
    shake = [4, -4, 3, -3, 0]
    i = 0
    while i < shake.size
      @c.present(shake[i], 0)
      @gfx.present
      @io.sleep(30)
      i += 1
    end
  end

  def show_party
    draw_party
    show
  end

  def close
    i = 0
    while i < @sprites.size
      @sprites[i].destroy
      i += 1
    end
    @sprites = []
    @members = nil
  end

  private

  def show
    @c.present(0, 0)
    @gfx.present
  end

  def flash(color)
    @c.fill_rect(0, 0, W, H, color)
    show
    @io.sleep(50)
  end

  # The monsters in a row across the middle (a big one alone).
  def place(foes)
    if foes.size == 1 && foes[0].kind["big"]
      @big ||= image("big.png")
      cell = foes[0].kind["cell"]
      s = SpriteInstance.new(@c, @big, x: (W - BIG) / 2, y: BIG_Y, z: Z)
      s.source_rect = [cell * BIG, 0, BIG, BIG]
      @sprites << s
      return
    end
    @small ||= image("monsters.png")
    # Three leave the choice box (at the right) no room: they sit left of it.
    room = foes.size >= 3 ? W - CHOICE_W : W
    x = (room - foes.size * MON - (foes.size - 1) * GAP) / 2
    i = 0
    while i < foes.size
      cell = foes[i].kind["cell"]
      s = SpriteInstance.new(@c, @small, x: x, y: MON_Y, z: Z)
      s.source_rect = [(cell % MON_COLS) * MON, (cell / MON_COLS) * MON, MON, MON]
      @sprites << s
      x += MON + GAP
      i += 1
    end
  end

  def image(name)
    path = @sc.gfx(name)
    size = @c.picture_size(path) || raise("rpg_demo: cannot read #{path}")
    img = SpriteImage.new(@c, width: size[0], height: size[1],
                          transparent_color: RdView::KEY, use_transparent: true)
    img.load_bmp(path)
    img
  end

  def draw_party
    @c.set_font(:ja, 12)
    x = (W - @members.size * BOX_W - (@members.size - 1) * BOX_GAP) / 2
    i = 0
    while i < @members.size
      m = @members[i]
      color = !m.alive? ? FmrbGfx::RED : m.hp * 4 <= m.max_hp ? FmrbGfx::YELLOW : FmrbGfx::WHITE
      @c.fill_round_rect(x, BOX_Y, BOX_W, BOX_H, 5, color)
      @c.fill_round_rect(x + 2, BOX_Y + 2, BOX_W - 4, BOX_H - 4, 4, FmrbGfx::BLACK)
      @c.draw_text(x + 8, BOX_Y + 5, m.name, color)
      @c.draw_text(x + 8, BOX_Y + 5 + LINE_H, "HP #{m.hp}", color)
      @c.draw_text(x + 8, BOX_Y + 5 + LINE_H * 2, "MP #{m.mp}", color)
      @c.draw_text(x + 60, BOX_Y + 5, "L#{m.level}", color)
      x += BOX_W + BOX_GAP
      i += 1
    end
  end
end
