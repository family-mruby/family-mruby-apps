# Vector Wing: a wireframe 3D rail shooter of three stages.
#
# The 3D work is the firmware's: shapes are FmrbGfx::Mesh (points and edges
# held in C), the view is an FmrbGfx::Camera3D, and @gfx.draw_mesh /
# draw_lines3d turn, cut, project, fog and draw in one call each. Ruby only
# keeps where things are. Angles are 1024 a turn, scale 256 is 1x.
#
# The world: the camera looks down +z, the ship flies at a fixed z and moves
# in x and y; enemies and scenery come from the far fog toward the camera.
# The shapes and the stage scripts are lib/vw_data.rb, the bosses
# lib/vw_boss.rb (and 2, 3), stage 3's walls lib/vw_trench.rb, the end
# lib/vw_ending.rb.
#
# The title is lib/vw_title.rb, the music and the effects lib/vw_sound.rb.
#
# Keys: arrows move, Z or Space shoots (hold for more), X drops a bomb, P or
# Esc pauses, Enter goes on after a stage or the game is over.
#
# For work on the game only, with debug = true in its settings file
# (/home/vector_wing.toml): D shows the frame timing, and then B jumps to the
# boss and N to the next stage or the end (such a game's score is not kept).
# Without that line these keys do nothing.

VW_DIR = ((FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("vector_wing")) || "/app/usr/vector_wing") + "/"
require VW_DIR + "lib/vw_data"
require VW_DIR + "lib/vw_boss"
require VW_DIR + "lib/vw_boss2"
require VW_DIR + "lib/vw_boss3"
require VW_DIR + "lib/vw_trench"
require VW_DIR + "lib/vw_ending"
require VW_DIR + "lib/vw_sound"
require VW_DIR + "lib/vw_title"
require VW_DIR + "lib/pad_keys"

# One enemy: its kind, where it is, where it started (bx, by), and its clock
# (t counts frames; below 0 it is waiting its turn in a formation). vx and vy
# are a small rock's drift.
class VwEnemy
  attr_accessor :on, :kind, :x, :y, :z, :bx, :by, :t, :hp, :fire, :flash, :phase, :vx, :vy

  def initialize
    @on = false
    @kind = 0
    @x = 0
    @y = 0
    @z = 0
    @bx = 0
    @by = 0
    @t = 0
    @hp = 0
    @fire = 0
    @flash = 0
    @phase = 0
    @vx = 0
    @vy = 0
  end
end

