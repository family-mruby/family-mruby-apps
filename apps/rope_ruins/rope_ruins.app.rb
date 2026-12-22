# Rope and Ruins: a side-scrolling action game (step 1: the feel, in plain
# boxes). The explorer runs, jumps, and has one rope: it catches a hook and
# swings, or lashes out where there is none.
#
# The movement is lib/rr_player.rb (no drawing, 60 steps a second), the
# stage and its canvas lib/rr_map.rb, the stage data/*.txt.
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
require RR_DIR + "lib/rr_map"
require RR_DIR + "lib/rr_player"

class RopeRuinsApp < FmrbApp
  FRAME_MS = 33
  W = 426
  H = 240
  KEY = 0x01                 # the see-through colour everywhere
  LAYER_W = 512              # the scenery repeats after this
  FAR_SPEED = 6              # of 32: how much of the camera's way a layer goes
  MID_SPEED = 14
  MID_Y = 90                 # the nearer layer's top on the screen
  MID_H = 150
  LINKS = 14                 # the rope's dots
  BACK = 120                 # frames until a broken target stands again
  INFO_W = 260

  def on_create
    @gfx.clear(FmrbGfx::BLACK)
    @gfx.present
    @map = read_map
    @pl = RrPlayer.new(@map)
    set_edges
    make_scenery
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
    RrMap.new(File.open(RR_DIR + "data/test.txt", "r") { |f| f.read })
  end

  def set_edges
    @cam_max_x = @map.w * 16 - W
    @cam_max_y = @map.h * 16 - H
  end

  # A sprite for each target of the map.
  def stand_foes
    n = @map.targets.size / 2
    @foes << sprite(@foe, 2) while @foes.size < n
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

  # ---- pictures (plain boxes for now) -------------------------------------

  # Two layers of scenery as pictures LAYER_W wide, edges meeting.
  def make_scenery
    @far = SpriteImage.new(@gfx, width: LAYER_W, height: H)
    @far.draw do |g|
      sky = [0x4A, 0x4B, 0x6F, 0x93, 0x97]
      i = 0
      while i < 5
        g.fill_rect(0, i * 48, LAYER_W, 48, sky[i])
        i += 1
      end
      i = 0
      while i < 8
        x = i * 64
        t = 70 + (i * 37) % 50
        g.fill_triangle(x - 30, H, x + 32, t, x + 94, H, 0x4E)
        i += 1
      end
      g.fill_triangle(-30, H, 0, 90, 30, H, 0x4E)
      g.fill_triangle(LAYER_W - 30, H, LAYER_W, 90, LAYER_W + 30, H, 0x4E)
    end
    @mid = SpriteImage.new(@gfx, width: LAYER_W, height: MID_H, transparent_color: KEY, use_transparent: true)
    @mid.draw do |g|
      g.fill_rect(0, 0, LAYER_W, MID_H, KEY)
      g.fill_rect(0, 110, LAYER_W, MID_H - 110, 0x29)
      i = 0
      while i < 8
        x = i * 64 + 10
        t = (i * 53) % 60
        g.fill_rect(x, t, 14, MID_H - t, 0x2D)
        g.fill_rect(x - 4, t, 22, 6, 0x52)
        i += 1
      end
    end
  end

  # The two layers on canvases of their own; the map's canvas lies over them.
  def make_layers
    a = create_canvas_gfx(width: LAYER_W, height: H, z_offset: 1)
    a.draw_tile_raw(@far.id, 0, 0, LAYER_W, H, 0, 0)
    a.present(0, 0)
    b = create_canvas_gfx(width: LAYER_W, height: H, z_offset: 2, transparent: true, transparent_color: KEY)
    b.clear(KEY)
    b.draw_tile_raw(@mid.id, 0, 0, LAYER_W, MID_H, 0, MID_Y)
    b.present(0, 0)
    @layers = [a, b]
    @far.destroy               # the canvases have them now
    @mid.destroy
  end

  def make_front
    c = create_canvas_gfx(width: RrRing::W * 16, height: RrRing::H * 16, z_offset: 3, transparent: true, transparent_color: KEY)
    @front = c
    @sheet = SpriteImage.new(c, width: 128, height: 16)
    @sheet.draw do |g|
      g.fill_rect(0, 0, 128, 16, KEY)
      g.fill_rect(16, 0, 32, 16, 0x64)          # stone; the first with grass
      g.draw_rect(16, 0, 16, 16, 0x40)
      g.draw_rect(32, 0, 16, 16, 0x40)
      g.fill_rect(16, 0, 16, 4, 0x34)
      g.fill_rect(48, 0, 16, 5, 0xCC)           # a floor to jump through
      g.fill_rect(48, 5, 16, 2, 0x84)
      g.draw_rect(68, 4, 8, 8, 0xFC)            # a hook
      g.draw_rect(69, 5, 6, 6, 0xFC)
      g.fill_triangle(80, 15, 84, 3, 87, 15, 0xB6)     # spikes
      g.fill_triangle(88, 15, 92, 3, 95, 15, 0xB6)
      g.fill_rect(99, 0, 2, 16, 0xDB)           # a flag
      g.fill_rect(101, 1, 9, 6, 0xE0)
      g.fill_rect(114, 0, 12, 16, 0x1C)         # the goal
    end
    @ring = RrRing.new(c, @map, @sheet.id)
    @man = SpriteImage.new(c, width: 48, height: 22, transparent_color: KEY, use_transparent: true)
    @man.draw do |g|
      g.fill_rect(0, 0, 48, 22, KEY)
      i = 0
      while i < 2                               # facing left, facing right
        x = i * 24 + 6
        g.fill_rect(x + 1, 0, 10, 7, 0xF9)
        g.fill_rect(x, 0, 12, 3, 0x88)
        g.fill_rect(x + 1, 7, 10, 9, 0x2B)
        g.fill_rect(x + 2, 16, 3, 6, 0x64)
        g.fill_rect(x + 7, 16, 3, 6, 0x64)
        g.fill_rect(i == 0 ? x + 2 : x + 8, 3, 2, 2, 0x20)
        i += 1
      end
    end
    @man_s = sprite(@man, 5)
    dot = SpriteImage.new(c, width: 3, height: 3)
    dot.draw { |g| g.fill_rect(0, 0, 3, 3, 0xF5) }
    @dots = Array.new(LINKS) { sprite(dot, 4) }
    glow = SpriteImage.new(c, width: 16, height: 16, transparent_color: KEY, use_transparent: true)
    glow.draw do |g|
      g.fill_rect(0, 0, 16, 16, KEY)
      g.draw_rect(0, 0, 16, 16, 0xFF)
      g.draw_rect(1, 1, 14, 14, 0xFC)
    end
    @glow = sprite(glow, 3)
    @foe = SpriteImage.new(c, width: 14, height: 16)
    @foe.draw do |g|
      g.fill_rect(0, 0, 14, 16, 0xA0)
      g.fill_rect(3, 4, 3, 3, 0xFF)
      g.fill_rect(9, 4, 3, 3, 0xFF)
    end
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
      if @hits[i] == 0 && d > 0 && d < RrPlayer::WHIP_LONG + 7 && (t[i * 2 + 1] - y).abs < 20
        @hits[i] = BACK
      end
      i += 1
    end
  end

  def start_at_flag
    @pl.put(@map.flags[@flag], @map.flags[@flag + 1])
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
    @layers[0].set_viewport(vx * FAR_SPEED / 32 % LAYER_W, 0, W, H)
    @layers[1].set_viewport(vx * MID_SPEED / 32 % LAYER_W, 0, W, H)
    @front.present(0, 0) if stamped
    @front.set_viewport(vx % (RrRing::W * 16), vy % (RrRing::H * 16), W, H)
    @gfx.present
  end

  def place(vx, vy)
    pl = @pl
    x = pl.x / 256 - vx
    y = pl.y / 256 - vy
    @man_s.source_rect = [pl.face > 0 ? 24 : 0, 0, 24, 22] if pl.face != @man_face
    @man_face = pl.face
    @man_s.move(x - 12, y - 22)
    hy = y - RrPlayer::HAND
    if pl.rope
      ex = pl.ax / 256 - vx
      ey = pl.ay / 256 - vy
      sag = 0
      if pl.throw > 0            # still on its way
        k = RrPlayer::THROW - pl.throw + 1
        ex = x + (ex - x) * k / (RrPlayer::THROW + 1)
        ey = hy + (ey - hy) * k / (RrPlayer::THROW + 1)
      else
        d = Math.sqrt((ex - x) * (ex - x) + (ey - hy) * (ey - hy)).to_i
        sag = (pl.len / 256 - d).clamp(0, 40)
      end
      rope(x, hy, ex, ey, sag)
    elsif pl.whip > 0
      t = RrPlayer::WHIP - pl.whip
      n = t < 6 ? t * RrPlayer::WHIP_LONG / 6 : (t < 11 ? RrPlayer::WHIP_LONG : (RrPlayer::WHIP - t) * RrPlayer::WHIP_LONG / 5)
      rope(x, hy, x + pl.face * n, hy + (t < 6 ? t - 6 : 2), t < 6 ? -10 : 0)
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
      @foes[i].move(gone ? -600 : t[i * 2] - 7 - vx, t[i * 2 + 1] - 16 - vy)
      i += 1
    end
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
