# dungeon_tale: a first-person dungeon crawl.
#
# This file is the app: the screen layout and the input. The engine is in
# engine/, and the scenario (words, floors, events, monsters, pictures) in
# scenario/.
DT_ROOT = "/app/usr/dungeon_tale/"
%w[layout floor party battle camp town shop save dsl event game scenario view ui].each do |name|
  require DT_ROOT + "engine/" + name
end

class DungeonTaleApp < FmrbApp
  # Layout (426x240, fullscreen).
  VIEW_X = 4
  VIEW_Y = 4
  VIEW_W = DtLayout::VIEW_W               # the looks are baked for this size
  VIEW_H = DtLayout::VIEW_H
  MSG_Y = 176
  MSG_H = 60
  LINE_H = 14
  PANEL_X = 262
  PANEL_W = 160
  PANEL_Y = 38                            # below the floor's name
  MAP_CELLS = 9
  MAP_CELL = 14
  PAD_Y = 172
  PAD_H = 240 - PAD_Y - 2
  BTN_W = 48
  BTN_H = 30
  BTN_GAP = 4
  ASK_W = 74

  STEP_MS = 550                           # between a battle's actions
  WAIT_MS = 100                           # how soon a new round is noticed
  IDLE_MS = 1000

  C_TEXT = 0xFF
  C_DIM = 0x92
  C_BOX = 0x49
  C_PAD = 0x25
  C_ICON = 0xFF
  C_YES = 0x2D
  C_NO = 0x49

  # The walking pad: id, column, row. :camp and :search have words. The
  # panel above it (map or party) switches when touched.
  PAD = [[:left, 0, 0], [:forward, 1, 0], [:right, 2, 0],
         [:camp, 0, 1], [:back, 1, 1], [:search, 2, 1]]

  def on_create
    @gfx.set_font(:ja, 12)
    sc = DtScenario.new(DT_ROOT + "scenario/", FmrbApp.language)
    @game = DtGame.new(sc, DtSave.new("/home/" + app_handle_name + ".save.json"))
    @view = DtView.new(@gfx, VIEW_X, VIEW_Y, DtLayout.new(VIEW_W, VIEW_H))
    @town = SpriteImage.new(@gfx, width: VIEW_W, height: VIEW_H)
    @town.load_bmp(sc.gfx("town.png"))
    @look = nil
    @foes = DtFoeView.new(@gfx, VIEW_X, VIEW_Y, VIEW_W, VIEW_H,
                          sc.gfx("monsters.png"), sc.sprite_count)
    map_x = PANEL_X + (PANEL_W - MAP_CELLS * MAP_CELL) / 2
    @minimap = DtMinimap.new(@gfx, map_x, PANEL_Y, MAP_CELLS, MAP_CELL)
    tags = {"poison" => sc.text("st_tag_poison"), "sleep" => sc.text("st_tag_sleep")}
    @party_panel = DtPartyPanel.new(@gfx, PANEL_X, PANEL_Y, PANEL_W, tags)
    @show_party = false
    @menu_pad = DtMenuPad.new(@gfx, PANEL_X, PAD_Y, PANEL_W, PAD_H)
    @menu_labels = nil                    # the menu the cursor belongs to
    @next_step = 0
    @cursor = 0
    @pad_hits = FmrbUI::HitAreas.new
    PAD.each { |id, col, row| @pad_hits.add(id, pad_x(col), pad_y(row), BTN_W, BTN_H) }
    @pad_hits.add(:panel, PANEL_X, PANEL_Y, PANEL_W, PAD_Y - PANEL_Y - BTN_GAP)
    @ask_hits = FmrbUI::HitAreas.new
    @ask_hits.add(:yes, ask_x(0), PAD_Y, ASK_W, BTN_H)
    @ask_hits.add(:no, ask_x(1), PAD_Y, ASK_W, BTN_H)
    @words = {}
    ["yes", "no", "next", "back", "camp", "search", "over"].each { |k| @words[k] = sc.text(k) }
    @game.start
    clear_user_area(FmrbGfx::BLACK)
    draw_all
  end

  # A battle's actions are shown one every STEP_MS.
  def on_update
    return @game.battle ? WAIT_MS : IDLE_MS unless @game.busy?
    now = Machine.board_millis
    if now >= @next_step
      @game.tick
      draw_all
      @next_step = now + STEP_MS
    end
    WAIT_MS
  end

  def on_event(ev)
    case ev[:type]
    when :key_down then key(ev[:scancode])
    when :mouse_up then touch(ev[:x], ev[:y]) if ev[:button] == 1
    end
  end

  private

  # ---- input ----

  def key(code)
    return if @game.busy?
    case @game.mode
    when DtGame::OVER then restart
    when DtGame::WAIT
      case code
      when FmrbConst::KEY_ENTER, FmrbConst::KEY_SPACE, FmrbConst::KEY_DOWN then act(:next)
      end
    when DtGame::ASK
      case code
      when FmrbConst::KEY_Y, FmrbConst::KEY_ENTER then act(:yes)
      when FmrbConst::KEY_N, FmrbConst::KEY_ESC then act(:no)
      end
    when DtGame::WALK
      case code
      when FmrbConst::KEY_UP, FmrbConst::KEY_W then act(:forward)
      when FmrbConst::KEY_DOWN, FmrbConst::KEY_S then act(:back)
      when FmrbConst::KEY_LEFT, FmrbConst::KEY_A then act(:left)
      when FmrbConst::KEY_RIGHT, FmrbConst::KEY_D then act(:right)
      when FmrbConst::KEY_C then act(:camp)
      when FmrbConst::KEY_F, FmrbConst::KEY_ENTER, FmrbConst::KEY_SPACE then act(:search)
      when FmrbConst::KEY_P, FmrbConst::KEY_TAB then act(:panel)
      end
    else
      menu_key(code)
    end
  end

  # A menu's keys: arrows move the cursor, Enter picks, Esc goes back,
  # 1-6 pick a slot at once.
  def menu_key(code)
    case code
    when FmrbConst::KEY_LEFT, FmrbConst::KEY_RIGHT then move_cursor(@cursor ^ 1)
    when FmrbConst::KEY_UP then move_cursor(@cursor - 2)
    when FmrbConst::KEY_DOWN then move_cursor(@cursor + 2)
    when FmrbConst::KEY_ENTER, FmrbConst::KEY_SPACE then pick(@cursor)
    when FmrbConst::KEY_ESC, FmrbConst::KEY_BACKSPACE
      menu = @game.menu
      pick(@menu_pad.back_slot) if menu && menu.cancellable?
    else
      n = code - FmrbConst::KEY_1
      pick(n) if n >= 0 && n < DtMenuPad::SLOTS
    end
  end

  def touch(x, y)
    return if @game.busy?
    case @game.mode
    when DtGame::OVER then restart
    when DtGame::WAIT then act(:next)      # anywhere
    when DtGame::ASK then act(@ask_hits.id_at(x, y))
    when DtGame::WALK then act(@pad_hits.id_at(x, y))
    else
      slot = @menu_pad.slot_at(x, y)
      pick(slot) if slot
    end
  end

  def act(action)
    case action
    when :forward then @game.walk(0)
    when :back then @game.walk(2)
    when :left then @game.turn(-1)
    when :right then @game.turn(1)
    when :yes then @game.answer(true)
    when :no then @game.answer(false)
    when :next then @game.proceed
    when :camp then @game.open_camp
    when :search then @game.search
    when :panel then @show_party = !@show_party
    else return
    end
    draw_all
  end

  # Slot of the menu pad: an option, or "back".
  def pick(slot)
    menu = @game.menu
    return unless menu
    @cursor = slot
    if slot == @menu_pad.back_slot && menu.cancellable?
      @game.cancel
    else
      @game.choose(slot)
    end
    draw_all
  end

  def move_cursor(slot)
    @cursor = slot if slot >= 0 && slot < DtMenuPad::SLOTS
    draw_all
  end

  def restart
    @game.start
    draw_all
  end

  # ---- drawing ----

  def draw_all
    mode = @game.mode
    draw_view(mode)
    draw_messages
    draw_status
    draw_panel(mode)
    # One pixel more around: the menu's cursor is drawn just outside a button.
    @gfx.fill_rect(PANEL_X - 1, PAD_Y - 1, PANEL_W + 2, 241 - PAD_Y, FmrbGfx::BLACK)
    case mode
    when DtGame::WALK then draw_pad
    when DtGame::ASK then draw_ask
    when DtGame::WAIT
      @gfx.draw_button(ask_x(1), PAD_Y, ASK_W, BTN_H, @words["next"], C_YES, C_TEXT)
    when DtGame::OVER then @gfx.draw_text(PANEL_X + 4, PAD_Y + 4, @words["over"], C_DIM)
    else draw_menu
    end
    @gfx.present
  end

  def draw_view(mode)
    if mode == DtGame::TOWN
      @gfx.draw_tile_raw(@town.id, 0, 0, VIEW_W, VIEW_H, VIEW_X, VIEW_Y)
      return
    end
    party = @game.party
    if @game.look != @look
      @look = @game.look
      @view.use_look(@game.scenario.gfx("look_" + @look + ".png"))
    end
    if @game.dark?
      @gfx.fill_rect(VIEW_X, VIEW_Y, VIEW_W, VIEW_H, FmrbGfx::BLACK)
      @gfx.draw_rect(VIEW_X, VIEW_Y, VIEW_W, VIEW_H, C_BOX)
    else
      @view.draw(@game.floor, party.x, party.y, party.dir)
    end
    @foes.draw(@game.battle.groups) if @game.battle
  end

  def draw_panel(mode)
    if mode == DtGame::WALK && !@show_party
      @gfx.fill_rect(PANEL_X, PANEL_Y, PANEL_W, PAD_Y - PANEL_Y, FmrbGfx::BLACK)
      @minimap.draw(@game.floor, @game.party)
    else
      menu = @game.menu
      @party_panel.draw(@game.party, menu ? menu.actor : nil)
    end
  end

  def draw_menu
    menu = @game.menu
    return unless menu
    unless menu.labels.equal?(@menu_labels)   # a new question: cursor to its first choice
      @menu_labels = menu.labels
      @cursor = 0
      @cursor += 1 while @cursor < menu.labels.length - 1 && !menu.enabled?(@cursor)
    end
    @menu_pad.draw(menu, @cursor, @words["back"])
  end

  def draw_messages
    lines = @game.messages
    @gfx.fill_rect(VIEW_X, MSG_Y, VIEW_W, MSG_H, FmrbGfx::BLACK)
    @gfx.draw_rect(VIEW_X, MSG_Y, VIEW_W, MSG_H, C_BOX)
    i = 0
    while i < lines.length
      color = i == lines.length - 1 ? C_TEXT : C_DIM
      @gfx.draw_text(VIEW_X + 6, MSG_Y + 3 + i * LINE_H, lines[i], color)
      i += 1
    end
  end

  def draw_status
    party = @game.party
    @gfx.fill_rect(PANEL_X, VIEW_Y, PANEL_W, 32, FmrbGfx::BLACK)
    @gfx.draw_text(PANEL_X + 4, VIEW_Y + 2, @game.place_name, C_TEXT)
    if @game.floor
      where = "(#{party.x},#{party.y}) #{@game.scenario.direction(party.dir)}"
      @gfx.draw_text(PANEL_X + 4, VIEW_Y + 16, where, C_DIM)
    end
    gold = "#{party.gold} G"
    @gfx.draw_text(PANEL_X + PANEL_W - 4 - @gfx.text_width(gold), VIEW_Y + 16, gold, C_DIM)
  end

  def draw_pad
    PAD.each do |id, col, row|
      x = pad_x(col)
      y = pad_y(row)
      case id
      when :camp, :search then @gfx.draw_button(x, y, BTN_W, BTN_H, @words[id.to_s], C_BOX, C_TEXT)
      else
        @gfx.fill_round_rect(x, y, BTN_W, BTN_H, 4, C_PAD)
        draw_icon(id, x + BTN_W / 2, y + BTN_H / 2)
      end
    end
  end

  def draw_ask
    @gfx.draw_button(ask_x(0), PAD_Y, ASK_W, BTN_H, @words["yes"], C_YES, C_TEXT)
    @gfx.draw_button(ask_x(1), PAD_Y, ASK_W, BTN_H, @words["no"], C_NO, C_TEXT)
  end

  # An arrow for each pad button, centred on (cx, cy).
  def draw_icon(id, cx, cy)
    case id
    when :forward then @gfx.fill_triangle(cx, cy - 8, cx - 8, cy + 6, cx + 8, cy + 6, C_ICON)
    when :back then @gfx.fill_triangle(cx, cy + 8, cx - 8, cy - 6, cx + 8, cy - 6, C_ICON)
    when :left then @gfx.fill_triangle(cx - 9, cy, cx + 5, cy - 8, cx + 5, cy + 8, C_ICON)
    when :right then @gfx.fill_triangle(cx + 9, cy, cx - 5, cy - 8, cx - 5, cy + 8, C_ICON)
    end
  end

  def pad_x(col)
    PANEL_X + (PANEL_W - 3 * BTN_W - 2 * BTN_GAP) / 2 + col * (BTN_W + BTN_GAP)
  end

  def pad_y(row)
    PAD_Y + row * (BTN_H + BTN_GAP)
  end

  def ask_x(col)
    PANEL_X + (PANEL_W - 2 * ASK_W - BTN_GAP) / 2 + col * (ASK_W + BTN_GAP)
  end
end
