# Rope and Ruins: a side-scrolling action game. The explorer, a fox in a
# hat, runs, jumps, and has one rope: it catches a hook and swings, or
# lashes out where there is none.
#
# The movement is lib/rr_player.rb (no drawing, 60 steps a second), the
# camera lib/rr_camera.rb, the stage and its canvas lib/rr_map.rb, the stage
# data/*.txt, the pictures data/gfx (made by tools/bake_gfx.rb, which writes
# lib/rr_art.rb). The creatures, the coins and what they do are
# lib/rr_world.rb, shown by lib/rr_things.rb; the guardian at the end is
# lib/rr_boss.rb and lib/rr_boss_view.rb.
#
# What is drawn: the map on a see-through ring canvas over the scenery, and
# the explorer, the rope (a row of dots) and the words as sprites on it.
# The scenery is two canvases of their own, drawn once and slid with
# set_viewport. (Drawn again every frame with draw_tile, a P4-Nano shows ten
# pictures a second: doc/notes.md.) They are made before anything moves.
#
# Keys: left and right run, Z or Space jumps (off the rope too), X the rope,
# up and down take it in and let it out, P or Esc pauses. For work on the
# game: R back to the flag, N on to the next one, L reads the stage's file
# again, K starts where the stage editor says, D shows the timing.

RR_DIR = ((FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("rope_ruins")) || "/app/usr/rope_ruins") + "/"
require RR_DIR + "lib/rr_art"
require RR_DIR + "lib/rr_map"
require RR_DIR + "lib/rr_player"
require RR_DIR + "lib/rr_camera"
require RR_DIR + "lib/rr_boss"
require RR_DIR + "lib/rr_world"
require RR_DIR + "lib/rr_boss_view"
require RR_DIR + "lib/rr_things"

