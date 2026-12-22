# Rope and Ruins: a side-scrolling action game. The explorer, a fox in a
# hat, runs, jumps, and has one rope: it catches a hook and swings, or
# lashes out where there is none.
#
# The movement is lib/rr_player.rb (no drawing, 60 steps a second), the
# stage and its canvas lib/rr_map.rb, the stage data/*.txt, the pictures
# data/gfx (made by tools/bake_gfx.rb, which writes lib/rr_art.rb).
#
# What is drawn: the map on a see-through ring canvas over the scenery, and
# the explorer, the rope (a row of dots) and the words as sprites on it.
# The scenery is two canvases of their own, drawn once and slid with
# set_viewport. (Drawn again every frame with draw_tile, a P4-Nano shows ten
# pictures a second: doc/notes.md.) They are made before anything moves.
#
# Keys: left and right run, Z or Space jumps (off the rope too), X the rope,
# up and down take it in and let it out, R back to the flag, N on to
# the next one, L reads the stage's file again, D the timing, Esc quits.

RR_DIR = ((FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("rope_ruins")) || "/app/usr/rope_ruins") + "/"
require RR_DIR + "lib/rr_art"
require RR_DIR + "lib/rr_map"
require RR_DIR + "lib/rr_player"

class RopeRuinsApp < FmrbApp
  FRAME_MS = 33
  W = 426
  H = 240
  KEY = 0x01                 # the see-through colour everywhere
  FAR_W = 768                # the layers' canvases; the scenery repeats after this
  MID_W = 528
  FAR_SPEED = 6              # of 32: how much of the camera's way a layer goes
  MID_SPEED = 14
  LINKS = 14                 # the rope's dots
  BACK = 120                 # frames until a broken target stands again
  INFO_W = 290

  def on_create
    @gfx.clear(FmrbGfx::BLACK)
    @gfx.present
    @stage = "test"
    @map = read_map
    @pl = RrPlayer.new(@map)
    set_edges
    make_layers
    make_front
    @held = {}
    @debug = false
    @tick = 0
    @falls = 0
    @flag = 0
    stand_foes
    @frames = 0
    @sum = 0
    @max = 0
    @late = 0
    @fps_t = Machine.board_millis
    @due = @fps_t
    start_at_flag
    say("Arrows run  Z jump  X rope  R again  N next")
    GC.start
  end

  def read_map
    RrMap.new(File.open(RR_DIR + "data/" + @stage + ".txt", "r") { |f| f.read })
  end

  def set_edges
    @cam_max_x = @map.w * 16 - W
    @cam_max_y = @map.h * 16 - H
  end

  # A sprite for each target of the map.
  def stand_foes
    n = @map.targets.size / 2
    while @foes.size < n
      f = sprite(@frog, 2)
      f.source_rect = [0, 0, 35, 32]
      @foes << f
    end
    i = n
    while i < @foes.size
      @foes[i].move(-600, -600)
      i += 1
    end
    @hits = Array.new(n, 0)      # frames until it stands again
  end

  # The stage's file was changed (tools/stage.rb watch sends it and presses
  # L): show it, going on from here. A mistake in it is told, and the old
  # one stays.
  def reload_map
    m = read_map
    @map = m
    @pl.map = m
    @ring.map = m
    @flag = 0 if @flag >= m.flags.size
    set_edges
    stand_foes
    say("stage read again: #{m.w}x#{m.h}")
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

  # The scenery's two layers on canvases of their own; the map's canvas lies
  # over them.
  def make_layers
    a = create_canvas_gfx(width: FAR_W, height: H, z_offset: 1)
    lay(a, "far_day", 384, FAR_W)
    b = create_canvas_gfx(width: MID_W, height: H, z_offset: 2, transparent: true, transparent_color: KEY)
    lay(b, "mid_day", MID_W, MID_W)
    @layers = [a, b]
  end

  # Fills a canvas w wide with a picture pw wide, side by side.
  def lay(canvas, name, pw, w)
    img = SpriteImage.new(canvas, width: pw, height: H)
    img.load_bmp(picture(name))
    x = 0
    while x < w
      canvas.draw_tile_raw(img.id, 0, 0, pw, H, x, 0)
      x += pw
    end
    canvas.present(0, 0)
    img.destroy                # the canvas has it now
  end

  # The graphics side's copy of a picture.
  def picture(name)
    dest = "/cache/app/rope_ruins/" + name + ".png"
    @gfx.sync_file(RR_DIR + "data/gfx/" + name + ".png", dest: dest)
    dest
  end

  def sheet(name, w, h)
    i = SpriteImage.new(@front, width: w, height: h, transparent_color: KEY, use_transparent: true)
    i.load_bmp(picture(name))
    i
  end

  def make_front
    c = create_canvas_gfx(width: RrRing::W * 16, height: RrRing::H * 16, z_offset: 3, transparent: true, transparent_color: KEY)
    @front = c
    # not see-through: a square is stamped whole, its KEY dots included
    @sheet = SpriteImage.new(c, width: 512, height: 128)
    @sheet.load_bmp(picture("tiles"))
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
    @frog = sheet("frog", 140, 32)
    @foes = []
    @info = SpriteImage.new(c, width: INFO_W, height: 12)
    @info_s = sprite(@info, 9)
  end

  def sprite(image, z) = SpriteInstance.new(@front, image, x: -600, y: -600, z: z)

  # Words at the top left, drawn only when they change.
  def say(text)
    @info.draw do |g|
      g.fill_rect(0, 0, INFO_W, 12, 0x00)
      g.set_font(:default)
      g.draw_text(3, 2, text, 0xFF)
    end
    @info_s.move(4, 4)
  end

  # ---- input --------------------------------------------------------------

  def on_event(ev)
    case ev[:type]
    when :key_down
      sc = ev[:scancode]
      return if @held[sc]
      @held[sc] = true
      case sc
      when FmrbConst::KEY_Z, FmrbConst::KEY_SPACE then @pl.press_jump
      when FmrbConst::KEY_X then @pl.press_rope
      when FmrbConst::KEY_R then start_at_flag
      when FmrbConst::KEY_L then reload_map
      when FmrbConst::KEY_K then start_from_file
      when FmrbConst::KEY_N                 # for trying a place: the next flag
        @flag = (@flag + 2) % @map.flags.size
        start_at_flag
      when FmrbConst::KEY_D
        @debug = !@debug
        @info_s.move(-600, -600) unless @debug
      when FmrbConst::KEY_ESC then stop
      end
    when :key_up
      @held[ev[:scancode]] = false
    end
  end

  # ---- the frame ----------------------------------------------------------

  def on_update
    t0 = Machine.board_millis
    @tick += 1
    step
    draw
    t1 = Machine.board_millis
    d = t1 - t0
    @sum += d
    @max = d if d > @max
    @late += 1 if d > FRAME_MS
    @frames += 1
    if t1 - @fps_t >= 2000
      if @debug
        say("#{@frames * 1000 / (t1 - @fps_t)} fps  #{@sum / @frames} ms  max #{@max}  over #{@late}  falls #{@falls}")
      end
      @frames = 0
      @sum = 0
      @max = 0
      @late = 0
      @fps_t = t1
    end
    @due += FRAME_MS
    w = @due - Machine.board_millis
    if w < 1
      @due = Machine.board_millis
      w = 1
    end
    w
  end

  def step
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
    lash(x, y) if pl.whip > 4 && pl.whip < RrPlayer::WHIP - 3
    if y > @map.h * 16 + 40 || @map.at(x / 16, (y - 4) / 16) == 94
      @falls += 1
      start_at_flag
    end
    follow
  end

  def touch_flags(x, y)
    f = @map.flags
    i = 0
    while i < f.size
      if (x - f[i]).abs < 10 && (y - f[i + 1]).abs < 48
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

  # What stands in the whip's way falls.
  def lash(x, y)
    t = @map.targets
    i = 0
    while i < @hits.size
      d = (t[i * 2] - x) * @pl.face
      if @hits[i] == 0 && d > 0 && d < RrPlayer::WHIP_LONG + 24 && (t[i * 2 + 1] - y).abs < 20
        @hits[i] = BACK
      end
      i += 1
    end
  end

  def start_at_flag
    @pl.put(@map.flags[@flag], @map.flags[@flag + 1])
    look_here
  end

  # The camera goes to the explorer at once.
  def look_here
    @look = 40
    @cam_x = (@pl.x / 256 + @look - W / 2).clamp(0, @cam_max_x) * 16
    @cam_y = (@pl.y / 256 - 150).clamp(0, @cam_max_y) * 16
  end

  # The camera (16 to a pixel) looks a little ahead, and up and down only
  # when there is need.
  def follow
    pl = @pl
    want = pl.face * 40 + pl.vx / 20
    @look += (want - @look).clamp(-3, 3)
    tx = (pl.x / 256 + @look - W / 2).clamp(0, @cam_max_x) * 16
    @cam_x += (tx - @cam_x) / 5
    y = pl.y / 256
    cy = @cam_y / 16
    ty = if pl.ground then y - 160
         elsif y - cy < 80 then y - 80
         elsif y - cy > 190 then y - 190
         else cy
         end
    @cam_y += (ty.clamp(0, @cam_max_y) * 16 - @cam_y) / (y - cy > 190 ? 2 : 6)
  end

  def draw
    vx = @cam_x / 16
    vy = @cam_y / 16
    stamped = @ring.look(vx, vy)
    place(vx, vy)
    @layers[0].set_viewport(vx * FAR_SPEED / 32 % FAR_W, 0, W, H)
    @layers[1].set_viewport(vx * MID_SPEED / 32 % MID_W, 0, W, H)
    @front.present(0, 0) if stamped
    @front.set_viewport(vx % (RrRing::W * 16), vy % (RrRing::H * 16), W, H)
    @gfx.present
  end

  def place(vx, vy)
    pl = @pl
    x = pl.x / 256 - vx
    y = pl.y / 256 - vy
    show_hero(pl)
    @man_s.move(x - RrArt::HERO_W / 2, y - RrArt::HERO_H)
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
    t = @map.targets
    i = 0
    while i < @hits.size
      @hits[i] -= 1 if @hits[i] > 0
      gone = @hits[i] > 10 || (@hits[i] > 0 && (@hits[i] & 2) == 0)
      @foes[i].move(gone ? -600 : t[i * 2] - 17 - vx, t[i * 2 + 1] - 32 - vy)
      i += 1
    end
  end

  # The picture for what the explorer is doing.
  def show_hero(pl)
    n = if pl.whip > 0 || pl.throw > 0 then RrArt::WHIP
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
