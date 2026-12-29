# Nova Front: a turn-based tactics game on a scrolling map.
#
# A logo shows for a moment, then the title. Left alone there, the title
# gives way to the opening: the story a line at a time, then the CPU
# playing itself on a small map (any key goes back). A battle ends with the
# winner's band, then the results (days, units built and lost, bases taken).
# The title screen chooses a battle against the CPU (on either side), two
# players taking turns on one keyboard, or two boards over the network
# (ui/net.rb: one opens a battle, the other takes it from a list). Pick a unit of the side whose turn
# it is, see where it can go, choose a cell, then shoot (choosing the
# target, with a forecast), capture, wait, or step back; build at an empty
# factory; Enter on an empty cell ends the turn. The CPU's turn is shown one
# move at a time. The rules and the CPU live in engine/ and draw nothing;
# ui/sound.rb plays the music and the effects; this file draws and takes
# the keys.
# (where this app is: FmrbApp.app_dir; firmware before it has none: /app/usr/nova_front)
NF_ROOT = (FmrbApp.respond_to?(:app_dir) ? FmrbApp.app_dir : "/app/usr/nova_front") + "/"
%w[json board rules ai].each { |n| require NF_ROOT + "engine/" + n }
require NF_ROOT + "ui/sound"
require NF_ROOT + "ui/net"
require NF_ROOT + "ui/pad_keys"