class RopeRuinsApp < FmrbApp
  FRAME_MS = 33
  SHOW_AT = 17               # ms from a frame's beginning to its showing
  W = 426
  H = 240
  KEY = 0x01                 # the see-through colour everywhere
  FAR_W = 768                # the layers' canvases; the scenery repeats after this
  MID_W = 528
  MID_H = H - RrArt::MID_TOP
  FAR_SPEED = 6              # of 32: how much of the camera's way a layer goes
  MID_SPEED = 14
  WATER_W = 512
  STAGES = ["stage1", "stage2", "stage3"]
  LINKS = 14                 # the rope's dots
  PANEL_W = 240
  PANEL_H = 120
  SIGN_W = 300
  HURT_FACE = 16             # frames of the face after a hurt
  INFO_W = 290
  END_W = 236                # the words' part of the last picture

  def on_create
    @gfx.clear(FmrbGfx::BLACK)
    @gfx.present
    @stage = STAGES[0]
    @theme = nil
    @ja = FmrbI18n.lang == "ja"
    @map = read_map
    @pl = RrPlayer.new(@map)
    @cam = RrCamera.new
    @cam.size(@map.w * 16, @map.h * 16)
    make_layers
    make_front
    look_like(@map.theme)
    @held = {}
    @debug = false
    @tick = 0
    @falls = 0
    @flag = 0
    new_world
    @mode = :play              # :pause, :clear, :load, :end
    @next = nil                # the stage to go to, or :end
    @scores = []               # of each stage: seconds, coins, all coins, jewels, all jewels, falls
    @began = Machine.board_millis
    @frames = 0
    @sum = 0
    @max = 0
    @late = 0
    @fps_t = Machine.board_millis
    @due = @fps_t
    @made = false
    start_at_flag
    GC.start
  end

  def read_map
    RrMap.new(File.open(RR_DIR + "data/" + @stage + ".txt", "r") { |f| f.read })
  end

  def new_world
    @world = RrWorld.new(@map)
    @things.world = @world
  end

  # The stage's file was changed (tools/stage.rb watch sends it and presses
  # L): show it, going on from here. A mistake in it is told, and the old
  # one stays.
  def reload_map
    m = read_map
    look_like(m.theme)
    @map = m
    @pl.map = m
    @ring.map = m
    @flag = 0 if @flag >= m.flags.size
    @mode = :play
    @panel_s.move(-600, -600)
    @cam.size(m.w * 16, m.h * 16)
    new_world
    if @debug
      say("stage read again: #{m.w}x#{m.h}")
    else
      @info_s.move(-600, -600)     # what was wrong with it before is put right
    end
    GC.start
  rescue => e
    say(e.message)
  end

  # For the stage editor (tools/editor.rb), which writes data/start.txt (a
  # stage's name, a column, a row) and presses K: that stage, from there.
  def start_from_file
    a = File.open(RR_DIR + "data/start.txt", "r") { |f| f.read }.split(" ")
    @stage = a[0]
    reload_map
    @pl.put(a[1].to_i * 16 + 8, a[2].to_i * 16 + 16)
    look_here
  rescue => e
    say(e.message)
  end

  # ---- pictures -----------------------------------------------------------

  # The scenery's two layers and the rising water on canvases of their own;
  # the map's canvas lies over them, so stone hides the water.
  def make_layers
    a = create_canvas_gfx(width: FAR_W, height: H, z_offset: 1)
    b = create_canvas_gfx(width: MID_W, height: MID_H, z_offset: 2, transparent: true, transparent_color: KEY)
    @layers = [a, b]
    @water_c = create_canvas_gfx(width: WATER_W, height: H, z_offset: 3, transparent: true, transparent_color: KEY)
    lay(@water_c, "water", WATER_W, WATER_W, H, H)
    @water_c.set_visible(false)
    @flood = false               # is it in sight
  end

  # Fills a canvas w wide with a picture pw wide and h high, side by side, and
  # puts it y down the screen.
  def lay(canvas, name, pw, w, h, y)
    img = SpriteImage.new(canvas, width: pw, height: h)
    img.load_bmp(picture(name))
    canvas.clear(KEY)
    x = 0
    while x < w
      canvas.draw_tile_raw(img.id, 0, 0, pw, h, x, 0)
      x += pw
    end
    canvas.present(0, y)
    img.destroy                # the canvas has it now
  end

  # The pictures for a stage's look ("day", "cave", "dusk"), if others are there now.
  def look_like(theme)
    return if theme == @theme
    @theme = theme
    @front.set_visible(true)       # the last picture hides these
    @layers[1].set_visible(true)
    lay(@layers[0], "far_" + theme, 384, FAR_W, H, 0)
    lay(@layers[1], "mid_" + theme, MID_W, MID_W, MID_H, RrArt::MID_TOP)
    @mid_y = RrArt::MID_TOP
    @sheet.load_bmp(picture("tiles_" + theme))
    @living.load_bmp(picture("things_" + theme))
  end

  # The graphics side's copy of a picture.
  def picture(name)
    dest = "/cache/app/rope_ruins/" + name + ".png"
    raise "no room to copy #{name}.png (storage full?)" unless @gfx.sync_file(RR_DIR + "data/gfx/" + name + ".png", dest: dest)
    dest
  end

  def sheet(name, w, h)
    i = SpriteImage.new(@front, width: w, height: h, transparent_color: KEY, use_transparent: true)
    i.load_bmp(picture(name))
    i
  end

  def make_front
    c = create_canvas_gfx(width: RrRing::W * 16, height: RrRing::H * 16, z_offset: 4, transparent: true, transparent_color: KEY)
    @front = c
    # not see-through: a square is stamped whole, its KEY dots included
    @sheet = SpriteImage.new(c, width: 512, height: 128)
    @ring = RrRing.new(c, @map, @sheet.id)
    @man_s = sprite(sheet("hero", 544, 64), 5)
    @cell = -1
    @ran = 0                     # how far it ran, for the legs
    a = SpriteImage.new(c, width: 3, height: 3)
    a.draw { |g| g.fill_rect(0, 0, 3, 3, 0x64); g.fill_rect(0, 0, 2, 2, 0xF5) }
    b = SpriteImage.new(c, width: 3, height: 3)
    b.draw { |g| g.fill_rect(0, 0, 3, 3, 0x64); g.fill_rect(1, 0, 2, 2, 0xD1) }
    i = 0
    @dots = Array.new(LINKS) do
      i += 1
      sprite(i.odd? ? a : b, 6)
    end
    glow = SpriteImage.new(c, width: 16, height: 16, transparent_color: KEY, use_transparent: true)
    glow.draw do |g|
      g.fill_rect(0, 0, 16, 16, KEY)
      g.draw_circle(8, 10, 6, 0xFF)
      g.draw_circle(8, 10, 5, 0xFE)
    end
    @glow = sprite(glow, 3)
    @living = SpriteImage.new(c, width: 1040, height: 84, transparent_color: KEY, use_transparent: true)
    @things = RrThings.new(c, @living, sheet("items", 896, 32), sheet("spikes", 140, 96),
                           sheet("boss", RrArt::BODY_W * 3 + RrArt::ARM_W * 3, RrArt::BOSS_H * 2))
    @info = SpriteImage.new(c, width: INFO_W, height: 12)
    @info_s = sprite(@info, 30)
    @sign = SpriteImage.new(c, width: SIGN_W, height: 18)
    @sign_s = sprite(@sign, 21)
    @sign_n = -1
    @panel = SpriteImage.new(c, width: PANEL_W, height: PANEL_H)
    @panel_s = sprite(@panel, 25)
  end

  def sprite(image, z) = SpriteInstance.new(@front, image, x: -600, y: -600, z: z)

  # Words for work on the game, at the bottom.
  def say(text)
    @info.draw do |g|
      g.fill_rect(0, 0, INFO_W, 12, 0x00)
      g.set_font(:default)
      g.draw_text(3, 2, text, 0xFF)
    end
    @info_s.move(4, 224)
  end

  # What a sign says, while the explorer stands by it.
  def read_sign(x, y)
    l = @map.signs
    n = -1
    i = 0
    while i < l.size
      n = i / 2 if (x - l[i]).abs < 52 && (y - l[i + 1]).abs < 40
      i += 2
    end
    return if n == @sign_n
    @sign_n = n
    w = n >= 0 ? @map.words[n] : nil
    return @sign_s.move(-600, -600) if w.nil?
    t = @ja ? w[0] : (w[1] || w[0])
    @sign.draw do |g|
      g.fill_rect(0, 0, SIGN_W, 18, 0x44)
      g.draw_rect(0, 0, SIGN_W, 18, 0xD1)
      write(g, SIGN_W, 3, t, 0xFF)
    end
    @sign_s.move((W - SIGN_W) / 2, 32)
  end

  # A line of Japanese or English in the middle of w dots, from x on.
  def write(g, w, y, text, color, x = 0)
    if @ja
      g.set_font(:ja, 12)
    else
      g.set_font(:default)
    end
    g.draw_text(x + (w - wide(text)) / 2, y, text, color)
    g.set_font(:default)
  end

  # How wide a line comes out: 6 dots a letter, 12 a Japanese one.
  def wide(text)
    n = 0
    text.each_char { |c| n += c.bytesize > 1 ? 12 : 6 }
    n
  end

  # Lines in the middle of the screen: [text, colour] each.
  def panel(lines)
    @panel.draw do |g|
      g.fill_rect(0, 0, PANEL_W, PANEL_H, 0x44)
      g.draw_rect(0, 0, PANEL_W, PANEL_H, 0xD1)
      g.draw_rect(2, 2, PANEL_W - 4, PANEL_H - 4, 0x88)
      i = 0
      while i < lines.size
        write(g, PANEL_W, 10 + i * 17, lines[i][0], lines[i][1])
        i += 1
      end
    end
    @panel_s.move((W - PANEL_W) / 2, 64)
  end

  # ---- input --------------------------------------------------------------

  def on_event(ev)
    case ev[:type]
    when :key_down
      sc = ev[:scancode]
      return if @held[sc]
      @held[sc] = true
      return key_in_panel(sc) if @mode != :play
      case sc
      when FmrbConst::KEY_Z, FmrbConst::KEY_SPACE then @pl.press_jump
      when FmrbConst::KEY_X then @pl.press_rope
      when FmrbConst::KEY_P, FmrbConst::KEY_ESC then pause
      when FmrbConst::KEY_R then start_at_flag
      when FmrbConst::KEY_L then reload_map
      when FmrbConst::KEY_K then start_from_file
      when FmrbConst::KEY_N
        @flag = (@flag + 2) % @map.flags.size
        start_at_flag
      when FmrbConst::KEY_D
        @debug = !@debug
        @info_s.move(-600, -600) unless @debug
      end
    when :key_up
      @held[ev[:scancode]] = false
    end
  end

  def pause
    @mode = :pause
    @paused_at = Machine.board_millis
    panel([[@ja ? "一時停止" : "PAUSE", 0xFC], ["", 0], [@ja ? "Enter  つづける" : "Enter  go on", 0xFF], [@ja ? "Esc  やめる" : "Esc  quit", 0xFF]])
  end

  def key_in_panel(sc)
    case sc
    when FmrbConst::KEY_K then start_from_file
    when FmrbConst::KEY_ESC then stop
    when FmrbConst::KEY_P, FmrbConst::KEY_ENTER
      if @mode == :pause
        @began += Machine.board_millis - @paused_at
        @mode = :play
        @panel_s.move(-600, -600)
      elsif @mode == :clear && @tick - @cleared > 20
        go_to((STAGES.index(@stage) || -1) + 1)
      elsif @mode == :end && sc == FmrbConst::KEY_ENTER
        @next = STAGES[0]
      end
    end
  end

  # Out of the door.
  def clear_stage
    @mode = :clear
    @cleared = @tick
    s = (Machine.board_millis - @began) / 1000
    w = @world
    n = (STAGES.index(@stage) || -1) + 1
    @scores[n - 1] = [s, w.got_coins, @map.coins.size / 2, w.got_jewels, @map.jewels.size / 2, @falls] if n > 0
    lines = [[@ja ? "ステージ#{n} クリア" : "STAGE #{n} CLEAR", 0xFC],
             [(@ja ? "時間  " : "Time  ") + clock(s), 0xFF],
             [(@ja ? "コイン  " : "Coins  ") + "#{w.got_coins} / #{@map.coins.size / 2}", 0xFF],
             [(@ja ? "隠し宝  " : "Jewels  ") + "#{w.got_jewels} / #{@map.jewels.size / 2}", 0xFF],
             [(@ja ? "やられた回数  " : "Falls  ") + @falls.to_s, 0xFF],
             [n < STAGES.size ? (@ja ? "Enter  次のステージへ" : "Enter  next stage") : (@ja ? "Enter  つぎへ" : "Enter  go on"), 0xB6]]
    panel(lines)
    GC.start
  end

  def clock(s) = "#{s / 60}:#{s % 60 < 10 ? "0" : ""}#{s % 60}"

  # The last picture and what all the stages came to, on the far canvas; the
  # others are hidden.
  def show_end
    sum = Array.new(6, 0)
    @scores.each { |s| 6.times { |i| sum[i] += s[i] } if s }
    c = @layers[0]
    lay(c, sum[3] >= STAGES.size * 3 ? "ending_all" : "ending", W, W, H, 0)
    lines = [[@ja ? "遺跡の旅  おわり" : "THE END", 0xFC],
             [(@ja ? "時間  " : "Time  ") + clock(sum[0]), 0xFF],
             [(@ja ? "コイン  " : "Coins  ") + "#{sum[1]} / #{sum[2]}", 0xFF],
             [(@ja ? "隠し宝  " : "Jewels  ") + "#{sum[3]} / #{sum[4]}", 0xFF],
             [(@ja ? "やられた回数  " : "Falls  ") + sum[5].to_s, 0xFF],
             [@ja ? "Enter  はじめから" : "Enter  from the start", 0xDB]]
    i = 0
    while i < lines.size
      t = lines[i][0]
      write(c, END_W, 139 + i * 15, t, 0x00, W - END_W + 1)
      write(c, END_W, 138 + i * 15, t, lines[i][1], W - END_W)
      i += 1
    end
    c.present(0, 0)
    c.set_viewport(0, 0, W, H)
    @layers[1].set_visible(false)
    @water_c.set_visible(false)
    @flood = false
    @front.set_visible(false)
    @gfx.present
    @theme = nil                   # whichever stage comes next, its pictures are read
    @mode = :end
    GC.start
  end

  # Nothing moves; Enter begins again.
  def end_waits
    if @next
      s = @next
      @next = nil
      @scores.clear
      play(s)
      @held.clear
      @due = Machine.board_millis
    end
    FRAME_MS
  end

  # Tells which stage is next; on_update begins it once that is on the
  # screen, as a new look's pictures take seconds on a board.
  def go_to(n)
    @mode = :load
    if n >= STAGES.size
      @next = :end
      return panel([["", 0], ["", 0], ["", 0], ["...", 0xFF]])
    end
    @next = STAGES[n]
    panel([["", 0], ["", 0], [@ja ? "ステージ#{n + 1}" : "STAGE #{n + 1}", 0xFC], [@ja ? "準備中..." : "Loading...", 0xFF]])
  end

  # A stage from its beginning.
  def play(stage)
    @stage = stage
    @map = read_map
    look_like(@map.theme)
    @pl.map = @map
    @ring.map = @map
    @cam.size(@map.w * 16, @map.h * 16)
    @mode = :play
    @panel_s.move(-600, -600)
    @flag = 0
    @falls = 0
    new_world
    start_at_flag
    @began = Machine.board_millis
  end

  # ---- the frame ----------------------------------------------------------

  # A frame is made, then shown SHOW_AT after it began, by an update of its
  # own: making one takes 6 to 20 ms on a P4-Nano, and shown as soon as each
  # was ready they came at uneven times and one in twenty was never seen.
  def on_update
    t = Machine.board_millis
    if @made
      @made = false
      show
      if @next
        @next == :end ? show_end : play(@next)
        @held.clear            # a key let go meanwhile may not have been told
        @next = nil
        @due = Machine.board_millis
      end
      @due += FRAME_MS
      return wait_for(@due)
    end
    @tick += 1
    return end_waits if @mode == :end
    step
    draw
    @made = true
    count(t)
    wait_for(@due + SHOW_AT)
  end

  # Milliseconds until then. Far behind, the count begins again from now.
  def wait_for(at)
    w = at - Machine.board_millis
    return w if w > 0
    @due -= w if w < -FRAME_MS
    1
  end

  # The timing for D, from when the frame began.
  def count(t0)
    t1 = Machine.board_millis
    d = t1 - t0
    @sum += d
    @max = d if d > @max
    @late += 1 if d > SHOW_AT
    @frames += 1
    return if t1 - @fps_t < 2000
    if @debug
      say("#{@frames * 1000 / (t1 - @fps_t)} fps  #{@sum / @frames} ms  max #{@max}  late #{@late}  falls #{@falls}")
    end
    @frames = 0
    @sum = 0
    @max = 0
    @late = 0
    @fps_t = t1
  end

  def step
    return if @mode != :play
    pl = @pl
    h = @held
    dx = 0
    dx -= 1 if h[FmrbConst::KEY_LEFT]
    dx += 1 if h[FmrbConst::KEY_RIGHT]
    dy = 0
    dy -= 1 if h[FmrbConst::KEY_UP]
    dy += 1 if h[FmrbConst::KEY_DOWN]
    jump = h[FmrbConst::KEY_Z] || h[FmrbConst::KEY_SPACE]
    pl.step(dx, dy, jump)
    pl.step(dx, dy, jump)
    pl.look_for_hook
    x = pl.x / 256
    y = pl.y / 256
    touch_flags(x, y)
    read_sign(x, y)
    if @world.step(pl) || y > @map.h * 16 + 40
      @falls += 1
      start_at_flag
    elsif @map.goal_x && pl.ground && x > @map.goal_x + 6 && (y - @map.goal_y).abs < 8
      clear_stage
    end
    f = @world.changed
    if f.size > 0                # a floor cracked, fell or came back
      i = 0
      while i < f.size
        @ring.again(f[i], f[i + 1])
        i += 2
      end
      f.clear
    end
    @cam.follow(pl.x / 256, pl.y / 256, pl.ground, pl.rope)
  end

  def touch_flags(x, y)
    f = @map.flags
    i = 0
    while i < f.size
      if (x - f[i]).abs < 10 && (y - f[i + 1]).abs < 48
        @world.heal if i != @flag
        @flag = i
        @map.raise_flag(i) do |fx, fy|
          @ring.again(fx, fy)
          @ring.again(fx, fy - 1)
        end
        return
      end
      i += 2
    end
  end

  def start_at_flag
    @pl.put(@map.flags[@flag], @map.flags[@flag + 1])
    @world.again(@map.flags[@flag + 1])
    look_here
    GC.start
  end

  # The camera goes to the explorer at once.
  def look_here
    @cam.jump_to(@pl.x / 256, @pl.y / 256, @pl.face)
  end

  def draw
    @vx = @cam.x
    @vy = @cam.y
    @stamped = @ring.look(@vx, @vy)
    place(@vx, @vy)
  end

  def show
    vx = @vx
    vy = @vy
    cave = @theme == "cave"
    @layers[0].set_viewport(vx * FAR_SPEED / 32 % FAR_W, cave ? vy * FAR_SPEED / 32 % H : 0, W, H)
    show_mid(vx, @theme != "day" ? RrArt::MID_TOP + (@map.h * 16 - H - vy) * MID_SPEED / 32 : RrArt::MID_TOP)
    show_water(vx, vy)
    @front.present(0, 0) if @stamped
    @front.set_viewport(vx % (RrRing::W * 16), vy % (RrRing::H * 16), W, H)
    @gfx.present
  end

  # The nearer scenery, its top y down the screen: in a cave it stays below as
  # the explorer climbs.
  def show_mid(vx, y)
    c = @layers[1]
    if y != @mid_y
      c.set_visible(y < H) if (y < H) != (@mid_y < H)
      c.present(0, y) if y < H
      @mid_y = y
    end
    c.set_viewport(vx * MID_SPEED / 32 % MID_W, 0, W, (H - y).clamp(1, MID_H)) if y < H
  end

  # The rising water, as much of it as is in sight.
  def show_water(vx, vy)
    y = @world.water ? @world.water - 4 - vy : H
    y = 0 if y < 0
    if (y < H) != @flood
      @flood = y < H
      @water_c.set_visible(@flood)
    end
    return unless @flood
    @water_c.set_viewport((vx + @tick / 2) % WATER_W, 0, W, H - y)
    @water_c.present(0, y)
  end

  def place(vx, vy)
    pl = @pl
    x = pl.x / 256 - vx
    y = pl.y / 256 - vy
    show_hero(pl)
    blink = @mode == :play && @world.safe > 0 && @world.safe < RrWorld::SAFE - HURT_FACE && (@tick & 2) == 0
    @man_s.move(blink ? -600 : x - RrArt::HERO_W / 2, y - RrArt::HERO_H)
    hx = x + pl.face * 14        # the paw: out ahead, or up on the rope
    hy = y - 11
    if pl.rope
      if pl.throw == 0
        hx = x + pl.face * 9
        hy = y - 28
      end
      ex = pl.ax / 256 - vx
      ey = pl.ay / 256 - vy
      sag = 0
      if pl.throw > 0            # still on its way
        k = RrPlayer::THROW - pl.throw + 1
        ex = hx + (ex - hx) * k / (RrPlayer::THROW + 1)
        ey = hy + (ey - hy) * k / (RrPlayer::THROW + 1)
      else
        dx = ex - x
        dy = ey - (y - RrPlayer::HAND)
        sag = (pl.len / 256 - Math.sqrt(dx * dx + dy * dy).to_i).clamp(0, 40)
      end
      rope(hx, hy, ex, ey, sag)
    elsif pl.whip > 0
      t = RrPlayer::WHIP - pl.whip
      n = t < 6 ? t * RrPlayer::WHIP_LONG / 6 : (t < 11 ? RrPlayer::WHIP_LONG : (RrPlayer::WHIP - t) * RrPlayer::WHIP_LONG / 5)
      rope(hx, hy, hx + pl.face * n, hy + (t < 6 ? t - 6 : 2), t < 6 ? -10 : 0)
    elsif @roped
      i = 0
      while i < LINKS
        @dots[i].move(-600, -600)
        i += 1
      end
      @roped = false
    end
    if pl.near >= 0 && !pl.rope
      @glow.move(@map.hooks[pl.near] - 8 - vx, @map.hooks[pl.near + 1] - 8 - vy)
      @glowing = true
    elsif @glowing
      @glow.move(-600, -600)
      @glowing = false
    end
    @things.show(@map, vx, vy)
  end

  # The picture for what the explorer is doing.
  def show_hero(pl)
    n = if @mode == :clear then RrArt::GLAD
        elsif @world.safe > RrWorld::SAFE - HURT_FACE && !pl.rope then RrArt::HURT
        elsif pl.whip > 0 || pl.throw > 0 then RrArt::WHIP
        elsif pl.rope then RrArt::SWING
        elsif !pl.ground then pl.vy < 0 ? RrArt::UP : RrArt::DOWN
        elsif pl.vx.abs > 60
          @ran += pl.vx.abs
          RrArt::RUN + @ran / 2600 % 6
        else
          @ran = 0
          RrArt::IDLE + @tick / 7 % 4
        end
    n += 100 if pl.face < 0
    return if n == @cell
    @cell = n
    @man_s.source_rect = [n % 100 * RrArt::HERO_W, n >= 100 ? RrArt::HERO_H : 0, RrArt::HERO_W, RrArt::HERO_H]
  end

  # The dots in a row from the hand to (ex, ey), hanging by sag.
  def rope(x, y, ex, ey, sag)
    @roped = true
    i = 0
    while i < LINKS
      k = i + 1
      s = sag == 0 ? 0 : sag * 4 * k * (LINKS - k) / (LINKS * LINKS)
      @dots[i].move(x + (ex - x) * k / LINKS - 1, y + (ey - y) * k / LINKS + s - 1)
      i += 1
    end
  end
end
