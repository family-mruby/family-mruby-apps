# rpg_demo: a small top-down RPG.
#
# This file is the app: the screen and the input. The engine is in engine/,
# the story, its maps and pictures in scenario/ (game.json says what is where).
RD_ROOT = "/app/usr/rpg_demo/"
%w[json bin scenario map view walk].each do |name|
  require RD_ROOT + "engine/" + name
end

class RpgDemoApp < FmrbApp
  FRAME_MS = 33          # while walking
  IDLE_MS = 50           # standing: how soon a key is noticed
  ANIM_MS = 260          # the people mark time, a foot at a time
  LEAD_X = 205           # where the leader's square is on the screen
  LEAD_Y = 112

  def on_create
    @gfx.clear(FmrbGfx::BLACK)
    @gfx.present
    @sc = RdScenario.new(RD_ROOT + "scenario/")
    @view = RdView.new(self, @gfx, @sc)
    party = @sc.party
    @walk = RdWalk.new(party.size)
    @people = []
    i = 0
    while i < party.size
      @people << @view.person(@sc.look_row(party[i]["look"]), party.size - i)
      i += 1
    end
    @arrow_keys = [FmrbConst::KEY_DOWN, FmrbConst::KEY_UP, FmrbConst::KEY_LEFT, FmrbConst::KEY_RIGHT]
    @held = [false, false, false, false]
    @last_dir = nil      # the arrow pressed last
    @tap = nil           # an arrow pressed since the last step was taken
    @anim = -1
    s = @sc.start
    go_to(@sc.map_index(s["map"]), s["x"], s["y"], RdWalk::DIR_NAMES[s["dir"]])
  end

  def on_event(ev)
    t = ev[:type]
    return unless t == :key_down || t == :key_up
    d = @arrow_keys.index(ev[:scancode])
    return unless d
    @held[d] = t == :key_down
    if t == :key_down
      @last_dir = d
      @tap = d           # a press walks a step even if let go at once
      @hold_off = false
    end
  end

  def on_update
    now = Machine.board_millis
    if @walk.update(now)
      ex = @map.exit_at(@walk.xs[0], @walk.ys[0])
      if ex
        go_to(ex[0], ex[1], ex[2], ex[3])
        return IDLE_MS
      end
    end
    unless @walk.moving?
      d = held_dir
      if d
        r = @walk.step(d, Machine.board_millis)
        if r.is_a?(Array)
          go_to(r[0], r[1], r[2], r[3])
          return IDLE_MS
        end
      end
    end
    anim = (now / ANIM_MS) % 2
    if @walk.moving? || anim != @anim || @dirty
      @anim = anim
      @dirty = false
      draw(now)
    end
    @walk.moving? ? FRAME_MS : IDLE_MS
  end

  private

  # The arrow to walk by: the one pressed last if it is still down, else any
  # held. After a change of map the keys held through it do not count (the
  # party would walk straight back out); a new press does.
  def held_dir
    if @tap
      d = @tap
      @tap = nil
      return d
    end
    if @hold_off
      @hold_off = @held[0] || @held[1] || @held[2] || @held[3]
      return nil if @hold_off
    end
    return @last_dir if @last_dir && @held[@last_dir]
    i = 0
    while i < 4
      return i if @held[i]
      i += 1
    end
    nil
  end

  # Go to map index's (x, y) in its own coordinates, facing dir.
  def go_to(index, x, y, dir)
    @map = nil
    GC.start
    @map = RdMap.new(index, @sc.map_path(index))
    @view.map = @map
    sq = @map.to_square(x, y)
    @walk.enter(@map, sq[0], sq[1], dir)
    puts "rpg_demo: map #{@sc.map_name(index)} (#{x}, #{y})"
    @dirty = true
    @hold_off = true
    @tap = nil
  end

  def draw(now)
    t0 = Machine.board_millis
    @view.look_at(@walk.px(0, now) - LEAD_X, @walk.py(0, now) - LEAD_Y)
    i = @walk.size - 1
    while i >= 0
      @view.place(@people[i], @walk.px(i, now), @walk.py(i, now), @walk.dirs[i] * 2 + @anim)
      i -= 1
    end
    @view.show
    t = Machine.board_millis - t0
    puts "rpg_demo: draw #{t} ms" if t > 20
  end
end