class NovaFrontApp < FmrbApp
  # @rbs @list: Array[int32]
  # @rbs @busy: Array[bool]

  TILE = 16
  SHEET_COLS = 16
  CURSOR_TILE = 12
  MOVE_MARK = 13
  AIM_MARK = 14
  FLASH_TILE = 15
  UNIT_TILES = [0, 48, 64]   # by owner, + the kind's sprite
  DONE_SHIFT = 32            # + this for a unit that has acted (dimmed)
  ONES_TILES = 112           # + n: the ones digit of health in the corner
  TENS_TILES = 128           # + n: the tens digit, left of the ones
  FOG_MARK = 126             # over a cell the viewer does not see
  BOX1_TILE = 127            # the black box behind one digit
  BOX2_TILE = 143            # ... behind two
  SHEET_ROWS = 9
  VIEW_COLS = 26
  VIEW_ROWS = 13
  VIEW_X = 5                 # (426 - 26 * 16) / 2
  BAR_Y = VIEW_ROWS * TILE
  BAR_H = 240 - BAR_Y
  MARGIN = 2                 # cells kept between the cursor and the view's edge
  REPEAT_WAIT = 250          # ms a held key waits before it repeats
  REPEAT_EVERY = 70          # ms between repeats
  BLINK_MS = 400             # the cursor shows and hides this long each
  BANNER_MS = 1200           # how long "day N, side's turn" stays
  FLASH_MS = 450             # how long a hit flashes
  GLIDE_MS = 70              # a moving unit takes this long a cell
  FRAME_MS = 20
  CPU_LOOK = 500             # ms the CPU's unit shows its range before it moves
  CPU_AFTER = 450            # ms after each CPU move
  CPU_FAST = 4               # a key in the CPU's turn divides the waits by this
  UNSEEN_TIDY = 3            # collect the garbage after this many unseen CPU commands
  NET_DRAW_MS = 500          # how often the network screens are drawn again
  LOGO_MS = 2000             # how long the logo stays at the start
  IDLE_MS = 20000            # the title left alone this long: the opening
  STORY_LINE_MS = 1600       # the opening's story: a line comes every
  STORY_HOLD_MS = 3000       # ... and the whole stays this long before the demo
  DEMO_MAP = 1               # the demo's map (MAP_FILES: the small one)
  DEMO_DAYS = 8              # the demo ends after this many days
  WON_MS = 2500              # the winner's band stays this long before the results
  STORY = ["辺境の惑星ノヴァ。", "その地表を覆う結晶は、星々を渡る船を動かす。",
           "結晶をめぐって、二つの勢力が軍を送り込んだ。",
           "紅晶重工と、蒼星連合。", "いま、惑星の各地で戦いが始まる。"]
  # The logo's letters, 5 x 7 blocks: one Integer per row, the high bit leftmost.
  LOGO_LETTERS = {
    "N" => [17, 25, 21, 19, 17, 17, 17], "O" => [14, 17, 17, 17, 17, 17, 14],
    "V" => [17, 17, 17, 17, 17, 10, 4], "A" => [14, 17, 17, 31, 17, 17, 17],
    "F" => [31, 16, 16, 30, 16, 16, 16], "R" => [30, 17, 17, 30, 20, 18, 17],
    "T" => [31, 4, 4, 4, 4, 4, 4]
  }
  TITLE_ITEMS = ["CPU と対戦（紅晶重工で）", "CPU と対戦（蒼星連合で）", "2人で対戦", "ネット対戦"]
  NET_TITLE = 3              # TITLE_ITEMS' network line
  NET_ITEMS = ["対戦を開く", "対戦に入る", "戻る"]
  SIDE_ITEMS = ["紅晶重工（先手）", "蒼星連合（後手）"]
  MAP_FILES = ["m01", "m02", "m03", "m04"]   # maps/<name>.json, in the order the list shows
  # What two boards must have alike to play each other (NfNet.version).
  NET_FILES = ["engine/board.rb", "engine/rules.rb", "ui/net.rb", "data/terrain.json",
               "data/units.json", "maps/m01.json", "maps/m02.json", "maps/m03.json", "maps/m04.json"]

  C_TEXT = 0xFF
  C_DIM = 0x92
  C_BAR = 0x25
  C_LINE = 0x6E
  C_STAR = 0xFC
  C_BOX = 0x05
  C_PICK = 0x2B
  C_OWNER = [0xDB, 0xED, 0x77]
  # The two sides: Kousho Heavy Industries (red) and the Sousei Union (blue).
  OWNER_NAME = ["中立", "紅晶重工", "蒼星連合"]
  OWNER_SHORT = ["中立", "紅晶", "蒼星"]   # where the bar is narrow

  # The arrow keys, in the order of DX / DY.
  DX = [0, 1, 0, -1]
  DY = [-1, 0, 1, 0]

  def on_create
    FmrbApp.set_cursor_visible(false)      # played with keys only
    @gfx.set_font(:ja, 12)
    @tiles = SpriteImage.new(@gfx, width: SHEET_COLS * TILE, height: SHEET_ROWS * TILE,
                             transparent_color: 0x01, use_transparent: true)
    @tiles.load_bmp(NF_ROOT + "gfx/tiles.png")
    @arrow_keys = [FmrbConst::KEY_UP, FmrbConst::KEY_RIGHT, FmrbConst::KEY_DOWN, FmrbConst::KEY_LEFT]
    @ok_keys = [FmrbConst::KEY_ENTER, FmrbConst::KEY_SPACE, FmrbConst::KEY_Z]
    @back_keys = [FmrbConst::KEY_ESC, FmrbConst::KEY_X, FmrbConst::KEY_BACKSPACE]
    @list = Array.new(VIEW_COLS * 8, 0)    # list_row's: 8 a cell at most
    @busy = Array.new(VIEW_COLS * VIEW_ROWS, false)
    @held = [false, false, false, false]
    @tapped = [false, false, false, false]
    @pad = PadKeys.new(self)
    @by_pad = false             # the last press was the gamepad's: which names the screens show
    @ok_tap = false
    @back_tap = false
    @repeat_at = 0
    @terrain_doc = read_json("data/terrain.json")
    @units_doc = read_json("data/units.json")
    @map_i = 0         # the map chosen (MAP_FILES)
    @map_items = nil   # the map list's lines, read when it first opens
    @title_i = 0       # the title's choice
    @cpu_pick = 0      # what the title chose: the CPU's side, 0 for two players
    @net = nil         # NfNet while a network battle is chosen or played
    @net_host = false  # this board opens the battle (chooses map, fog, side)
    @net_i = 0         # the network menu's choice, the list's, the side's
    @net_draw_at = 0
    @net_note = nil    # a line the network screens show (a refusal)
    @sound = NfSound.new(self, @gfx, NF_ROOT, app_settings["sound"] != false)
    @demo = false      # the opening's CPU-against-CPU battle is on
    show_logo
  end

  # The logo, for a moment at the start.
  def show_logo
    @state = :logo
    @logo_until = Machine.board_millis + LOGO_MS
    @gfx.clear(FmrbGfx::BLACK)
    draw_stars
    draw_logo(76, 4)
    @gfx.set_font(:ja, 16)
    @gfx.draw_text(213 - @gfx.text_width("ノヴァ戦線") / 2, 124, "ノヴァ戦線", C_TEXT)
    @gfx.set_font(:ja, 12)
    icon(UNIT_TILES[1] + @units_doc["units"][3]["sprite"], 150, 170)
    icon(UNIT_TILES[2] + @units_doc["units"][3]["sprite"], 260, 170)
    @gfx.present
  end

  # The opening: the story, a line at a time (then the demo).
  def start_story
    @state = :story
    @story_n = 0
    @story_at = 0
  end

  def story_step(now)
    if @story_n == STORY.size
      start_demo
      return
    end
    @story_n += 1
    @story_at = now + (@story_n == STORY.size ? STORY_HOLD_MS : STORY_LINE_MS)
    @gfx.clear(FmrbGfx::BLACK)
    draw_stars
    draw_logo(24, 2)
    i = 0
    while i < @story_n
      t = STORY[i]
      @gfx.draw_text(213 - @gfx.text_width(t) / 2, 84 + i * 24, t, C_TEXT)
      i += 1
    end
    @gfx.present
  end

  # The CPU against itself on a small map, until a key, a winner or DEMO_DAYS.
  def start_demo
    @demo = true
    keep = @map_i
    @map_i = DEMO_MAP
    start_battle(0, false)
    @map_i = keep
  end

  # The title screen over a fresh map.
  def show_title
    @demo = false
    @idle_at = Machine.board_millis + IDLE_MS
    new_board
    @state = :title
    @cursor_on = false
    @gfx.clear(FmrbGfx::BLACK)
    draw_view
    draw_title
    @gfx.present
    @sound.bgm(:title)
    tidy                           # the last battle's board
  end

  # The list of maps, the chosen one drawn behind it.
  def open_maps
    map_items
    @state = :maps
    show_map
  end

  # The map list's lines (name and size), read from the maps once.
  def map_items
    return @map_items if @map_items
    @map_items = []
    i = 0
    while i < MAP_FILES.size
      m = read_json("maps/" + MAP_FILES[i] + ".json")
      rows = m["rows"]
      @map_items << "#{m["name"]}  #{rows[0].size}×#{rows.size}"
      i += 1
    end
    @map_items
  end

  def show_map
    new_board
    @state = :maps
    @cursor_on = false
    @gfx.clear(FmrbGfx::BLACK)
    draw_view
    draw_panel("マップを選ぶ", "#{back_name} で戻る", @map_items, @map_i)
    @gfx.present
    tidy                           # the board shown before
  end

  # Fog or not, over the chosen map.
  def draw_fog_menu
    @state = :fog_menu
    draw_view
    draw_panel("霧", "見えている所だけ敵が見える", ["霧なし", "霧あり"], @fog_i)
    @gfx.present
  end

  # ---- the network screens ---------------------------------------------------

  def draw_net_menu
    @state = :net_menu
    draw_net_panel("ネット対戦", NET_ITEMS, @net_i)
  end

  def draw_side_menu
    @state = :side_menu
    draw_view
    draw_panel("自分の陣営", "紅晶重工が先に動く", SIDE_ITEMS, @net_i)
    @gfx.present
  end

  def draw_net_wait
    @state = :net_wait
    items = [map_items[@map_i], @fog_i == 1 ? "霧あり" : "霧なし", OWNER_NAME[@net_side] + "で待つ"]
    draw_net_panel("相手を待っています", items, -1)
  end

  # The battles opened on other boards: map, fog, the side left to take.
  def draw_net_list
    @state = :net_list
    items = []
    list = @net.found
    i = 0
    while i < list.size
      v = list[i][1]
      m = map_items[v["map"].to_i] || "?"
      line = "#{m}  #{v["fog"] == true ? "霧あり" : "霧なし"}  #{OWNER_SHORT[3 - v["side"].to_i]}で"
      line += "（バージョン違い）" unless @net.same_version?(v)
      items << line
      i += 1
    end
    @net_i = 0 if @net_i >= items.size
    items << "探しています…" if items.empty?
    draw_net_panel("対戦に入る", items, list.empty? ? -1 : @net_i)
  end

  # A network panel: its sub line says how the connection is (or a note).
  def draw_net_panel(head, items, pick)
    @net_draw_at = Machine.board_millis + NET_DRAW_MS
    sub = if @net_note
            @net_note
          elsif @net.connected?
            "つながっています（#{back_name} で戻る）"
          else
            r = @net.reason
            r.empty? ? "つないでいます…" : "つながりません: #{r}"
          end
    draw_view
    draw_panel(head, sub, items, pick)
    @gfx.present
  end

  # Leave the network (telling the other board when in a battle) for the title.
  def leave_net
    if @net
      @net.close
      @net = nil
    end
    @net_host = false
    @net_note = nil
    show_title
  end

  # NfNet.version of the files both boards must have alike (worked out the
  # first time the network menu opens).
  def net_version
    @net_version ||= NfNet.version(NF_ROOT, NET_FILES)
  end

  # The battle between the boards: this board plays my_side, the other the rest.
  def start_net(my_side, fog, seed)
    @net_note = nil
    start_battle(3 - my_side, fog, seed)
    @ai = nil                      # the other side's commands come from the network
  end

  # The network battle cannot go on (the other side left, the boards differ).
  def net_over(text)
    @state = :over
    @cursor_on = false
    draw_view
    draw_bar
    band(text, C_DIM, "#{ok_name} でタイトルへ")
    @gfx.present
  end

  # cpu_side: the side the CPU plays (1 red, 2 blue), 0 for two players.
  def start_battle(cpu_side, fog, seed = nil)
    new_board(fog, seed)
    @cpu_side = cpu_side
    @ai = cpu_side > 0 || @demo ? NfAi.new(@rules) : nil
    begin_turn
  end

  # A fresh board from the map, red to move.
  def new_board(fog = false, seed = nil)
    @board = NfBoard.new(@terrain_doc, @units_doc, read_json("maps/" + MAP_FILES[@map_i] + ".json"))
    @rules = NfRules.new(@board, seed || Machine.board_millis % NfRules::SEEDS + 1, fog)
    @cam = NfCamera.new(VIEW_COLS, VIEW_ROWS, @board.w, @board.h)
    @cx = 0
    @cy = 0
    @cursor_on = true
    @blink_at = 0
    @sel = nil        # the unit being moved
    @range = nil      # what @rules.reach(@sel) gave
    @dest_x = 0       # where @sel stands while the menu asks what to do
    @dest_y = 0
    @menu = nil       # the menu's items (Strings), nil when closed
    @menu_on = nil    # for each item: can it be chosen
    @menu_note = nil  # for each item: a figure on its right (a price), or nil
    @menu_i = 0
    @build_ids = nil  # the kinds of unit the build menu lists
    @aims = nil       # the units @sel could shoot from @dest
    @aim_i = 0
    @flash = []       # [x, y, ...] cells that flash after a shot
    @flash_until = 0
    @cpu_side = 0
    @ai = nil
    @cpu_cmd = nil    # the CPU's command while its unit shows its range
    @cpu_next = 0     # when the CPU takes its next step
    @cpu_fast = false
    @fog_i = 0        # the fog menu's choice
    @cpu_hidden = false   # the CPU's picked command is out of the player's sight
    @unseen_n = 0         # unseen CPU commands carried out
    @net_waiting = false  # "waiting for the other side" is on the screen
    @caught_up = false    # the other board's battle was taken at its end of turn
    @glide = nil          # a unit on its way: the cells it goes through [x0, y0, ...]
    @glide_unit = nil
    # :title, :maps, :fog_menu, :browse, :move, :glide, :act_menu, :aim, :flash,
    # :turn_menu, :build_menu, :banner, :cpu, :over
    @state = :browse
  end

  def on_destroy
    FmrbApp.set_cursor_visible(true)
    @tiles.destroy if @tiles
    @sound.quiet if @sound
  end

  # Only notes the keys; on_update acts (on_event runs on a smaller stack).
  def on_event(ev)
    t = ev[:type]
    return @pad.event(ev) unless t == :key_down || t == :key_up
    down = t == :key_down
    @by_pad = ev[:pad] == true if down
    code = ev[:scancode]
    i = 0
    while i < 4
      if @arrow_keys[i] == code
        @held[i] = down
        @tapped[i] = true if down
      end
      i += 1
    end
    return unless down
    @ok_tap = true if @ok_keys.include?(code)
    @back_tap = true if @back_keys.include?(code)
  end

  # The key a gamepad's button is (PadKeys asks).
  def pad_key(b)
    case b
    when FmrbConst::GP_CIRCLE, FmrbConst::GP_START then FmrbConst::KEY_ENTER
    when FmrbConst::GP_CROSS then FmrbConst::KEY_ESC
    end
  end

  # What the screens call the keys that go on and go back.
  def ok_name = @by_pad ? "○" : "Enter"
  def back_name = @by_pad ? "×" : "Esc"

  # The Link (ui/net.rb) calls this after every connect.
  def link_up(link)
    @net.link_up(link) if @net
  end

  def on_update
    now = Machine.board_millis
    @net.update(now) if @net
    dir = arrow(now)
    ok = @ok_tap
    back = @back_tap
    @ok_tap = false
    @back_tap = false
    if dir >= 0 && (ok || back)    # an arrow and a press in one update: the arrow first,
      @ok_tap = ok                 # the press on the next update, not lost
      @back_tap = back
      ok = false
      back = false
    end
    @sound.tick(now)
    if @demo && (ok || back || dir >= 0)    # any key ends the demo
      show_title
      return FRAME_MS
    end

    case @state
    when :logo
      show_title if ok || back || dir >= 0 || now >= @logo_until
    when :story
      if ok || back || dir >= 0
        show_title
      elsif now >= @story_at
        story_step(now)
      end
    when :title
      @idle_at = now + IDLE_MS if ok || back || dir >= 0
      if now >= @idle_at
        start_story
      elsif dir == 0 || dir == 2
        @title_i = (@title_i + DY[dir]) % (TITLE_ITEMS.size + 1)
        @sound.se(:tick)
        draw_title
        @gfx.present
      elsif ok && @title_i == TITLE_ITEMS.size     # the sound's line
        @sound.on = !@sound.on
        save_app_settings({ "sound" => @sound.on })
        @sound.se(:ok)
        draw_title
        @gfx.present
      elsif ok && @title_i == NET_TITLE
        @sound.se(:ok)
        @net_i = 0
        @net ||= NfNet.new(self, net_version)
        draw_net_menu
      elsif ok
        @cpu_pick = @title_i < 2 ? 2 - @title_i : 0   # playing red leaves blue to the CPU
        @net_host = false
        @sound.se(:ok)
        open_maps
      end
    when :maps
      if dir == 0 || dir == 2
        @map_i = (@map_i + DY[dir]) % MAP_FILES.size
        @sound.se(:tick)
        show_map
      elsif ok
        @sound.se(:ok)
        @fog_i = 0
        draw_fog_menu
      elsif back
        @sound.se(:back)
        if @net_host
          @net_host = false
          draw_net_menu
        else
          show_title
        end
      end
    when :fog_menu
      if dir == 0 || dir == 2
        @fog_i = 1 - @fog_i
        @sound.se(:tick)
        draw_fog_menu
      elsif ok && @net_host
        @sound.se(:ok)
        @net_i = 0
        draw_side_menu
      elsif ok
        @sound.se(:ok)
        start_battle(@cpu_pick, @fog_i == 1)
      elsif back
        @sound.se(:back)
        show_map
      end
    when :side_menu
      if dir == 0 || dir == 2
        @net_i = 1 - @net_i
        @sound.se(:tick)
        draw_side_menu
      elsif ok
        @sound.se(:ok)
        @net_side = @net_i + 1
        @net_seed = Machine.board_millis % NfRules::SEEDS + 1
        @net.open(@map_i, @fog_i == 1, @net_side, @net_seed)
        draw_net_wait
      elsif back
        @sound.se(:back)
        draw_fog_menu
      end
    when :net_menu
      if dir == 0 || dir == 2
        @net_i = (@net_i + DY[dir]) % NET_ITEMS.size
        @sound.se(:tick)
        draw_net_menu
      elsif ok && @net_i == 0
        @sound.se(:ok)
        @net_host = true
        open_maps
      elsif ok && @net_i == 1
        @sound.se(:ok)
        @net_i = 0
        @net_note = nil
        @net.look
        draw_net_list
      elsif ok || back
        @sound.se(:back)
        leave_net
      elsif now >= @net_draw_at
        draw_net_menu              # the connection's state
      end
    when :net_wait
      if @net.peer
        @sound.se(:ok)
        start_net(@net_side, @fog_i == 1, @net_seed)
      elsif back
        @sound.se(:back)
        leave_net
      elsif now >= @net_draw_at
        draw_net_wait
      end
    when :net_list
      n = @net.found.size
      if (dir == 0 || dir == 2) && n > 0
        @net_i = (@net_i + DY[dir]) % n
        @sound.se(:tick)
        draw_net_list
      elsif ok && n > 0 && !@net.same_version?(@net.found[@net_i][1])
        @sound.se(:no)
        @net_note = "アプリのバージョンが相手と違うので入れません"
        draw_net_list
      elsif ok && n > 0
        @sound.se(:ok)
        path, info = @net.found[@net_i]
        @net.join_battle(path, info["game"])
        @state = :net_joining
      elsif back
        @sound.se(:back)
        @net_i = 1
        leave_net
      elsif now >= @net_draw_at
        draw_net_list
      end
    when :net_joining
      d = @net.deal
      if d
        @map_i = d["map"].to_i
        start_net(3 - d["side"].to_i, d["fog"] == true, d["seed"].to_i)
      elsif !@net.joining?
        @sound.se(:no)
        @net_note = "入れません: #{@net.refused}"
        @net.look
        draw_net_list
      end
    when :banner
      if now >= @banner_until
        if cpu_turn?
          @state = :cpu
          @cpu_cmd = nil
          @cpu_next = now
          @cpu_fast = false
        else
          @state = :browse
        end
        redraw
      end
    when :cpu
      if back && @net && @net.quiet?(now)    # waiting for a board that is gone: give up
        @sound.se(:back)
        leave_net
      else
        @cpu_fast = true if ok || back
        cpu_step(now) if now >= @cpu_next
      end
    when :browse, :move
      if dir >= 0
        move_cursor(DX[dir], DY[dir], now)
      elsif ok
        decide
      elsif back
        cancel
      elsif now >= @blink_at
        @blink_at = now + BLINK_MS
        @cursor_on = !@cursor_on
        draw_cell(@cx, @cy)
        @gfx.present
      end
    when :glide
      if ok || back || dir >= 0      # a key: there at once
        @cpu_fast = true if @glide_then == :cpu
        end_glide(now)
      else
        glide_step(now)
      end
    when :act_menu, :turn_menu, :build_menu
      if dir == 0 || dir == 2
        @menu_i = (@menu_i + DY[dir]) % @menu.size
        @sound.se(:tick)
        draw_menu
        @gfx.present
      elsif ok
        choose(@menu_i)
      elsif back
        @sound.se(:back)
        choose(@menu.size - 1)     # the last item is always "back"
      end
    when :aim
      if dir >= 0                  # up / left: the one before, down / right: the next
        @aim_i = (@aim_i + (dir == 0 || dir == 3 ? -1 : 1)) % @aims.size
        @sound.se(:tick)
        aim_at(@aims[@aim_i])
      elsif ok
        shoot
      elsif back
        @sound.se(:back)
        @cx = @dest_x
        @cy = @dest_y
        @cam.follow(@cx, @cy, MARGIN)
        open_menu(:act_menu, act_items)
      end
    when :flash
      if now >= @flash_until
        @flash = []
        after_act
      end
    when :won
      if @demo && now >= @won_until
        show_title
      elsif ok || back || now >= @won_until
        draw_results
      end
    when :over
      leave_net if ok
    end
    if @net && @net.left? && @state != :over && @state != :won && @state != :title
      net_over("相手が対戦をやめました")
    end
    FRAME_MS     # on_update's answer is how long to sleep before the next call
  end

  private

  def read_json(name)
    NfJson.parse(::File.open(NF_ROOT + name, "r") { |f| f.read })
  end

  # The arrow to act on now, or -1: a fresh press at once, a held key after
  # REPEAT_WAIT and then every REPEAT_EVERY.
  def arrow(now)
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
    dir
  end

  def cpu_turn?
    @demo || (@cpu_side > 0 && @rules.turn == @cpu_side)
  end

  # Whose eyes the screen shows in the fog: the player against the CPU, or
  # the side whose turn it is.
  def viewer
    @cpu_side > 0 ? 3 - @cpu_side : @rules.turn
  end

  def seen?(x, y)
    @rules.sees?(viewer, x, y)
  end

  # ---- the CPU's turn --------------------------------------------------------
  # Each step either picks the next command (the unit's range shows, the
  # cursor on it) or carries out the picked one (it moves, shoots, captures).

  def cpu_step(now)
    cmd = @cpu_cmd
    if cmd.nil?
      @flash = []
      cmd = @ai ? @ai.next_command : net_command(now)
      return if cmd.nil?
      if cmd[0] == :end_turn
        other_apply(cmd)
        catch_up(cmd[1]) if cmd[1]
        if @rules.winner
          game_over
        else
          begin_turn
        end
        return
      end
      if cmd[0] == :build
        unless seen?(cmd[1], cmd[2])    # out of the player's sight: no show
          other_apply(cmd)
          unseen_done
          return
        end
        put_cursor(cmd[1], cmd[2])
        act_sound(cmd) if other_apply(cmd)
        redraw
        @cpu_next = now + cpu_wait(CPU_AFTER)
        return
      end
      mover = @board.unit(cmd[1])
      if mover.nil? || (cmd[0] == :attack && @board.unit(cmd[4]).nil?)
        other_apply(cmd)               # the boards differ: refused (the turn's end mends it)
        return
      end
      @cpu_hidden = !seen?(mover.x, mover.y) && !seen?(cmd[2], cmd[3])
      if @cpu_hidden && cmd[0] != :attack
        mover.done = true unless other_apply(cmd)   # unseen from start to end
        unseen_done
        return
      end
      @cpu_cmd = cmd
      @sel = mover
      if @cpu_hidden                 # a shot from the fog: only the target shows
        put_cursor(cmd[4] ? @board.unit(cmd[4]).x : cmd[2], cmd[4] ? @board.unit(cmd[4]).y : cmd[3])
      else
        @range = @rules.reach(@sel)
        put_cursor(@sel.x, @sel.y)
      end
      redraw
      @cpu_next = now + cpu_wait(CPU_LOOK)
      return
    end
    if !@cpu_hidden && @range && (@sel.x != cmd[2] || @sel.y != cmd[3]) &&
       @range[cmd[3] * @board.w + cmd[2]] >= 0
      start_glide(@sel, @rules.path(@sel, @range, cmd[2], cmd[3]), :cpu, now)
      return
    end
    cpu_carry_out(cmd, now)
  end

  # The CPU's (or the other board's) picked command, after its unit showed
  # its range and went its way.
  def cpu_carry_out(cmd, now)
    @cpu_cmd = nil
    u = @sel
    done = other_apply(cmd)
    u.done = true unless done      # a refused command must not come back forever
    act_sound(cmd) if done
    @sel = nil
    @range = nil
    put_cursor(cmd[2], cmd[3]) unless @cpu_hidden
    wait = CPU_AFTER
    if done && cmd[0] == :attack
      t = @rules.last[0]
      @flash = [t.x, t.y]
      @flash.push(cmd[2], cmd[3]) unless @rules.last[2].nil? || @cpu_hidden
      wait += FLASH_MS
    end
    if @rules.winner
      @flash = []
      game_over
      return
    end
    redraw
    tidy                           # inside the wait: @cpu_next counts from now
    @cpu_next = now + cpu_wait(wait)
  end

  # The other side's next command from the network, or nil (then wait a
  # little, saying so when the other board is quiet).
  def net_command(now)
    cmd = @net.next_command
    if cmd
      if @net_waiting
        @net_waiting = false
        redraw
      end
      return cmd
    end
    if @net.quiet?(now) && !@net_waiting
      @net_waiting = true
      draw_view
      band("相手を待っています", C_DIM, "#{back_name} でやめる")
      @gfx.present
    end
    @cpu_next = now + FRAME_MS * 5
    nil
  end

  # A command of the other side (the CPU or the other board). One from the
  # other board that does not go means the boards no longer agree: the
  # battle goes on, and the other side's end of turn sets it right.
  def other_apply(cmd)
    ok = @rules.apply(cmd)
    puts "nova_front: the other board's #{cmd[0]} does not fit here" if !ok && @net
    ok
  end

  # A command of the player here (sent to the other board in a network
  # battle; an end of turn takes the whole battle with it).
  def play(cmd)
    ok = @rules.apply(cmd)
    if ok && @net
      @net.record(cmd[0] == :end_turn ? [:end_turn, @rules.state] : cmd)
    end
    ok
  end

  # The other board's battle at its end of turn: if this board's differs,
  # take the other's (the turn's banner says so).
  def catch_up(theirs)
    return if @rules.state == theirs
    puts "nova_front: the boards differ, taking the other board's"
    @rules.load_state(theirs)
    @caught_up = true
  end

  # Unseen commands follow each other with no wait to collect the garbage
  # in: every few of them, collect it here.
  def unseen_done
    @unseen_n += 1
    tidy if @unseen_n % UNSEEN_TIDY == 0
  end

  # Collects the garbage now, at a moment the player is looking at the
  # screen (a banner, a wait), rather than in the middle of a move: the CPU's
  # thinking and every range leave large Arrays behind.
  def tidy
    GC.start
  end

  # The effect for a command just carried out (by a player or the CPU).
  def act_sound(cmd)
    case cmd[0]
    when :attack
      l = @rules.last
      @sound.se(l[0].hp <= 0 || @board.unit(cmd[1]).nil? ? :boom : :shot)
    when :capture
      @sound.se(@board.owner(cmd[2], cmd[3]) == @rules.turn ? :taken : :capture)
    when :build
      @sound.se(:build)
    end
  end

  def cpu_wait(ms)
    @cpu_fast ? ms / CPU_FAST : ms
  end

  def put_cursor(x, y)
    @cx = x
    @cy = y
    @cursor_on = true
    @cam.follow(@cx, @cy, MARGIN)
  end

  # ---- what the keys do ------------------------------------------------------

  def move_cursor(dx, dy, now)
    nx = @cx + dx
    ny = @cy + dy
    return unless @board.inside?(nx, ny)
    ox = @cx
    oy = @cy
    @cx = nx
    @cy = ny
    @cursor_on = true     # shown at once after a move, then blinks again
    @blink_at = now + BLINK_MS
    @sound.se(:tick)
    if @cam.follow(@cx, @cy, MARGIN)
      draw_view
    else
      draw_cell(ox, oy)
      draw_cell(@cx, @cy)
    end
    draw_bar
    @gfx.present
  end

  def decide
    if @state == :browse
      u = @board.unit_at(@cx, @cy)
      t = @rules.turn
      @sound.se(:ok)
      if u && u.owner == t && !u.done
        @sel = u
        @range = @rules.reach(u)
        @state = :move
        redraw
      elsif u.nil? && @board.terrain(@cx, @cy).factory && @board.owner(@cx, @cy) == t
        open_build_menu
      else
        open_menu(:turn_menu, @net ? ["ターン終了", "対戦をやめる", "戻る"] : ["ターン終了", "戻る"])
      end
    elsif @rules.can_stop?(@sel, @range, @cx, @cy)
      @sound.se(:ok)
      @dest_x = @cx
      @dest_y = @cy
      start_glide(@sel, @rules.path(@sel, @range, @cx, @cy), :menu, Machine.board_millis)
    else
      @sound.se(:no)
    end
  end

  # ---- a unit on its way ------------------------------------------------------
  # The unit slides along cells (from rules.path) GLIDE_MS a cell, the view
  # following it; then: :menu (the player's unit: what to do there) or :cpu
  # (the other side's command is carried out). The board does not change
  # while it slides: the unit is only drawn on its way.

  def start_glide(u, cells, after, now)
    @glide = cells
    @glide_unit = u
    @glide_then = after
    @glide_at = now
    @glide_ms = after == :cpu ? cpu_wait(GLIDE_MS) : GLIDE_MS
    @glide_px = cells[0] * TILE
    @glide_py = cells[1] * TILE
    if cells.size <= 2
      end_glide(now)
      return
    end
    @state = :glide
    @cursor_on = false
    draw_view                      # the unit leaves its cell (shown by glide_step)
    draw_bar
    glide_step(now)
  end

  def glide_step(now)
    steps = @glide.size / 2 - 1
    t = (now - @glide_at) * TILE / @glide_ms     # dots gone so far
    if t >= steps * TILE
      end_glide(now)
      return
    end
    i = t / TILE * 2
    f = t % TILE
    x0 = @glide[i]
    y0 = @glide[i + 1]
    x1 = @glide[i + 2]
    y1 = @glide[i + 3]
    px = x0 * TILE + (x1 - x0) * f
    py = y0 * TILE + (y1 - y0) * f
    nx = f < TILE / 2 ? x0 : x1      # the cell it is mostly on
    ny = f < TILE / 2 ? y0 : y1
    if @cam.follow(nx, ny, MARGIN)
      draw_view
    else                           # the cells it covered before
      draw_cell(@glide_px / TILE, @glide_py / TILE)
      draw_cell((@glide_px + TILE - 1) / TILE, (@glide_py + TILE - 1) / TILE)
    end
    u = @glide_unit
    if u.owner == viewer || seen?(nx, ny)    # in the fog: only where it is seen
      draw_unit(u, VIEW_X + px - @cam.x * TILE, py - @cam.y * TILE)
    end
    @gfx.present
    @glide_px = px
    @glide_py = py
  end

  def end_glide(now)
    after = @glide_then
    @glide = nil
    @glide_unit = nil
    if after == :menu
      @aims = @rules.targets(@sel, @dest_x, @dest_y)
      open_menu(:act_menu, act_items)
    else
      @state = :cpu
      cpu_carry_out(@cpu_cmd, now)
    end
  end

  def act_items
    items = []
    items << "攻撃" unless @aims.empty?
    items << "占領" if @rules.can_capture?(@sel, @dest_x, @dest_y)
    items << "待機"
    items << "戻る"
    items
  end

  # Every kind of unit with its price; the ones the funds can't pay are grey.
  def open_build_menu
    @build_ids = []
    names = []
    on = []
    notes = []
    kinds = @board.kinds.values
    i = 0
    while i < kinds.size
      k = kinds[i]
      @build_ids << k.id
      names << k.name
      notes << k.cost.to_s
      on << @rules.can_build?(@cx, @cy, k.id)
      i += 1
    end
    names << "戻る"
    on << true
    notes << nil
    open_menu(:build_menu, names, on, notes)
  end

  # After a unit has acted: the battle may be over.
  def after_act
    @sel = nil
    @range = nil
    @aims = nil
    if @rules.winner
      game_over
    else
      @state = :browse
      redraw
      tidy                         # the unit's range, after the screen shows the move
    end
  end

  # Choosing whom to shoot: the cursor sits on the target.
  def aim_at(t)
    @cx = t.x
    @cy = t.y
    @cursor_on = true
    @cam.follow(@cx, @cy, MARGIN)
    redraw
  end

  def shoot
    t = @aims[@aim_i]
    u = @sel
    cmd = [:attack, u.id, @dest_x, @dest_y, t.id]
    return unless play(cmd)
    act_sound(cmd)
    @flash = [t.x, t.y]
    @flash.push(u.x, u.y) unless @rules.last[2].nil?   # it shot back
    @sel = nil
    @range = nil
    @state = :flash
    @flash_until = Machine.board_millis + FLASH_MS
    redraw
  end

  def cancel
    return unless @state == :move
    @sound.se(:back)
    @cx = @sel.x
    @cy = @sel.y
    @cam.follow(@cx, @cy, MARGIN)
    @sel = nil
    @range = nil
    @state = :browse
    redraw
  end

  # on: which items can be chosen (all when nil); notes: a figure shown on
  # each item's right (nil for none).
  def open_menu(state, items, on = nil, notes = nil)
    @state = state
    @menu = items
    @menu_on = on
    @menu_note = notes
    @menu_i = 0
    @cursor_on = true
    redraw
  end

  def choose(i)
    if @menu_on && !@menu_on[i]
      @sound.se(:no)
      return
    end
    item = @menu[i]
    state = @state
    @menu = nil
    @menu_on = nil
    @menu_note = nil
    if state == :act_menu && item == "攻撃"
      @state = :aim
      @aim_i = 0
      aim_at(@aims[0])
    elsif state == :act_menu && item == "占領"
      cmd = [:capture, @sel.id, @dest_x, @dest_y]
      act_sound(cmd) if play(cmd)
      after_act
    elsif state == :act_menu && item == "待機"
      @sound.se(:ok)
      play([:move, @sel.id, @dest_x, @dest_y])
      after_act
    elsif state == :act_menu
      @state = :move           # back to choosing the cell
      redraw
    elsif state == :build_menu && i < @build_ids.size
      cmd = [:build, @cx, @cy, @build_ids[i]]
      act_sound(cmd) if play(cmd)
      @state = :browse
      redraw
    elsif item == "対戦をやめる"   # a network battle: the other board is told
      @sound.se(:back)
      leave_net
    elsif item == "ターン終了"
      play([:end_turn])
      begin_turn
    else
      @state = :browse
      redraw
    end
  end

  # The winner's band; the results follow (or the title, after the demo).
  def game_over
    @state = :won
    @won_until = Machine.board_millis + WON_MS
    @cursor_on = false
    draw_view
    draw_bar
    w = @rules.winner
    band(OWNER_NAME[w] + "の勝利", C_OWNER[w], nil)
    @gfx.present
    @sound.bgm(w == @cpu_side ? :lose : :win)   # the player lost to the CPU, or someone won
  end

  # The results over the last board: the winner, the days, and for each side
  # the units built and lost and the bases taken.
  def draw_results
    @state = :over
    draw_view
    draw_bar
    w = @rules.winner
    x = 63
    y = 30
    @gfx.fill_rect(x, y, 300, 150, FmrbGfx::BLACK)
    @gfx.fill_rect(x, y, 300, 2, C_OWNER[w])
    @gfx.fill_rect(x, y + 148, 300, 2, C_OWNER[w])
    head = OWNER_NAME[w] + "の勝利"
    @gfx.set_font(:ja, 16)
    @gfx.draw_text(213 - @gfx.text_width(head) / 2, y + 10, head, C_OWNER[w])
    @gfx.set_font(:ja, 12)
    sub = "#{@rules.day}日目で決着"
    @gfx.draw_text(213 - @gfx.text_width(sub) / 2, y + 30, sub, C_DIM)
    cols = [0, x + 170, x + 250]   # each side's column, its middle
    side = 1
    while side <= 2
      n = OWNER_NAME[side]
      @gfx.draw_text(cols[side] - @gfx.text_width(n) / 2, y + 52, n, C_OWNER[side])
      side += 1
    end
    @gfx.fill_rect(x + 20, y + 67, 260, 1, C_LINE)
    labels = ["作った部隊", "失った部隊", "取った拠点"]
    r = 0
    while r < 3
      ty = y + 74 + r * 18
      @gfx.draw_text(x + 28, ty, labels[r], C_TEXT)
      side = 1
      while side <= 2
        v = @rules.tally(side)[r].to_s
        @gfx.draw_text(cols[side] - @gfx.text_width(v) / 2, ty, v, C_TEXT)
        side += 1
      end
      r += 1
    end
    t = "#{ok_name} でタイトルへ"
    @gfx.draw_text(213 - @gfx.text_width(t) / 2, y + 132, t, C_DIM)
    @gfx.present
  end

  # The cursor goes to the army's headquarters and a banner says whose turn.
  def begin_turn
    if @demo && @rules.day > DEMO_DAYS
      show_title
      return
    end
    hq = @board.hq_of(@rules.fog ? viewer : @rules.turn)   # in the fog: the player's own
    if hq
      @cx = hq[0]
      @cy = hq[1]
    end
    @cam.follow(@cx, @cy, MARGIN)
    @state = :banner
    @banner_until = Machine.board_millis + (@caught_up ? BANNER_MS * 2 : BANNER_MS)
    @cursor_on = true
    @gfx.clear(FmrbGfx::BLACK)
    draw_view
    draw_bar
    draw_banner
    @gfx.present
    @sound.bgm(@rules.turn == 1 ? :red : :blue)
    tidy                           # while the banner stays (BANNER_MS counts from before)
  end

  # ---- drawing ----------------------------------------------------------------

  def redraw
    draw_view
    draw_bar
    draw_menu if @menu
    draw_forecast if @state == :aim
    @gfx.present
  end

  # Every cell the view shows.
  def draw_view
    draw_cells
    return unless @demo
    t = "デモ（ボタンでタイトルへ）"
    @gfx.fill_rect(VIEW_X + 2, 2, @gfx.text_width(t) + 12, 17, FmrbGfx::BLACK)
    @gfx.draw_text(VIEW_X + 8, 5, t, C_STAR)
  end

  # draw_cell for all of the view, a row at a time.
  def draw_cells
    b = @board
    w = b.w
    note_busy
    fog = @rules.fog
    marks = @range && (@state == :move || @state == :cpu) ? true : false
    vy = 0
    while vy < VIEW_ROWS && @cam.y + vy < b.h
      n = list_row(vy, (@cam.y + vy) * w + @cam.x, w - @cam.x, b.tile_at, b.corner_at,
                   fog, fog ? @rules.sight_of(viewer) : @busy, marks, marks ? @range : b.tile_at)
      i = 0
      while i < n
        k = @list[i]
        if k < 0
          draw_things(@cam.x - 1 - k, @cam.y + vy, -1 - k, vy)
        else
          stamp(k >> 5, k & 31, vy)
        end
        i += 1
      end
      vy += 1
    end
  end

  # Which cells of the view may have more on them than ground and marks, in
  # @busy.
  def note_busy
    us = @board.units
    i = 0
    while i < us.size
      busy(us[i].x, us[i].y)
      i += 1
    end
    i = 0
    while i < @flash.size
      busy(@flash[i], @flash[i + 1])
      i += 2
    end
    busy(@cx, @cy)
    busy(@dest_x, @dest_y) if @state == :act_menu || @state == :aim
  end

  def busy(bx, by)
    @busy[(by - @cam.y) * VIEW_COLS + bx - @cam.x] = true if @cam.shows?(bx, by)
  end

  # What to draw of row vy of the view, in @list, in order: a stamp as tile *
  # 32 + column, a busy cell's things as -1 - column. Gives how many. first:
  # the row's first cell; cols: the board's columns from there on.
  # @native
  #: (int32, int32, int32, Array[int32], Array[int32], bool, Array[bool], bool, Array[int32]) -> int32
  def list_row(vy, first, cols, tile, corner, fog, sight, marks, range)
    n = 0
    vx = 0
    while vx < VIEW_COLS && vx < cols
      c = first + vx
      @list[n] = tile[c] << 5 | vx
      n += 1
      k = corner[c]
      if k & 15 != 0                 # a lava lake's inner corners
        i = 0
        while i < 4
          if k & (1 << i) != 0
            @list[n] = ((k >> 4) + i) << 5 | vx
            n += 1
          end
          i += 1
        end
      end
      if fog && !sight[c]
        @list[n] = FOG_MARK << 5 | vx
        n += 1
      end
      if marks && range[c] >= 0
        @list[n] = MOVE_MARK << 5 | vx
        n += 1
      end
      if @busy[vy * VIEW_COLS + vx]
        @busy[vy * VIEW_COLS + vx] = false
        @list[n] = -1 - vx
        n += 1
      end
      vx += 1
    end
    n
  end

  # A sky of fixed stars over black.
  def draw_stars
    i = 0
    while i < 70
      @gfx.fill_rect((i * 97 + 31) % 426, (i * 53 + 7) % 240, 1, 1, i % 3 == 0 ? C_TEXT : C_DIM)
      i += 1
    end
  end

  # "NOVA FRONT" in blocks of size s, centred, its top at y: NOVA red, FRONT blue.
  def draw_logo(y, s)
    text = "NOVA FRONT"
    w = 0
    i = 0
    while i < text.size
      w += text[i] == " " ? 3 * s : 6 * s
      i += 1
    end
    x = 213 - (w - s) / 2
    i = 0
    while i < text.size
      ch = text[i]
      rows = LOGO_LETTERS[ch]
      if rows
        c = i < 4 ? C_OWNER[1] : C_OWNER[2]
        r = 0
        while r < 7
          bits = rows[r]
          b = 0
          while b < 5
            if bits & (16 >> b) != 0
              @gfx.fill_rect(x + b * s + 1, y + r * s + 1, s, s, C_BOX)   # a shadow
              @gfx.fill_rect(x + b * s, y + r * s, s, s, c)
            end
            b += 1
          end
          r += 1
        end
        x += 6 * s
      else
        x += 3 * s
      end
      i += 1
    end
  end

  # One cell: the ground, the move or aim mark, the unit and its health, a
  # hit's flash, the cursor.
  def draw_cell(bx, by)
    return unless @cam.shows?(bx, by) && @board.inside?(bx, by)
    vx = bx - @cam.x
    vy = by - @cam.y
    stamp(@board.tile(bx, by), vx, vy)
    c = @board.corners(bx, by)
    if c > 0                       # a lava lake's inner corners
      k = @board.terrain(bx, by).corners
      i = 0
      while i < 4
        stamp(k + i, vx, vy) if c & (1 << i) != 0
        i += 1
      end
    end
    stamp(FOG_MARK, vx, vy) if @rules.fog && !seen?(bx, by)
    stamp(MOVE_MARK, vx, vy) if @range && (@state == :move || @state == :cpu) && @range[by * @board.w + bx] >= 0
    draw_things(bx, by, vx, vy)
  end

  # What is on a cell: the unit and its health, a hit's flash, the cursor.
  def draw_things(bx, by, vx, vy)
    u = unit_shown(bx, by)
    stamp(AIM_MARK, vx, vy) if @state == :aim && u && aimed?(u)
    draw_unit(u, VIEW_X + vx * TILE, vy * TILE) if u
    i = 0
    while i < @flash.size
      stamp(FLASH_TILE, vx, vy) if @flash[i] == bx && @flash[i + 1] == by
      i += 2
    end
    stamp(CURSOR_TILE, vx, vy) if @cursor_on && bx == @cx && by == @cy
  end

  # The unit to draw at bx, by: while the menu asks or a target is chosen,
  # the moving unit shows where it would go.
  def unit_shown(bx, by)
    u = @board.unit_at(bx, by)
    u = nil if u && u.owner != viewer && !seen?(bx, by)   # hidden in the fog
    return nil if u && @glide_unit && u.id == @glide_unit.id   # on its way: drawn apart
    return u unless @state == :act_menu || @state == :aim
    u = nil if u && u.id == @sel.id
    u = @sel if bx == @dest_x && by == @dest_y
    u
  end

  # A unit and its health (1-99, in the corner) at screen pixels x, y.
  def draw_unit(u, x, y)
    icon(UNIT_TILES[u.owner] + u.kind.sprite + (u.done ? DONE_SHIFT : 0), x, y)
    return if u.hp >= FULL_HP
    if u.hp >= 10
      icon(BOX2_TILE, x, y)
      icon(TENS_TILES + u.hp / 10, x, y)
    else
      icon(BOX1_TILE, x, y)
    end
    icon(ONES_TILES + u.hp % 10, x, y)
  end

  def aimed?(u)
    i = 0
    while i < @aims.size
      return true if @aims[i].id == u.id
      i += 1
    end
    false
  end

  # Tile n of the sheet at view cell (vx, vy).
  def stamp(n, vx, vy)
    @gfx.draw_tile_raw(@tiles.id, (n % SHEET_COLS) * TILE, (n / SHEET_COLS) * TILE, TILE, TILE,
                       VIEW_X + vx * TILE, vy * TILE)
  end

  def icon(n, x, y)
    @gfx.draw_tile_raw(@tiles.id, (n % SHEET_COLS) * TILE, (n / SHEET_COLS) * TILE, TILE, TILE, x, y)
  end

  # The bar under the map: the ground and the unit under the cursor, whose
  # turn it is.
  def draw_bar
    @gfx.fill_rect(0, BAR_Y, 426, BAR_H, C_BAR)
    @gfx.fill_rect(0, BAR_Y, 426, 1, C_LINE)
    k = @board.terrain(@cx, @cy)
    o = @board.owner(@cx, @cy)
    icon(@board.tile(@cx, @cy), VIEW_X + 3, BAR_Y + 8)
    @gfx.draw_text(VIEW_X + 26, BAR_Y + 3, k.name, C_TEXT)
    @gfx.draw_text(VIEW_X + 26, BAR_Y + 17, "守り", C_DIM)
    stars(VIEW_X + 54, BAR_Y + 21, k.defense)
    if k.base
      @gfx.draw_text(VIEW_X + 96, BAR_Y + 3, OWNER_SHORT[o], C_OWNER[o])
      hold = @board.hold(@cx, @cy)
      @gfx.draw_text(VIEW_X + 96, BAR_Y + 17, "耐久#{hold}", C_STAR) if hold < FULL_HOLD
    end

    u = unit_shown(@cx, @cy)
    if u
      icon(UNIT_TILES[u.owner] + u.kind.sprite, VIEW_X + 140, BAR_Y + 8)
      @gfx.draw_text(VIEW_X + 162, BAR_Y + 3, u.kind.name, C_OWNER[u.owner])
      @gfx.draw_text(VIEW_X + 162, BAR_Y + 17, "HP #{u.hp}  移動 #{u.kind.move}", C_DIM)
      if u.done
        @gfx.draw_text(VIEW_X + 170 + @gfx.text_width(u.kind.name), BAR_Y + 3, "行動済み", C_DIM)
      end
    end

    turn = "#{@rules.day}日目 #{OWNER_NAME[@rules.turn]}"
    @gfx.draw_text(421 - @gfx.text_width(turn), BAR_Y + 3, turn, C_OWNER[@rules.turn])
    funds = "資金 #{@rules.funds(@rules.fog ? viewer : @rules.turn)}"   # the enemy's is hidden in the fog
    @gfx.draw_text(421 - @gfx.text_width(funds), BAR_Y + 17, funds, C_TEXT)
  end

  def stars(x, y, n)
    i = 0
    while i < 4
      @gfx.fill_rect(x + i * 9, y, 7, 6, i < n ? C_STAR : C_LINE)
      i += 1
    end
  end

  # A box w x h beside the cursor, on whichever side has room: [x, y].
  def box(w, h)
    sx = VIEW_X + (@cx - @cam.x) * TILE
    sy = (@cy - @cam.y) * TILE
    x = sx + TILE + 4
    x = sx - 4 - w if x + w > 421
    y = sy - 2
    y = BAR_Y - h - 2 if y + h > BAR_Y - 2
    y = 2 if y < 2
    @gfx.fill_rect(x, y, w, h, C_BOX)
    @gfx.draw_rect(x, y, w, h, C_LINE)
    [x, y]
  end

  # "Damage forecast": the health the target and (if it shoots back) the
  # shooter would have after the shot (health 0-100, as it is).
  def draw_forecast
    t = @aims[@aim_i]
    f = @rules.forecast(@sel, @dest_x, @dest_y, t)
    them = after(t.hp, f[0], f[1])
    us = f[2].nil? ? "反撃なし" : after(@sel.hp, f[2], f[3])
    w = @gfx.text_width(them)
    w2 = @gfx.text_width(us)
    w = w2 if w2 > w
    w += 48
    w = 96 if w < 96
    x, y = box(w, 54)
    @gfx.draw_text(x + 6, y + 4, "ダメージ予想", C_TEXT)
    @gfx.fill_rect(x + 4, y + 18, w - 8, 1, C_LINE)
    @gfx.draw_text(x + 6, y + 22, "相手", C_OWNER[t.owner])
    @gfx.draw_text(x + 40, y + 22, them, C_TEXT)
    @gfx.draw_text(x + 6, y + 38, "自分", C_OWNER[@sel.owner])
    @gfx.draw_text(x + 40, y + 38, us, f[2].nil? ? C_DIM : C_TEXT)
  end

  # "HP 100 → 29〜33" for a unit with hp losing lo..hi.
  def after(hp, lo, hi)
    least = hp - hi
    most = hp - lo
    now = "HP #{hp} → "
    return now + "0 撃破" if most <= 0
    return now + most.to_s if least == most
    "#{now}#{least}〜#{most}"
  end

  # A small menu beside the cursor.
  # Items that can't be chosen are grey; a note (a price) sits on the right.
  def draw_menu
    w = 84
    i = 0
    while i < @menu.size
      iw = @gfx.text_width(@menu[i]) + 24
      iw += @gfx.text_width(@menu_note[i]) + 12 if @menu_note && @menu_note[i]
      w = iw if iw > w
      i += 1
    end
    h = @menu.size * 16 + 6
    x, y = box(w, h)
    i = 0
    while i < @menu.size
      ty = y + 5 + i * 16
      @gfx.fill_rect(x + 2, ty - 2, w - 4, 16, C_PICK) if i == @menu_i
      c = @menu_on.nil? || @menu_on[i] ? C_TEXT : C_DIM
      @gfx.draw_text(x + 10, ty, @menu[i], c)
      if @menu_note && @menu_note[i]
        @gfx.draw_text(x + w - 8 - @gfx.text_width(@menu_note[i]), ty, @menu_note[i], c)
      end
      i += 1
    end
  end

  # The title over the map, with its menu.
  def draw_title
    draw_panel("ノヴァ戦線", "NOVA FRONT", TITLE_ITEMS + [@sound.on ? "音: あり" : "音: なし"], @title_i)
  end

  # A panel in the middle of the screen: a heading (large), a line under it,
  # and items, the one at pick highlighted.
  def draw_panel(head, sub, items, pick)
    w = 220                        # wider when a line needs it
    i = 0
    while i < items.size
      tw = @gfx.text_width(items[i]) + 56
      w = tw if tw > w
      i += 1
    end
    w = 400 if w > 400
    h = 60 + items.size * 18
    x = 213 - w / 2
    y = 120 - h / 2
    @gfx.fill_rect(x, y, w, h, FmrbGfx::BLACK)
    @gfx.fill_rect(x, y, w, 2, C_OWNER[1])
    @gfx.fill_rect(x, y + h - 2, w, 2, C_OWNER[2])
    @gfx.set_font(:ja, 16)
    @gfx.draw_text(213 - @gfx.text_width(head) / 2, y + 10, head, C_TEXT)
    @gfx.set_font(:ja, 12)
    @gfx.draw_text(213 - @gfx.text_width(sub) / 2, y + 30, sub, C_DIM)
    i = 0
    while i < items.size
      ty = y + 52 + i * 18
      @gfx.fill_rect(x + 20, ty - 3, w - 40, 17, i == pick ? C_PICK : FmrbGfx::BLACK)
      @gfx.draw_text(213 - @gfx.text_width(items[i]) / 2, ty, items[i], C_TEXT)
      i += 1
    end
  end

  def draw_banner
    t = @rules.turn
    band("#{@rules.day}日目  #{OWNER_NAME[t]}のターン", C_OWNER[t],
         @caught_up ? "盤が食い違っていたので、相手の盤に合わせました" : nil)
    @caught_up = false
  end

  # A band across the middle of the map: text, and a smaller line under it.
  def band(text, color, sub)
    h = sub ? 44 : 28
    y = BAR_Y / 2 - h / 2
    @gfx.fill_rect(0, y, 426, h, FmrbGfx::BLACK)
    @gfx.fill_rect(0, y, 426, 2, color)
    @gfx.fill_rect(0, y + h - 2, 426, 2, color)
    @gfx.draw_text(213 - @gfx.text_width(text) / 2, y + 8, text, color)
    @gfx.draw_text(213 - @gfx.text_width(sub) / 2, y + 24, sub, C_DIM) if sub
  end
end
