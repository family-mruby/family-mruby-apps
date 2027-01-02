# Mahjong Kuzushi: a pile of 144 mahjong tiles to take down, two of a kind at a
# time. A tile can go when nothing lies on it and its left or right is free.
#
# The pile and its rules are lib/mk_board.rb (no drawing), its shape
# data/turtle.txt, the sounds lib/mk_sound.rb and sounds/, the gamepad lib/pad_keys.rb. The
# tiles' pictures are those of apps/mahjong. The screen (640x360) is drawn
# again only when something on it changed; the frames round tiles (the one
# picked, the cursor, a hint) are sprites over it.
#
# Mouse: click a tile, then its like; the buttons at the right.
# Keys: arrows move the cursor, Enter, Z or Space picks, U or X undoes, H shows
# two that go, D darkens the tiles that cannot go, M the sound, Esc the menu.

MK_DIR = ((FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("mahjong_kuzushi")) || "/app/usr/mahjong_kuzushi") + "/"
require MK_DIR + "lib/mk_board"
require MK_DIR + "lib/mk_sound"
require MK_DIR + "lib/pad_keys"

class MahjongKuzushiApp < FmrbApp
  TICK = 33                  # ms, while something moves or sounds
  REST = 100                 # and when nothing does
  TW = 24                    # a tile on the pile
  TH = 30
  CELL_H = 32                # in the sheet: its own thickness, the last rows, is
  FACE_H = 29                # left off, as the pile has one of its own
  UP = 5                     # a tile's thickness: a level up is so far left and up
  BIG_W = 42                 # a tile in the panel
  BIG_H = 56
  KEY = 0xE3                 # the sheets' see-through colour
  PANEL_X = 484
  OFF = -100
  TABLE = 0x08
  TABLE_LINE = 0x0C
  EDGE = 0x49
  # a tile's sides from the face down, ivory then bamboo: [below, at the right]
  SIDES = [[0xDA, 0xB6], [0xDA, 0xB6], [0xD1, 0xAD], [0xD1, 0xAD]]
  SIDES_DARK = [[0x6D, 0x49], [0x6D, 0x49], [0x69, 0x44], [0x69, 0x44]]
  INK = 0xFF
  DIM = 0xB6
  GOLD = 0xFC
  HINT_MS = 2500
  SPARK_MS = 260
  # the flowers' and seasons' letters and colours
  GARDEN = [["梅", 0xC2], ["蘭", 0x83], ["菊", 0xD0], ["竹", 0x10], ["春", 0xC6], ["夏", 0x10], ["秋", 0xC8], ["冬", 0x13]]

  def on_create
    @ja = FmrbI18n.lang == "ja"
    @river = sheet("tiles_river", 240, 128)
    @dark = sheet("tiles_dark", 240, 128)
    @hand = sheet("tiles_hand", 420, 224)
    @board = MkBoard.new(File.open(MK_DIR + "data/turtle.txt", "r") { |f| f.read })
    @ox = (PANEL_X - @board.width * TW / 2) / 2 + UP * 3 / 2
    @oy = (@user_area_height - @board.height * TH / 2) / 2 + UP * 3 / 2
    @body = body(SIDES)
    @body_dark = body(SIDES_DARK)
    frames
    set = app_settings
    @light = set["light"] == true
    @best = set["best"].to_i             # seconds, 0: none
    v = set["sound"]                      # true or false before 0.2.0
    v = v == false ? 0 : MkSound::MOST unless v.is_a?(Integer)
    @sound = MkSound.new(self, @gfx, MK_DIR, v.clamp(0, MkSound::MOST))
    @piles = rand(MkSound::TUNES.size)   # counts up, for the tunes to take turns
    @pad = PadKeys.new(self)
    @buttons = [[:hint, "ヒント", "Hint", "H"], [:undo, "1手戻す", "Undo", "U"], [:light, "明暗", "Light", "D"], [:menu, "メニュー", "Menu", "Esc"]]
    @menu = nil                # the lines of the box that is open: [what, words]
    @at = 0                    # the one pointed at
    @by_keys = false           # the cursor is on the screen
    new_pile
  end

  def on_destroy
    @sound.silence if @sound
  end

  def sheet(name, w, h)
    f = MK_DIR + "data/" + name + ".png"
    raise "no room to copy #{name}.png (storage full?)" unless @gfx.sync_file(f)
    i = SpriteImage.new(@gfx, width: w, height: h, transparent_color: KEY, use_transparent: true)
    i.load_bmp(f)
    i
  end

  # What lies under a face: the tile's sides, going off to the lower right, and
  # the edge round the face.
  def body(sides)
    i = SpriteImage.new(@gfx, width: TW + UP, height: TH + UP, transparent_color: KEY, use_transparent: true)
    i.draw do |g|
      g.fill_rect(0, 0, TW + UP, TH + UP, KEY)
      d = UP
      while d >= 0
        below, right = d == 0 || d == UP ? [EDGE, EDGE] : sides[d - 1]
        g.fill_rect(d + 1, d, TW - 2, TH, below)
        g.fill_rect(d, d + 1, TW, TH - 2, below)
        g.draw_line(d + TW - 1, d + 1, d + TW - 1, d + TH - 2, right)
        d -= 1
      end
    end
    i
  end

  # The frames over the tiles.
  def frames
    @picked_s = frame(GOLD, 5)
    @cursor_s = frame(0xE0, 6)
    @hint_s = [frame(0x1F, 4), frame(0x1F, 4)]
    @spark_s = [frame(INK, 7), frame(INK, 7)]
  end

  def frame(color, z)
    i = SpriteImage.new(@gfx, width: TW + 4, height: TH + 4, transparent_color: KEY, use_transparent: true)
    i.draw do |g|
      g.fill_rect(0, 0, TW + 4, TH + 4, KEY)
      g.draw_rect(0, 0, TW + 4, TH + 4, 0x24)
      g.draw_rect(1, 1, TW + 2, TH + 2, color)
      g.draw_rect(2, 2, TW, TH, color)
    end
    SpriteInstance.new(@gfx, i, x: OFF, y: OFF, z: z)
  end

  # ---- the game -----------------------------------------------------------

  def new_pile
    @board.deal
    @picked = nil
    @hint = nil
    @hint_n = 0                # which of the possible moves the next hint shows
    @spark_t = 0
    @helped = false            # a hint or a shuffle: no record
    @played = 0                # ms, without the time in the menu
    @since = Machine.board_millis
    @shown_s = -1
    @cursor = @board.top { |i| @board.open?(i) }
    close_menu
    draw_all
    @piles += 1
    @sound.tune(@piles)
    GC.start
  end

  def seconds = (@played + (@menu ? 0 : Machine.board_millis - @since)) / 1000

  # A tile is chosen: the first of two, its like, or another instead.
  def pick(i)
    unhint
    unless @board.free?(i)
      @sound.se(:no)
      return
    end
    if @picked == i
      @picked = nil
      @sound.se(:undo)
    elsif @picked && @board.match?(@picked, i)
      a = @picked
      @picked = nil
      @board.take(a, i)
      @sound.se(:take)
      spark(a, i)
      after_change
      return
    else
      @picked = i
      @sound.se(:pick)
    end
    draw_picked
  end

  # The pile is another one: shows it, and says so when it is done or stuck.
  def after_change
    @cursor = near(@cursor) unless @cursor && @board.open?(@cursor)
    draw_all
    if @board.rest == 0
      win
    elsif @board.stuck?
      @sound.se(:stuck)
      open_menu(:stuck)
    end
  end

  def win
    s = seconds
    @was_best = @best
    if !@helped && (@best == 0 || s < @best)
      @best = s
      save_app_settings({ "best" => s })
    end
    @sound.se(:win)
    open_menu(:win)
  end

  def undo
    unhint
    back = @board.undo
    return @sound.se(:no) unless back
    @picked = nil
    @sound.se(:undo)
    @cursor = back[0] || near(@cursor)
    draw_all
  end

  def shuffle
    unhint
    @picked = nil
    if @board.shuffle
      @helped = true
      @sound.se(:mix)
      close_menu
      after_change
    else
      @sound.se(:no)
      @note = say("並べ直せない形です。戻してください", "No order works. Undo instead")
      draw_menu
    end
  end

  # Two that go; again: another two.
  def hint
    m = @board.moves
    return if m.empty?
    k = @hint_n % (m.size / 2) * 2
    @hint_n += 1
    @helped = true
    @hint = [m[k], m[k + 1]]
    @hint_t = Machine.board_millis
    @sound.se(:hint)
    @hint.each_with_index { |t, i| @hint_s[i].move(px(t) - 2, py(t) - 2) }
    @gfx.present
  end

  def unhint
    return unless @hint
    @hint = nil
    @hint_s.each { |s| s.move(OFF, OFF) }
  end

  def spark(a, b)
    @hint_n = 0
    @spark_t = Machine.board_millis
    @spark_s[0].move(px(a) - 2, py(a) - 2)
    @spark_s[1].move(px(b) - 2, py(b) - 2)
  end

  def light
    @light = !@light
    save_app_settings({ "light" => @light })
    @sound.se(:move)
    draw_all
  end

  def turn_sound
    @sound.level = @sound.level == 0 ? MkSound::MOST : @sound.level - 1
    save_app_settings({ "sound" => @sound.level })
    @sound.se(:pick)
  end

  # ---- where things are ---------------------------------------------------

  def px(i) = @ox + @board.xs[i] * TW / 2 - @board.zs[i] * UP
  def py(i) = @oy + @board.ys[i] * TH / 2 - @board.zs[i] * UP

  def tile_at(x, y)
    @board.top { |i| x >= px(i) && x < px(i) + TW && y >= py(i) && y < py(i) + TH }
  end

  # The open tile nearest to where tile i is or was.
  def near(i)
    best = nil
    low = 0
    k = 0
    while k < @board.size
      if @board.open?(k)
        d = i ? (px(k) - px(i)).abs + (py(k) - py(i)).abs : 0
        if best.nil? || d < low
          best = k
          low = d
        end
      end
      k += 1
    end
    best
  end

  # The cursor to the next open tile that way.
  def go(dx, dy)
    unless @by_keys
      @by_keys = true          # first it only shows where it is
      return draw_cursor
    end
    return unless @cursor
    best = nil
    low = 0
    k = 0
    while k < @board.size
      if k != @cursor && @board.open?(k)
        ax = px(k) - px(@cursor)
        ay = py(k) - py(@cursor)
        ahead = ax * dx + ay * dy
        aside = (ax * dy).abs + (ay * dx).abs
        if ahead > 6 && aside < ahead * 3 + 20
          c = ahead + aside * 2
          if best.nil? || c < low
            best = k
            low = c
          end
        end
      end
      k += 1
    end
    return unless best
    @cursor = best
    @sound.se(:move)
    draw_cursor
  end

  def button_y(i) = 222 + i * 32

  def button_at(x, y)
    return nil if x < PANEL_X + 8 || x >= PANEL_X + 148
    @buttons.each_index { |i| return @buttons[i][0] if y >= button_y(i) && y < button_y(i) + 26 }
    nil
  end

  # ---- input --------------------------------------------------------------

  def on_event(ev)
    case ev[:type]
    when :mouse_down
      click(ev[:x], ev[:y]) if ev[:button] == 1
    when :mouse_move
      point(ev[:x], ev[:y]) if @menu
    when :key_down
      key(ev[:scancode])
    when :key_up, :mouse_up
      nil
    else
      @pad.event(ev)
    end
  end

  # The key a gamepad's button is (PadKeys asks).
  def pad_key(b)
    case b
    when FmrbConst::GP_CIRCLE then FmrbConst::KEY_ENTER
    when FmrbConst::GP_CROSS then @menu ? FmrbConst::KEY_ESC : FmrbConst::KEY_U
    when FmrbConst::GP_TRIANGLE then FmrbConst::KEY_H
    when FmrbConst::GP_SQUARE then FmrbConst::KEY_D
    when FmrbConst::GP_START then FmrbConst::KEY_ESC
    end
  end

  def click(x, y)
    if @menu
      point(x, y)
      i = line_at(x, y)
      return i ? choose(@menu[i][0]) : nil
    end
    if @by_keys
      @by_keys = false
      draw_cursor
    end
    b = button_at(x, y)
    return choose(b) if b
    i = tile_at(x, y)
    return pick(i) if i
    return unless @picked
    @picked = nil
    draw_picked
  end

  def key(sc)
    return key_in_menu(sc) if @menu
    case sc
    when FmrbConst::KEY_LEFT then go(-1, 0)
    when FmrbConst::KEY_RIGHT then go(1, 0)
    when FmrbConst::KEY_UP then go(0, -1)
    when FmrbConst::KEY_DOWN then go(0, 1)
    when FmrbConst::KEY_ENTER, FmrbConst::KEY_Z, FmrbConst::KEY_SPACE
      if @by_keys then pick(@cursor) if @cursor
      else go(0, 0)
      end
    when FmrbConst::KEY_U, FmrbConst::KEY_X, FmrbConst::KEY_BACKSPACE then choose(:undo)
    when FmrbConst::KEY_H then choose(:hint)
    when FmrbConst::KEY_D then choose(:light)
    when FmrbConst::KEY_M then turn_sound
    when FmrbConst::KEY_ESC, FmrbConst::KEY_P then choose(:menu)
    end
  end

  def key_in_menu(sc)
    case sc
    when FmrbConst::KEY_UP then point_to((@at - 1) % @menu.size)
    when FmrbConst::KEY_DOWN then point_to((@at + 1) % @menu.size)
    when FmrbConst::KEY_ENTER, FmrbConst::KEY_Z, FmrbConst::KEY_SPACE then choose(@menu[@at][0])
    when FmrbConst::KEY_ESC, FmrbConst::KEY_P then choose(:go_on) if @menu_kind == :menu
    end
  end

  def choose(what)
    case what
    when :hint then hint
    when :undo
      close_menu if @menu
      undo
    when :light then light
    when :menu then open_menu(:menu)
    when :go_on
      close_menu
      draw_all
    when :mix then shuffle
    when :new
      @sound.se(:mix)
      new_pile
    when :sound
      turn_sound
      menu_lines
      draw_menu
    when :quit then stop
    end
  end

  # ---- the box in the middle ----------------------------------------------

  def open_menu(kind)
    unless @menu
      @played += Machine.board_millis - @since
    end
    unhint
    # the frames lie over the box as well; draw_all brings them back
    [@cursor_s, @picked_s, *@spark_s].each { |s| s.move(OFF, OFF) }
    @menu_kind = kind
    @note = nil
    @at = 0
    menu_lines
    draw_menu
  end

  def menu_lines
    snd = [:sound, [say("音: なし", "Sound: off"), say("音: 効果音だけ", "Sound: effects"), say("音: 曲と効果音", "Sound: music too")][@sound.level]]
    new = [:new, say("新しい山", "New pile")]
    mix = [:mix, say("残りを混ぜ直す", "Shuffle the rest")]
    quit = [:quit, say("やめる", "Quit")]
    @menu = case @menu_kind
            when :win then [new, quit]
            when :stuck then [[:undo, say("1手戻す", "Undo")], mix, new]
            else [[:go_on, say("つづける", "Go on")], mix, new, snd, quit]
            end
  end

  def close_menu
    @since = Machine.board_millis if @menu
    @menu = nil
  end

  MENU_W = 260
  def menu_x = (PANEL_X - MENU_W) / 2
  def menu_h = 64 + @menu.size * 24
  def menu_y = (@user_area_height - menu_h) / 2

  def line_at(x, y)
    return nil if x < menu_x || x >= menu_x + MENU_W
    i = (y - menu_y - 54) / 24
    i >= 0 && i < @menu.size ? i : nil
  end

  def point(x, y)
    i = line_at(x, y)
    point_to(i) if i && i != @at
  end

  def point_to(i)
    @at = i
    @sound.se(:move)
    draw_menu
  end

  def draw_menu
    x = menu_x
    y = menu_y
    g = @gfx
    g.fill_rect(x + 4, y + 4, MENU_W, menu_h, 0x00)
    g.fill_rect(x, y, MENU_W, menu_h, 0x44)
    g.draw_rect(x, y, MENU_W, menu_h, GOLD)
    g.draw_rect(x + 2, y + 2, MENU_W - 4, menu_h - 4, 0x88)
    head, word = case @menu_kind
                 when :win then [say("全部取れました！", "All gone!"), won]
                 when :stuck then [say("手詰まり", "Stuck"), say("取れる組がありません", "No two tiles can go")]
                 else [say("麻雀くずし", "Mahjong Kuzushi"), ""]
                 end
    middle(x, MENU_W, y + 10, head, GOLD, 16)
    middle(x, MENU_W, y + 32, @note || word, INK)
    i = 0
    while i < @menu.size
      ly = y + 54 + i * 24
      g.fill_rect(x + 24, ly, MENU_W - 48, 20, 0x88) if i == @at
      middle(x, MENU_W, ly + 4, @menu[i][1], i == @at ? GOLD : INK)
      i += 1
    end
    g.present
  end

  def won
    t = say("時間 ", "Time ") + clock(seconds)
    return t + say("（ヒント・混ぜ直しあり）", " (with help)") if @helped
    return t + say("  新記録！", "  a record!") if @was_best == 0 || seconds < @was_best
    t + say("  最短 ", "  best ") + clock(@best)
  end

  # ---- drawing ------------------------------------------------------------

  def say(ja, en) = @ja ? ja : en

  def clock(s) = "#{s / 60}:#{s % 60 < 10 ? "0" : ""}#{s % 60}"

  def text(x, y, t, color, size = 12)
    if @ja
      @gfx.set_font(:ja, size)
    else
      @gfx.set_font(:default)
      y += 2
    end
    @gfx.draw_text(x, y, t, color)
  end

  def middle(x, w, y, t, color, size = 12)
    n = 0
    half = @ja ? size / 2 : 6
    t.each_char { |c| n += c.bytesize > 1 ? half * 2 : half }
    text(x + (w - n) / 2, y, t, color, size)
  end

  def draw_all
    g = @gfx
    g.fill_rect(0, 0, @user_area_width, @user_area_height, TABLE)
    g.draw_rect(4, 4, PANEL_X - 8, @user_area_height - 8, TABLE_LINE)
    i = 0
    while i < @board.size
      tile(i) if @board.there?(i)
      i += 1
    end
    draw_panel
    @picked_s.move(@picked ? px(@picked) - 2 : OFF, @picked ? py(@picked) - 2 : OFF)
    place_cursor
    g.present
  end

  def tile(i)
    x = px(i)
    y = py(i)
    dark = @light && !@board.free?(i)
    sheet = (dark ? @dark : @river).id
    k = @board.kinds[i]
    @gfx.draw_tile((dark ? @body_dark : @body).id, 0, 0, TW + UP, TH + UP, dst_x: x, dst_y: y)
    if k < MkBoard::FLOWER
      @gfx.draw_tile(sheet, k % 10 * TW, k / 10 * CELL_H, TW, FACE_H, dst_x: x, dst_y: y)
    else
      @gfx.draw_tile(sheet, 4 * TW, 3 * CELL_H, TW, FACE_H, dst_x: x, dst_y: y)
      garden(k, x, y, TW, 12, dark)
    end
  end

  # A flower's or a season's face, on a blank tile w wide.
  def garden(kind, x, y, w, size, dark = false)
    letter, color = GARDEN[kind - MkBoard::FLOWER]
    color = (color >> 1) & 0x6D if dark       # each of red, green and blue halved
    g = @gfx
    n = (kind - MkBoard::FLOWER) % 4 + 1
    u = w / 12                                    # a petal
    cx = x + w / 2
    cy = y + w * 11 / 12
    if kind < MkBoard::SEASON
      g.fill_circle(cx - u * 2, cy, u + 1, color)
      g.fill_circle(cx + u * 2, cy, u + 1, color)
      g.fill_circle(cx, cy - u * 2, u + 1, color)
      g.fill_circle(cx, cy + u * 2, u + 1, color)
      g.fill_circle(cx, cy, u, dark ? 0x6C : GOLD)
    else
      g.fill_rect(x + u * 2, cy - u * 2, w - u * 4, u * 4, color)
      n.times { |i| g.fill_rect(cx - n * u * 3 / 2 + i * u * 3 + u / 2, cy - u, u * 2, u * 2, dark ? 0x92 : INK) }
    end
    g.set_font(:ja, size)
    g.draw_text(cx - size / 2, y + (w > TW ? 8 : 3), letter, color)
  end

  def draw_panel
    g = @gfx
    x = PANEL_X
    g.fill_rect(x, 0, @user_area_width - x, @user_area_height, 0x24)
    g.draw_line(x, 0, x, @user_area_height, 0x49)
    middle(x, 156, 12, say("麻雀くずし", "Mahjong Kuzushi"), GOLD, 16)
    text(x + 12, 40, say("時間", "Time"), DIM)
    draw_time
    text(x + 12, 58, say("最短", "Best"), DIM)
    text(x + 84, 58, @best > 0 ? clock(@best) : "-", INK)
    text(x + 12, 76, say("残り", "Tiles"), DIM)
    text(x + 84, 76, @board.rest.to_s, INK)
    if @light
      text(x + 12, 94, say("取れる組", "Moves"), DIM)
      text(x + 84, 94, (@board.moves.size / 2).to_s, INK)
    end
    draw_big
    i = 0
    while i < @buttons.size
      b = @buttons[i]
      y = button_y(i)
      g.fill_rect(x + 8, y, 140, 26, b[0] == :light && @light ? 0x88 : 0x44)
      g.draw_rect(x + 8, y, 140, 26, 0x8C)
      text(x + 18, y + 7, say(b[1], b[2]), INK)
      text(x + 120, y + 7, b[3], DIM)
      i += 1
    end
  end

  # The tile picked, large.
  def draw_big
    x = PANEL_X + 57
    y = 142
    @gfx.fill_rect(PANEL_X + 40, y - 12, 80, 84, 0x24)
    return @gfx.draw_rect(x, y, BIG_W, BIG_H, 0x49) unless @picked
    k = @board.kinds[@picked]
    if k < MkBoard::FLOWER
      @gfx.draw_tile(@hand.id, k % 10 * BIG_W, k / 10 * BIG_H, BIG_W, BIG_H, dst_x: x, dst_y: y)
    else
      @gfx.draw_tile(@hand.id, 4 * BIG_W, 3 * BIG_H, BIG_W, BIG_H, dst_x: x, dst_y: y)
      garden(k, x, y, BIG_W, 16)
    end
  end

  def draw_time
    @shown_s = seconds
    @gfx.fill_rect(PANEL_X + 84, 38, 60, 16, 0x24)
    text(PANEL_X + 84, 40, clock(@shown_s), INK)
  end

  def draw_picked
    @picked_s.move(@picked ? px(@picked) - 2 : OFF, @picked ? py(@picked) - 2 : OFF)
    draw_big
    place_cursor
    @gfx.present
  end

  def place_cursor
    if @by_keys && @cursor
      @cursor_s.move(px(@cursor) - 2, py(@cursor) - 2)
    else
      @cursor_s.move(OFF, OFF)
    end
  end

  def draw_cursor
    place_cursor
    @gfx.present
  end

  # ---- time passes --------------------------------------------------------

  def on_update
    now = Machine.board_millis
    @sound.tick
    shown = false
    if @hint
      if now - @hint_t > HINT_MS
        unhint
      else
        on = (now - @hint_t) / 200 % 2 == 0
        @hint_s.each { |s| s.visible = on }
      end
      shown = true
    end
    if @spark_t > 0
      if now - @spark_t > SPARK_MS
        @spark_t = 0
        @spark_s.each { |s| s.move(OFF, OFF) }
      else
        on = (now - @spark_t) / 66 % 2 == 0
        @spark_s.each { |s| s.visible = on }
      end
      shown = true
    end
    if @menu.nil? && seconds != @shown_s
      draw_time
      shown = true
    end
    @gfx.present if shown
    @hint || @spark_t > 0 || @sound.busy? ? TICK : REST
  end
end
