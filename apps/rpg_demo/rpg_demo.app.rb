# rpg_demo: a small top-down RPG.
#
# This file is the app: the screen and the input. The engine is in engine/,
# the story, its maps and pictures in scenario/ (game.json says what is where).
RD_ROOT = "/app/usr/rpg_demo/"
%w[json bin items spells scenario party game save map view window panes walk people script_view event effects battle stage menu shop sound title world].each do |name|
  require RD_ROOT + "engine/" + name
end

class RpgDemoApp < FmrbApp
  def on_create
    @gfx.clear(FmrbGfx::BLACK)
    @gfx.present
    @arrow_keys = [FmrbConst::KEY_DOWN, FmrbConst::KEY_UP, FmrbConst::KEY_LEFT, FmrbConst::KEY_RIGHT]
    @ok_keys = [FmrbConst::KEY_ENTER, FmrbConst::KEY_KP_ENTER, FmrbConst::KEY_SPACE, FmrbConst::KEY_Z]
    @cancel_keys = [FmrbConst::KEY_ESC, FmrbConst::KEY_X]
    @held = [false, false, false, false]
    @last_dir = nil      # the arrow pressed last
    @tap = nil           # an arrow pressed since the last call
    @ok = false
    @cancel = false
    @hold_off = false
    @world = RdWorld.new(self, @gfx, RdScenario.new(RD_ROOT + "scenario/"))
  end

  def on_event(ev)
    t = ev[:type]
    return unless t == :key_down || t == :key_up
    code = ev[:scancode]
    d = @arrow_keys.index(code)
    if d
      @held[d] = t == :key_down
      if t == :key_down
        @last_dir = d
        @tap = d         # a press walks a step even if let go at once
        @hold_off = false
      end
    elsif t == :key_down
      @ok = true if @ok_keys.index(code)
      @cancel = true if @cancel_keys.index(code)
    end
  end

  def on_update
    ok = @ok
    cancel = @cancel
    @ok = @cancel = false
    if @world.busy?
      dir = @tap         # in an event, arrows move a choice: a press is one move
      @tap = nil
    else
      dir = @world.walking? ? nil : held_dir   # a press made mid-step waits for its end
    end
    t = Machine.board_millis
    ms = @world.update(t, dir, ok, cancel)
    if @world.settle
      @hold_off = true
      @tap = nil
    end
    ms -= Machine.board_millis - t   # the time this frame took counts toward the wait
    ms < 1 ? 1 : ms
  end

  private

  # The arrow to walk by: the one pressed last if it is still down, else any
  # held. After a change of map or an event the keys held through it do not
  # count (the party would walk straight back out); a new press does.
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
end