class VectorWingApp < FmrbApp
  FRAME_MS = 33
  GROUND = -60               # the ground's height
  GRID = 60                  # grid spacing
  FAR = 1500                 # how far the grid reaches (and where the fog is whole)
  GRID_X = 480               # the grid's half width
  CROSS = 25                 # FAR / GRID: cross lines on the ground
  LONG = 17                  # 2 * GRID_X / GRID + 1: lines into the distance
  SHIP_Z = 130               # the ship's distance ahead of the camera
  SPEED = 12                 # how far the world moves a frame
  LIMIT_X = 120              # how far the ship may go
  LIMIT_Y_LO = -40
  LIMIT_Y_HI = 60
  ROLL_STEP = 28             # about 10 degrees of roll a step (1024 a turn)
  SPAWN_Z = 1700             # things start in the fog
  CAM_UP = 36                # the camera's height over the ship's half

  SHOTS = 12
  SHOT_SPEED = 48
  SHOT_LEN = 90
  SHOT_GAP = 5               # frames between shots while the key is held
  ENEMIES = 24
  BULLETS = 16
  BULLET_SPEED = 22          # how far an enemy bullet comes a frame
  DEBRIS = 160               # flying lines at once
  FX_MAX = SHOTS * 3 + BULLETS * 3 + DEBRIS
  PROPS = 24
  STARS = 40
  RESPAWN_INV = 150          # frames a new ship cannot be hurt
  SHIELD_MAX = 4
  LIVES = 3
  BOMBS = 2                  # to each ship
  BOMB_HITS = 8              # shots' worth on a boss
  WAVE_T = 24                # how long a bomb's light goes on
  SHIP_BONUS = 2000          # for each ship left at the end
  RETICLE_C = 0x10           # a dim green, not to outshine what it aims at
  PARKED = -1000             # a line with both ends here lies behind the camera

  # enemy kinds
  DART = 0                   # comes straight
  WOBBLE = 1                 # sways side to side
  GUNNER = 2                 # slows down and shoots
  WING = 3                   # five in a line, weaving
  ROCK = 4                   # breaks into three small ones
  PEBBLE = 5                 # a small rock, drifting
  CHASER = 6                 # bends toward the ship
  CANNON = 7                 # stands on the ground and shoots
  RADIUS = [22, 26, 28, 22, 34, 17, 22, 26]
  HP = [1, 1, 3, 1, 3, 1, 1, 2]
  SCORE = [100, 150, 300, 200, 100, 50, 250, 200]
  COLOR = [0xE0, 0xF0, 0xE3, 0xFC, 0xB1, 0xB1, 0xEB, 0xE3]

  # scenery and items
  MOUNTAIN = 0               # beside the way, only to look at
  TALL = 1                   # a tower too high to fly over
  SHORT = 2                  # a tower to fly over
  GATE = 3                   # fly through for a bonus and a ring
  RING = 4                   # gives back a shield
  BEAM = 5                   # across the trench: over or under it
  SLAB_L = 6                 # from a wall past the middle: round it
  SLAB_R = 7
  BLOCK = 8                  # a building, only to look at
  PROP_COLOR = [0x88, 0xB6, 0xB6, 0x5B, 0x7E, 0xD4, 0xD4, 0xD4, 0x6E]
  TOWER_TOP = [0, GROUND + 140, GROUND + 80]

  def on_create
    FmrbApp.set_cursor_visible(false)      # played with keys only
    @w = @user_area_width
    @h = @user_area_height
    @cam = FmrbGfx::Camera3D.new(focal: 220, cx: @w / 2, cy: @h / 3,
                                 near: 12, far: 2000,
                                 fog_near: 500, fog_far: FAR, fog_color: 0)
    @ship = FmrbGfx::Mesh.new(VwData::SHIP[0], VwData::SHIP[1], 0x1F)
    @meshes = []
    i = 0
    while i < VwData::ENEMY.size
      @meshes << FmrbGfx::Mesh.new(VwData::ENEMY[i][0], VwData::ENEMY[i][1], COLOR[i])
      i += 1
    end
    @prop_meshes = []
    i = 0
    while i < VwData::PROP.size
      @prop_meshes << FmrbGfx::Mesh.new(VwData::PROP[i][0], VwData::PROP[i][1], PROP_COLOR[i])
      i += 1
    end
    @sin = Array.new(256, 0)   # sin * 256, 256 a turn
    i = 0
    while i < 256
      @sin[i] = (Math.sin(i * 3.14159265 / 128) * 256).round
      i += 1
    end
    @bosses = [VwBoss.new(self, @sin), VwBattleship.new(self, @sin), VwCore.new(self, @sin)]
    @wave_mesh = FmrbGfx::Mesh.new(VwData::WAVE[0], VwData::WAVE[1], 0xFF)
    @trench = VwTrench.new
    @ending = VwEnding.new(self, @ship)
    @stars = Array.new(STARS * 6, 0)
    @star_c = Array.new(STARS, 0xFF)
    i = 0
    while i < STARS
      place_star(i * 6, 20 + rand(FAR))
      @star_c[i] = [0xFF, 0xB6, 0x9B, 0xDA][i & 3]
      i += 1
    end
    @grid = Array.new((CROSS + LONG) * 6, 0)
    @enemies = Array.new(ENEMIES) { VwEnemy.new }
    @live = Array.new(ENEMIES, nil)
    @live_n = 0
    @shx = Array.new(SHOTS, 0)
    @shy = Array.new(SHOTS, 0)
    @shz = Array.new(SHOTS, 0)
    @shon = Array.new(SHOTS, false)
    @bx = Array.new(BULLETS, 0)      # x and y are 16 times finer
    @by = Array.new(BULLETS, 0)
    @bz = Array.new(BULLETS, 0)
    @bvx = Array.new(BULLETS, 0)
    @bvy = Array.new(BULLETS, 0)
    @bon = Array.new(BULLETS, false)
    @pk = Array.new(PROPS, 0)        # props: kind, place, scale
    @px = Array.new(PROPS, 0)
    @py = Array.new(PROPS, 0)
    @pz = Array.new(PROPS, 0)
    @ps = Array.new(PROPS, 256)
    @pon = Array.new(PROPS, false)
    # debris: 10 numbers a line -- middle (x y z), speed (x y z),
    # half its length (x y z, 16 times finer), frames left
    @d = Array.new(DEBRIS * 10, 0)
    @dc = Array.new(DEBRIS, 0)
    @dnext = 0
    @dfirst = 0                  # the oldest line still flying, and how many
    @dcount = 0                  # follow it round the table
    # every loose 3D line of a frame (shots, bullets, debris) goes in one call
    @fx = Array.new(FX_MAX * 6, PARKED)
    @fxc = Array.new(FX_MAX, 0xFF)
    @fxp = 0
    @ret = Array.new(32, 0)
    @held = {}
    @pad = PadKeys.new(self)
    @by_pad = false             # the last press was the gamepad's: which names the screens show
    @debug = false
    @tick = 0
    @scroll = 0
    @frames = 0
    @fps_t = Machine.board_millis
    @fps = 0
    @sum = 0
    @max = 0
    @avg = 0
    @top = 0
    @due = Machine.board_millis
    @gfx.set_font(:default)
    saved = app_settings
    @testing = saved["debug"] == true
    @best = saved["best"].to_i
    @best_rank = saved["best_rank"].to_s
    @sound = VwSound.new(self, @gfx, VW_DIR, saved["sound"] != false)
    @title = VwTitle.new(self, @ship)
    reset_game
    open_title
  end

  # ---- the game and the stage ---------------------------------------------

  # ---- the title, the sound, the best score -------------------------------

  def open_title
    @mode = :title
    @paused = false
    sweep
    @boss.stop
    @ending.stop
    @cam.move_to(0, 0, 0)
    @title.open
    @sound.tune("title")
    GC.start
  end

  def start_game
    @mode = :play
    @tested = false
    reset_game
  end

  def on_destroy
    FmrbApp.set_cursor_visible(true)
    @sound.silence if @sound
  end

  def sound_on?
    @sound.on
  end

  def toggle_sound
    @sound.on = !@sound.on
    save_app_settings({ "sound" => @sound.on })
  end

  def se(name)
    @sound.se(name)
  end

  # Keeps the score if it is the best, with the rank, or how far it got.
  def keep_score(how)
    return if @tested || @score <= @best
    @best = @score
    @best_rank = how
    save_app_settings({ "best" => @best, "best_rank" => @best_rank })
  end

  def pause(on)
    @paused = on
    if on
      @sound.pause
    else
      @held.clear
      @sound.resume
      @due = Machine.board_millis
    end
  end

  # ---- the game -----------------------------------------------------------

  def reset_game
    @continued = false
    @losses = 0                  # ships lost, enemies met and broken in all
    @all_appeared = 0
    @all_killed = 0
    new_ships
    start_stage(0)
  end

  # From the start of the stage the ships ran out in; the score is the price.
  def continue_game
    @continued = true
    new_ships
    start_stage(@stage)
  end

  def new_ships
    @score = 0
    @bombs = BOMBS
    @lives = LIVES
    @shield = SHIELD_MAX
    @over = false
  end

  # Stage n (from 0); the score, the ships and the shield stay.
  def start_stage(n)
    @stage = n
    s = VwData::STAGES[n]
    @name = s[0]
    @place = s[1]
    @ground = s[2] != :space
    @fort = s[2] == :fort
    @trench.stop
    @ending.stop
    fill_long_lines(FAR)
    @wave_f = 0                  # frames left of a bomb's light
    @sound.tune("stage#{n + 1}") if @mode == :play
    @script = s[3]
    @boss = @bosses[n]
    @gates_all = 0
    i = 0
    while i < @script.size
      @gates_all += 1 if @script[i][1] == :gate
      i += 1
    end
    @rocks = 0
    @clear = false
    @dead = 0
    @inv = 60
    @flash = 0
    @x = 0
    @y = 0
    @roll = 0
    @gap = 0
    @st = 0                      # the script's clock
    @si = 0                      # the script's next line
    @banner = 90
    @warn = 0
    @msg = nil
    @msg_t = 0
    @mtn_t = 0
    @mtn_side = 1
    @appeared = 0
    @killed = 0
    @gates = 0
    @wing_hits = 0
    @boss.stop
    sweep
    GC.start
  end

  # Nothing in the air any more: enemies, shots, bullets, scenery.
  def sweep
    i = 0
    while i < ENEMIES
      @enemies[i].on = false
      i += 1
    end
    i = 0
    while i < SHOTS
      @shon[i] = false
      i += 1
    end
    i = 0
    while i < BULLETS
      @bon[i] = false
      i += 1
    end
    i = 0
    while i < PROPS
      @pon[i] = false
      i += 1
    end
  end

  def run_script
    s = @script
    while @si < s.size && s[@si][0] <= @st
      ev = s[@si]
      @si += 1
      case ev[1]
      when :dart then spawn(DART, ev[2], ev[3], SPAWN_Z, 0)
      when :wobble then spawn(WOBBLE, ev[2], ev[3], SPAWN_Z, ev[4])
      when :gunner then spawn(GUNNER, ev[2], ev[3], SPAWN_Z, 0)
      when :wings then spawn_wings(ev[2])
      when :tall then prop(TALL, ev[2], GROUND, SPAWN_Z, 256)
      when :short then prop(SHORT, ev[2], GROUND, SPAWN_Z, 256)
      when :gate then prop(GATE, ev[2], GROUND, SPAWN_Z, 256)
      when :rock then spawn(ROCK, ev[2], ev[3], SPAWN_Z, 0)
      when :chaser then spawn(CHASER, ev[2], ev[3], SPAWN_Z, 0)
      when :ring then prop(RING, ev[2], ev[3], SPAWN_Z, 256)
      when :cannon then spawn(CANNON, ev[2], GROUND + 20, SPAWN_Z, 0)
      when :trench then @trench.start(SPAWN_Z)
      when :beam then prop(BEAM, 0, ev[2], SPAWN_Z, 256)
      when :slab then prop(ev[2] < 0 ? SLAB_L : SLAB_R, 0, GROUND, SPAWN_Z, 256)
      when :warn
        @warn = 100
        @sound.tune(nil)
        @sound.se(:warn)
      when :boss
        @boss.start
        @sound.tune("boss")
      end
    end
    @st += 1
  end

  # For trying the next stage, or after the last the end (D, then N).
  def skip_stage
    @tested = true
    @boss.stop
    last_stage? ? boss_done : start_stage(@stage + 1)
  end

  # For trying the boss (D, then B): the script jumps to its WARNING, or in
  # stage 3 to the trench first.
  def skip_to_boss
    s = @script
    i = @si
    i += 1 while i < s.size && s[i][1] != :warn && s[i][1] != :trench
    return if i >= s.size
    @tested = true
    @si = i
    @st = s[i][0]
  end

  # called by the boss when its last piece has blown up
  def boss_done
    @all_appeared += @appeared
    @all_killed += @killed
    if last_stage?
      sweep
      @score += @lives * SHIP_BONUS
      @ending.start(@x, @y, SHIP_Z)
      @sound.tune("ending")
    else
      @clear = true
      @sound.tune("clear")
      @shield += 2
      @shield = SHIELD_MAX if @shield > SHIELD_MAX
    end
    GC.start
  end

  # called by the ending: the view is outside now, in space
  def leave_trench
    sweep
    @ground = false
    @fort = false
    @trench.stop
    @x = 0
    @y = 0
  end

  # called by the ending when it is over
  def ending_done
    @clear = true
    keep_score("RANK #{rank}")
    GC.start
  end

  # S to C: how many of the enemies were broken, ships lost, no continue.
  def rank
    pct = @all_appeared == 0 ? 0 : @all_killed * 100 / @all_appeared
    return "S" if pct >= 90 && @losses <= 1 && !@continued
    return "A" if pct >= 75 && !@continued
    return "B" if pct >= 50
    "C"
  end

  # called by the battleship
  def launch_chaser(x, y, z)
    spawn(CHASER, x, y, z, 0)
  end

  def last_stage?
    @stage == VwData::STAGES.size - 1
  end

  def add_score(n)
    @score += n
  end

  def alive?
    @dead == 0 && !@over && !@clear && !@ending.on
  end

  def message(text)
    @msg = text
    @msg_t = 40
  end

  def on_event(ev)
    case ev[:type]
    when :key_down
      sc = ev[:scancode]
      @by_pad = ev[:pad] == true
      return @title.key(sc) if @mode == :title
      return paused_key(sc) if @paused
      @held[sc] = true
      if (sc == FmrbConst::KEY_P || sc == FmrbConst::KEY_ESC) && !@over && !@clear && !@ending.on
        pause(true)
        return
      end
      open_title if sc == FmrbConst::KEY_ESC
      drop_bomb if sc == FmrbConst::KEY_X
      @debug = !@debug if sc == FmrbConst::KEY_D && @testing
      skip_to_boss if sc == FmrbConst::KEY_B && @debug && alive? && !@boss.on
      skip_stage if sc == FmrbConst::KEY_N && @debug && alive?
      if sc == FmrbConst::KEY_ENTER
        if @ending.on
          @ending.stop
          leave_trench
          ending_done
        elsif @over
          continue_game
        elsif @clear
          last_stage? ? open_title : start_stage(@stage + 1)
        end
      end
    when :key_up
      @held[ev[:scancode]] = false
    else
      @pad.event(ev)
    end
  end

  # The key a gamepad's button is (PadKeys asks).
  def pad_key(b)
    flying = @mode != :title && !@paused && !@over && !@clear && !@ending.on
    case b
    when FmrbConst::GP_CROSS, FmrbConst::GP_R1 then flying || @mode == :title ? FmrbConst::KEY_Z : nil
    when FmrbConst::GP_SQUARE then flying ? FmrbConst::KEY_X : nil
    when FmrbConst::GP_CIRCLE then flying ? FmrbConst::KEY_X : FmrbConst::KEY_ENTER
    when FmrbConst::GP_START then flying ? FmrbConst::KEY_P : FmrbConst::KEY_ENTER
    when FmrbConst::GP_SELECT then flying ? nil : FmrbConst::KEY_ESC
    end
  end

  # What the screens call the keys that go on and go back.
  def ok_name = @by_pad ? "START" : "ENTER"
  def back_name = @by_pad ? "SELECT" : "ESC"

  def paused_key(sc)
    case sc
    when FmrbConst::KEY_P, FmrbConst::KEY_ENTER then pause(false)
    when FmrbConst::KEY_ESC
      keep_score(@name)
      open_title
    end
  end

  def on_update
    t0 = Machine.board_millis
    if @mode == :title
      draw_title
    else
      step unless @paused
      draw
    end
    @sound.tick
    t1 = Machine.board_millis
    spent = t1 - t0
    @sum += spent
    @max = spent if spent > @max
    @frames += 1
    if t1 - @fps_t >= 1000
      @fps = @frames * 1000 / (t1 - @fps_t)
      @avg = @sum / @frames
      @top = @max
      @sum = 0
      @max = 0
      @frames = 0
      @fps_t = t1
    end
    # Wait until the next frame is due, counted from when this one was due,
    # so time the system adds to a wait does not add up frame by frame.
    @due += FRAME_MS
    w = @due - Machine.board_millis
    if w < 1
      @due = Machine.board_millis    # fell behind: start counting again
      w = 1
    end
    w
  end

  # ---- moving -------------------------------------------------------------

  def step
    @tick += 1
    @scroll = (@scroll + SPEED) % GRID
    @banner -= 1 if @banner > 0
    @warn -= 1 if @warn > 0
    @sound.se(:warn) if @warn == 50
    @wave_f -= 1 if @wave_f > 0
    @msg_t -= 1 if @msg_t > 0
    fill_long_lines(@trench.z) if @trench.step(SPEED)
    if @ending.on
      @ending.step
    else
      move_ship
      move_shots
      run_script unless @over || @clear
      move_props
      move_enemies
      @boss.step
      move_bullets
    end
    move_debris
    # the camera follows the ship halfway, so the ship moves on the screen
    # too; it rides high enough that the ship sits below what it aims at
    @cam.move_to(@x / 2, @y / 2 + CAM_UP, 0)
  end

  def move_ship
    @inv -= 1 if @inv > 0
    @flash -= 1 if @flash > 0
    if @dead > 0
      @dead -= 1
      respawn if @dead == 0
      return
    end
    return if @over || @clear
    dx = 0
    dy = 0
    dx -= 1 if @held[FmrbConst::KEY_LEFT]
    dx += 1 if @held[FmrbConst::KEY_RIGHT]
    dy += 1 if @held[FmrbConst::KEY_UP]
    dy -= 1 if @held[FmrbConst::KEY_DOWN]
    @x = (@x + dx * 5).clamp(-LIMIT_X, LIMIT_X)
    @y = (@y + dy * 4).clamp(LIMIT_Y_LO, LIMIT_Y_HI)
    target = dx * 2
    @roll += 1 if @roll < target
    @roll -= 1 if @roll > target
    @gap -= 1 if @gap > 0
    if @gap == 0 && (@held[FmrbConst::KEY_Z] || @held[FmrbConst::KEY_SPACE])
      fire(@x - 12)
      fire(@x + 12)
      @gap = SHOT_GAP
      @sound.se(:shot)
    end
  end

  # Everything in sight breaks, the bullets go, a boss is hurt.
  def drop_bomb
    return if @bombs == 0 || !alive? || @boss.dying?
    @bombs -= 1
    @wave_f = WAVE_T
    @inv = 45 if @inv < 45
    i = 0
    while i < BULLETS
      @bon[i] = false
      i += 1
    end
    i = 0
    while i < ENEMIES
      e = @enemies[i]
      enemy_down(e, false) if e.on && e.t >= 0 && e.z < FAR
      i += 1
    end
    @boss.bomb(BOMB_HITS)
    @sound.se(:bomb)
  end

  def respawn
    if @lives <= 0
      @over = true
      @boss.stop
      @sound.tune("over")
      keep_score(@name)
    else
      @shield = SHIELD_MAX
      @bombs = BOMBS
      @inv = RESPAWN_INV
      @x = 0
      @y = 0
      @roll = 0
    end
    GC.start
  end

  def fire(x)
    i = 0
    while i < SHOTS
      unless @shon[i]
        @shon[i] = true
        @shx[i] = x
        @shy[i] = @y - 2
        @shz[i] = SHIP_Z + 20
        return
      end
      i += 1
    end
  end

  def move_shots
    boss = @boss
    # the enemies there are, gathered once for all the shots
    es = @enemies
    n = 0
    i = 0
    while i < ENEMIES
      e = es[i]
      if e.on && e.t >= 0
        @live[n] = e
        n += 1
      end
      i += 1
    end
    @live_n = n
    i = 0
    while i < SHOTS
      if @shon[i]
        z = @shz[i] + SHOT_SPEED
        if z > FAR + 300
          @shon[i] = false
        else
          @shz[i] = z
          if boss.on && boss.hit(@shx[i], @shy[i], z, SHOT_SPEED + 20)
            @shon[i] = false
          else
            hit_enemy(i)
          end
        end
      end
      i += 1
    end
  end

  # A shot sweeps from where it was to where it is this frame; an enemy is a
  # box of its radius.
  def hit_enemy(i)
    sx = @shx[i]
    sy = @shy[i]
    sz = @shz[i]
    es = @live
    n = @live_n
    k = 0
    while k < n
      e = es[k]
      if e.on                    # not broken by a shot just before
        r = RADIUS[e.kind]
        ez = e.z
        if sz >= ez - r && sz - SHOT_SPEED - 20 <= ez + r &&
           (sx - e.x).abs < r + 4 && (sy - e.y).abs < r + 4
          @shon[i] = false
          e.hp -= 1
          if e.hp <= 0
            enemy_down(e, true)
          else
            e.flash = 3
            @sound.se(:hit)
          end
          return
        end
      end
      k += 1
    end
  end

  # An enemy is broken by the player: the points, and what comes of it.
  def enemy_down(e, split)
    @score += SCORE[e.kind]
    if e.kind == ROCK
      @rocks += 1
      split_rock(e) if split
    elsif e.kind != PEBBLE
      @killed += 1
    end
    kill_enemy(e)
    return if e.kind != WING
    @wing_hits += 1
    return if @wing_hits != 5         # the whole formation: a ring
    prop(RING, e.x, e.y, e.z, 256)
    message("FORMATION +1000")
    @score += 1000
    @sound.se(:bonus)
  end

  # Three small rocks drift apart from where a big one was.
  def split_rock(e)
    j = 0
    while j < 3
      p = spawn(PEBBLE, e.x, e.y, e.z, 0)
      return unless p
      p.vx = (j - 1) * 3 + rand(3) - 1
      p.vy = j == 1 ? 2 : -1 - rand(2)
      j += 1
    end
  end

  def kill_enemy(e)
    e.on = false
    s = VwData::ENEMY[e.kind]
    explode(s[0], s[1], e.x, e.y, e.z, COLOR[e.kind])
  end

  def spawn_wings(x)
    @wing_hits = 0
    j = 0
    while j < 5
      e = spawn(WING, x, 20, SPAWN_Z, 0)
      e.t = -j * 10 if e           # each waits its turn on the same path
      j += 1
    end
  end

  def spawn(kind, x, y, z, phase)
    es = @enemies
    k = 0
    while k < ENEMIES
      e = es[k]
      unless e.on
        e.on = true
        e.kind = kind
        e.x = x
        e.y = y
        e.bx = x
        e.by = y
        e.z = z
        e.t = 0
        e.hp = HP[kind]
        e.fire = 30 + rand(30)
        e.flash = 0
        e.phase = phase
        @appeared += 1 if kind != ROCK && kind != PEBBLE
        return e
      end
      k += 1
    end
    nil
  end

  def move_enemies
    es = @enemies
    sn = @sin
    k = 0
    while k < ENEMIES
      e = es[k]
      if e.on
        t = e.t + 1
        e.t = t
        if t >= 0
          case e.kind
          when DART
            e.z -= 20
          when WOBBLE
            e.z -= 14
            e.x = e.bx + sn[(t * 4 + e.phase) & 255] * 70 / 256
          when GUNNER
            e.z -= e.z > 800 ? 14 : 4
            e.x = e.bx + sn[(t * 2) & 255] * 30 / 256
            e.fire -= 1
            if e.fire <= 0 && e.z > 300 && alive?
              shoot_from(e.x, e.y, e.z - 40, 0)
              e.fire = 40
            end
          when ROCK
            e.z -= SPEED
          when PEBBLE
            e.z -= SPEED
            e.x += e.vx if t < 40
            e.y += e.vy if t < 20
          when CANNON
            e.z -= SPEED
            e.fire -= 1
            if e.fire <= 0 && e.z > 350 && alive?
              shoot_from(e.x, e.y + 20, e.z - 44, 0)
              e.fire = 50
            end
          when CHASER
            e.z -= 13
            if e.z > SHIP_Z + 120 && alive?     # past that it flies on straight
              e.x += (@x - e.x).clamp(-3, 3)
              e.y += (@y - e.y).clamp(-2, 2)
            end
          else
            e.z -= 14
            e.x = e.bx + sn[(t * 3) & 255] * 90 / 256
            e.y = e.by + sn[(t * 3 + 64) & 255] * 35 / 256
          end
          e.flash -= 1 if e.flash > 0
          if e.z < 20
            e.on = false
          elsif alive? && (e.z - SHIP_Z).abs < 24
            r = RADIUS[e.kind]
            if (e.x - @x).abs < r + 26 && (e.y - @y).abs < r + 8
              kill_enemy(e)            # a crash: it breaks, no points
              damage(1)
            end
          end
        end
      end
      k += 1
    end
  end

  # ---- scenery and items --------------------------------------------------

  def prop(kind, x, y, z, scale)
    i = 0
    while i < PROPS
      unless @pon[i]
        @pon[i] = true
        @pk[i] = kind
        @px[i] = x
        @py[i] = y
        @pz[i] = z
        @ps[i] = scale
        return
      end
      i += 1
    end
  end

  # Mountains (over the fortress, buildings) come by themselves, one side
  # then the other, until the trench. Everything
  # flows with the ground; what crosses the ship's depth is checked.
  def move_props
    @mtn_t -= 1
    if @ground && !@trench.on && @mtn_t <= 0
      @mtn_t = 22
      @mtn_side = -@mtn_side
      prop(@fort ? BLOCK : MOUNTAIN, @mtn_side * (260 + rand(160)), GROUND, SPAWN_Z, 256 + rand(200))
    end
    live = alive?
    i = 0
    while i < PROPS
      if @pon[i]
        z = @pz[i] - SPEED
        @pz[i] = z
        if z < 20
          @pon[i] = false
        elsif live && z <= SHIP_Z && z + SPEED > SHIP_Z 
          cross_prop(i, @pk[i])
        end
      end
      i += 1
    end
  end

  def cross_prop(i, k)
    dx = (@px[i] - @x).abs
    case k
    when GATE
      if dx < 46 && @y < GROUND + 105
        @score += 500
        @gates += 1
        message("GATE +500")
        @sound.se(:gate)
        prop(RING, @px[i], 10, SHIP_Z + 900, 256)
      end
    when RING
      if dx < 30 && (@py[i] - @y).abs < 30
        @pon[i] = false
        @score += 200
        @sound.se(:ring)
        if @shield < SHIELD_MAX
          @shield += 1
          message("SHIELD UP")
        end
      end
    when TALL, SHORT
      damage(1) if dx < 40 && @y < TOWER_TOP[k] + 8
    when BEAM
      damage(1) if @y > @py[i] - 12 && @y < @py[i] + 26
    when SLAB_L
      damage(1) if @x < 44
    when SLAB_R
      damage(1) if @x > -44
    end
  end

  # ---- enemy bullets, damage, debris --------------------------------------

  # An enemy bullet from (x, y, z) to where the ship is now (aim_dx aside).
  def shoot_from(x, y, z, aim_dx)
    i = 0
    while i < BULLETS
      unless @bon[i]
        n = (z - SHIP_Z) / BULLET_SPEED
        n = 1 if n < 1
        @bon[i] = true
        @bx[i] = x * 16
        @by[i] = y * 16
        @bz[i] = z
        @bvx[i] = (@x + aim_dx - x) * 16 / n
        @bvy[i] = (@y - y) * 16 / n
        return
      end
      i += 1
    end
  end

  def move_bullets
    i = 0
    while i < BULLETS
      if @bon[i]
        @bx[i] += @bvx[i]
        @by[i] += @bvy[i]
        z = @bz[i] - BULLET_SPEED
        @bz[i] = z
        if z < SHIP_Z - 40         # gone past: drop it before it fills the view
          @bon[i] = false
        elsif z <= SHIP_Z && z + BULLET_SPEED > SHIP_Z && alive? &&
              (@bx[i] / 16 - @x).abs < 20 && (@by[i] / 16 - @y).abs < 10
          @bon[i] = false
          damage(1)
        end
      end
      i += 1
    end
  end

  def damage(n)
    return if @inv > 0 || @boss.dying?   # the stage is won: no more harm
    @shield -= n
    @flash = 6
    @inv = 20
    @sound.se(:hurt)
    return if @shield > 0
    @shield = 0
    @lives -= 1
    @losses += 1
    explode(VwData::SHIP[0], VwData::SHIP[1], @x, @y, SHIP_Z, 0x1F)
    @dead = 60
    @sound.se(:lose)
  end

  # Every edge of the shape becomes a loose line flying out from the middle.
  def explode(pts, edges, ox, oy, oz, color)
    @sound.se(:boom)
    d = @d
    n = edges.size
    i = 0
    while i < n
      a = edges[i] * 3
      b = edges[i + 1] * 3
      s = @dnext
      @dnext = (s + 1) % DEBRIS
      if @dcount < DEBRIS
        @dcount += 1
      else
        @dfirst = @dnext         # full: the oldest made room
      end
      k = s * 10
      mx = (pts[a] + pts[b]) / 2
      my = (pts[a + 1] + pts[b + 1]) / 2
      mz = (pts[a + 2] + pts[b + 2]) / 2
      d[k] = ox + mx
      d[k + 1] = oy + my
      d[k + 2] = oz + mz
      d[k + 3] = mx / 3 + rand(7) - 3
      d[k + 4] = my / 3 + rand(7) - 1
      d[k + 5] = mz / 3 + rand(7) - 3 - SPEED / 2
      d[k + 6] = (pts[b] - pts[a]) * 8
      d[k + 7] = (pts[b + 1] - pts[a + 1]) * 8
      d[k + 8] = (pts[b + 2] - pts[a + 2]) * 8
      d[k + 9] = 30 + rand(6)
      @dc[s] = color
      i += 2
    end
  end

  # The lines fly, fall a little (not in space) and turn (half of them
  # about z, half about x).
  def move_debris
    d = @d
    while @dcount > 0 && d[@dfirst * 10 + 9] <= 0    # the oldest are gone
      @dfirst = (@dfirst + 1) % DEBRIS
      @dcount -= 1
    end
    fall = @ground ? 1 : 0
    s = @dfirst
    n = @dcount
    while n > 0
      k = s * 10
      life = d[k + 9]
      if life > 0
        d[k] += d[k + 3]
        d[k + 1] += d[k + 4]
        d[k + 2] += d[k + 5]
        d[k + 4] -= fall
        hy = d[k + 7]
        if (s & 1) == 1
          hz = d[k + 8]
          d[k + 7] = (hy * 250 - hz * 56) / 256
          d[k + 8] = (hy * 56 + hz * 250) / 256
        else
          hx = d[k + 6]
          d[k + 6] = (hx * 250 - hy * 56) / 256
          d[k + 7] = (hx * 56 + hy * 250) / 256
        end
        d[k + 9] = life - 1
      end
      s = (s + 1) % DEBRIS
      n -= 1
    end
  end

  # ---- drawing ------------------------------------------------------------

  def draw_title
    clear_user_area(FmrbGfx::BLACK)
    draw_stars(@gfx, @cam)
    @title.draw(@gfx, @cam, @sin, @w, @best, @best_rank)
    @gfx.present
  end

  # A bomb's light: two rings going out and away from the ship.
  def draw_wave(g, cam)
    t = WAVE_T - @wave_f
    c = @wave_f > 14 ? 0xFF : (@wave_f > 7 ? 0xFC : 0xE8)
    n = g.draw_mesh(@wave_mesh, cam, @x, @y, SHIP_Z + t * 30, scale: 40 + t * 110, color: c)
    return n if t < 5
    n + g.draw_mesh(@wave_mesh, cam, @x, @y, SHIP_Z + (t - 5) * 30, scale: 40 + (t - 5) * 110, color: c)
  end

  def draw
    clear_user_area(@ending.white? ? 0xFF : FmrbGfx::BLACK)
    g = @gfx
    cam = @cam
    n = @ground ? draw_grid(g, cam) : draw_stars(g, cam)
    n += @trench.draw(g, cam)
    n += draw_props(g, cam)
    n += @ending.on ? @ending.draw(g, cam) : @boss.draw(g, cam)
    n += draw_enemies(g, cam)
    n += draw_fx(g, cam)
    n += draw_wave(g, cam) if @wave_f > 0
    if alive? && (@inv == 0 || (@tick & 2) == 0)
      n += g.draw_mesh(@ship, cam, @x, @y, SHIP_Z, roll: -@roll * ROLL_STEP,
                       color: @flash > 0 ? 0xFF : nil)
    end
    draw_reticle(g, cam) if alive?
    draw_hud(g, n) unless @ending.on
    g.present
  end

  # The lines into the distance stay where they are: written once a stage,
  # and while the trench comes (out: where those outside its walls end).
  def fill_long_lines(out)
    a = @grid
    k = CROSS * 6
    x = -GRID_X
    while x <= GRID_X
      z = x.abs > VwTrench::WALL_X ? out : FAR
      z = PARKED if z <= VwTrench::NEAR
      a[k] = x
      a[k + 1] = GROUND
      a[k + 2] = z == PARKED ? z : 12
      a[k + 3] = x
      a[k + 4] = GROUND
      a[k + 5] = z
      k += 6
      x += GRID
    end
  end

  # Cross lines flow toward the camera; the fog dims the far ones.
  def draw_grid(g, cam)
    a = @grid
    z = GRID - @scroll
    k = 0
    while k < CROSS * 6
      w = z < @trench.z ? GRID_X : VwTrench::WALL_X
      a[k] = -w
      a[k + 1] = GROUND
      a[k + 2] = z
      a[k + 3] = w
      a[k + 4] = GROUND
      a[k + 5] = z
      z += GRID
      k += 6
    end
    g.draw_lines3d(a, cam, @fort ? 0x2A : 0x14)
  end

  # A star is a short line along the way, k its first number in @stars.
  def place_star(k, z)
    a = @stars
    a[k] = a[k + 3] = rand(1401) - 700
    a[k + 1] = a[k + 4] = rand(801) - 400
    a[k + 2] = z
    a[k + 5] = z + 30
  end

  def draw_stars(g, cam)
    a = @stars
    v = @paused ? 0 : 16
    k = 0
    while k < STARS * 6
      z = a[k + 2] - v
      if z < 20
        place_star(k, z + FAR)
      else
        a[k + 2] = z
        a[k + 5] = z + 30
      end
      k += 6
    end
    g.draw_lines3d(a, cam, @star_c)
  end

  def draw_props(g, cam)
    ms = @prop_meshes
    n = 0
    i = 0
    while i < PROPS
      if @pon[i]
        k = @pk[i]
        if k == RING
          n += g.draw_mesh(ms[RING], cam, @px[i], @py[i], @pz[i], yaw: @tick * 24)
        else
          n += g.draw_mesh(ms[k], cam, @px[i], @py[i], @pz[i], scale: @ps[i])
        end
      end
      i += 1
    end
    n
  end

  def draw_enemies(g, cam)
    es = @enemies
    ms = @meshes
    sn = @sin
    n = 0
    k = 0
    while k < ENEMIES
      e = es[k]
      if e.on && e.t >= 0
        t = e.t
        c = e.flash > 0 ? 0xFF : nil
        case e.kind
        when DART
          n += g.draw_mesh(ms[DART], cam, e.x, e.y, e.z, roll: t * 24, color: c)
        when WOBBLE
          n += g.draw_mesh(ms[WOBBLE], cam, e.x, e.y, e.z, yaw: t * 16, color: c)
        when GUNNER, CANNON
          n += g.draw_mesh(ms[e.kind], cam, e.x, e.y, e.z, color: c)
        when ROCK, PEBBLE
          n += g.draw_mesh(ms[e.kind], cam, e.x, e.y, e.z, yaw: t * 10, roll: t * 6, color: c)
        when CHASER
          n += g.draw_mesh(ms[CHASER], cam, e.x, e.y, e.z, roll: t * 20, color: c)
        else       # leans into its turn
          n += g.draw_mesh(ms[WING], cam, e.x, e.y, e.z,
                           roll: -sn[(t * 3 + 64) & 255] / 2, color: c)
        end
      end
      k += 1
    end
    n
  end

  # Shots, enemy bullets and debris, one draw_lines3d with a colour a line.
  # The array keeps its size; lines not used this frame are put behind the
  # camera, where they are cut away.
  def draw_fx(g, cam)
    a = @fx
    c = @fxc
    j = 0
    i = 0
    while i < SHOTS
      if @shon[i]
        k = j * 6
        x = @shx[i]
        y = @shy[i]
        z = @shz[i]
        a[k] = x
        a[k + 1] = y
        a[k + 2] = z - SHOT_LEN
        a[k + 3] = x
        a[k + 4] = y
        a[k + 5] = z
        # a cross at its head, so it still shows far away
        a[k + 6] = x - 5
        a[k + 7] = y
        a[k + 8] = z
        a[k + 9] = x + 5
        a[k + 10] = y
        a[k + 11] = z
        a[k + 12] = x
        a[k + 13] = y - 5
        a[k + 14] = z
        a[k + 15] = x
        a[k + 16] = y + 5
        a[k + 17] = z
        c[j] = 0xFF
        c[j + 1] = 0xFF
        c[j + 2] = 0xFF
        j += 3
      end
      i += 1
    end
    col = (@tick & 2) == 0 ? 0xF3 : 0xFF
    i = 0
    while i < BULLETS
      if @bon[i]
        k = j * 6
        x = @bx[i] / 16
        y = @by[i] / 16
        z = @bz[i]
        a[k] = x - 6
        a[k + 1] = y
        a[k + 2] = z
        a[k + 3] = x + 6
        a[k + 4] = y
        a[k + 5] = z
        a[k + 6] = x
        a[k + 7] = y - 6
        a[k + 8] = z
        a[k + 9] = x
        a[k + 10] = y + 6
        a[k + 11] = z
        a[k + 12] = x
        a[k + 13] = y
        a[k + 14] = z - 6
        a[k + 15] = x
        a[k + 16] = y
        a[k + 17] = z + 6
        c[j] = col
        c[j + 1] = col
        c[j + 2] = col
        j += 3
      end
      i += 1
    end
    d = @d
    dc = @dc
    s = @dfirst
    left = @dcount
    while left > 0
      q = s * 10
      life = d[q + 9]
      if life > 0
        k = j * 6
        mx = d[q]
        my = d[q + 1]
        mz = d[q + 2]
        hx = d[q + 6] / 16
        hy = d[q + 7] / 16
        hz = d[q + 8] / 16
        a[k] = mx - hx
        a[k + 1] = my - hy
        a[k + 2] = mz - hz
        a[k + 3] = mx + hx
        a[k + 4] = my + hy
        a[k + 5] = mz + hz
        c[j] = life > 27 ? 0xFF : (life > 10 ? dc[s] : dim(dc[s], life))
        j += 1
      end
      s = (s + 1) % DEBRIS
      left -= 1
    end
    m = j
    p = @fxp
    @fxp = j
    while m < p
      k = m * 6
      a[k + 2] = PARKED
      a[k + 5] = PARKED
      m += 1
    end
    g.draw_lines3d(a, cam, c)
  end

  # A colour (RGB 3-3-2) darkened to level/11.
  def dim(c, level)
    r = (c >> 5) * level / 11
    gr = ((c >> 2) & 7) * level / 11
    b = (c & 3) * level / 11
    (r << 5) | (gr << 2) | b
  end

  # Two squares ahead of the ship: where its shots go.
  def draw_reticle(g, cam)
    a = @ret
    j = square(a, 0, cam.project(@x, @y, SHIP_Z + 400), 9)
    j = square(a, j, cam.project(@x, @y, SHIP_Z + 900), 5)
    g.draw_lines(a, RETICLE_C) if j == 32
  end

  def square(a, j, p, r)
    return j unless p
    x = p[0]
    y = p[1]
    a[j] = x - r
    a[j + 1] = y - r
    a[j + 2] = x + r
    a[j + 3] = y - r
    a[j + 4] = x + r
    a[j + 5] = y - r
    a[j + 6] = x + r
    a[j + 7] = y + r
    a[j + 8] = x + r
    a[j + 9] = y + r
    a[j + 10] = x - r
    a[j + 11] = y + r
    a[j + 12] = x - r
    a[j + 13] = y + r
    a[j + 14] = x - r
    a[j + 15] = y - r
    j + 16
  end

  # Text centred on the screen (the default font is 6 dots a letter).
  def center(g, y, text, color)
    g.draw_text((@w - text.size * 6) / 2, y, text, color)
  end

  # The result of the whole game.
  def draw_final(g)
    g.fill_rect(@w / 2 - 80, 50, 160, 130, 0)
    g.draw_rect(@w / 2 - 80, 50, 160, 130, 0xFC)
    center(g, 60, "ALL STAGES CLEAR", 0xFC)
    center(g, 82, "SCORE #{@score}", 0xFF)
    center(g, 96, "ENEMIES #{@all_killed} / #{@all_appeared}", 0xB6)
    center(g, 110, "SHIPS #{@lives} x #{SHIP_BONUS}", 0xB6)
    center(g, 124, "CONTINUED", 0x6D) if @continued
    center(g, 142, "RANK  #{rank}", 0x1F)
    center(g, 162, "#{ok_name}: TITLE", 0x9B)
  end

  def draw_hud(g, n)
    g.draw_text(4, 4, "SCORE #{@score}", 0xFF)
    g.draw_text(@w / 2 - 20, 4, "SHIP #{@lives}", 0xFF)
    g.draw_text(4, 16, "BOMB", 0xB6)
    i = 0
    while i < BOMBS
      if i < @bombs
        g.fill_rect(32 + i * 9, 17, 6, 6, 0xFC)
      else
        g.draw_rect(32 + i * 9, 17, 6, 6, 0x49)
      end
      i += 1
    end
    x = @w - 4 - SHIELD_MAX * 14
    g.draw_text(x - 50, 4, "SHIELD", 0xFF)
    i = 0
    while i < SHIELD_MAX
      if i < @shield
        g.fill_rect(x + i * 14, 5, 11, 7, @shield == 1 ? 0xE0 : 0x1F)
      else
        g.draw_rect(x + i * 14, 5, 11, 7, 0x49)
      end
      i += 1
    end
    if @boss.on
      bw = 160
      bx = (@w - bw) / 2
      g.draw_text(bx - 30, @h - 14, "BOSS", 0xE3)
      g.draw_rect(bx, @h - 13, bw, 7, 0x92)
      g.fill_rect(bx + 1, @h - 12, (bw - 2) * @boss.hp / @boss.hp_max, 5, 0xE3)
    end
    if @banner > 0 && !@over
      center(g, 30, @name, 0xFF)
      center(g, 44, @place, 0x9B)
    end
    center(g, 44, "WARNING", 0xE0) if @warn > 0 && (@tick & 8) == 0
    center(g, 24, @msg, 0x7E) if @msg_t > 0 && @msg
    if @clear && last_stage?
      draw_final(g)
    elsif @clear
      g.fill_rect(@w / 2 - 80, 50, 160, 116, 0)
      g.draw_rect(@w / 2 - 80, 50, 160, 116, 0x5B)
      center(g, 60, "#{@name} CLEAR", 0xFF)
      center(g, 84, "SCORE #{@score}", 0xFF)
      center(g, 98, "ENEMIES #{@killed} / #{@appeared}", 0xB6)
      center(g, 112, @gates_all > 0 ? "GATES #{@gates} / #{@gates_all}" : "ROCKS #{@rocks}", 0xB6)
      center(g, 126, "SHIELD +2", 0x7E)
      center(g, 150, "#{ok_name}: NEXT STAGE", 0x9B)
    end
    if @over
      center(g, @h / 2 - 12, "GAME OVER", 0xFF)
      center(g, @h / 2 + 4, "#{ok_name}: CONTINUE", 0xB6)
      center(g, @h / 2 + 18, "(SCORE GOES BACK TO 0)", 0x6D)
      center(g, @h / 2 + 32, "#{back_name}: TITLE", 0xB6)
    end
    if @paused
      g.fill_rect(@w / 2 - 70, 84, 140, 62, 0)
      g.draw_rect(@w / 2 - 70, 84, 140, 62, 0x9B)
      center(g, 94, "PAUSE", 0xFF)
      center(g, 112, "#{ok_name}: GO ON", 0xB6)
      center(g, 126, "#{back_name}: TITLE", 0xB6)
    end
    if @debug
      g.draw_text(4, @h - 26, "fps #{@fps}  ms #{@avg} max #{@top}  lines #{n}  t #{@st}", 0xB6)
    end
  end
end
