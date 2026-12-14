# rpg_demo engine: RdWorld, walking the maps -- the party, the map it is
# on, its people, doors, chests, events and monsters, and the drawing of it all.
#
# The app hands it the player's keys each frame (update); it walks, talks,
# opens and runs events (RdEventRunner), opens the menu (cancel), and says
# how soon to call again. It starts where the save left off, if there is one.
class RdWorld
  FRAME_MS = 33                  # while anything moves or types
  IDLE_MS = 50                   # standing: how soon a key is noticed
  ANIM_MS = 260                  # everyone marks time, a foot at a time
  LEAD_X = 205                   # where the leader's square is on the screen
  LEAD_Y = 112
  OPPOSITE = [RdWalk::UP, RdWalk::DOWN, RdWalk::RIGHT, RdWalk::LEFT]
  NOTHING = proc { say "とくに 変わったものは ない。" }
  GRACE = 4                      # steps on a map before monsters can turn up

  attr_reader :shop

  def initialize(app, gfx, scenario)
    @sc = scenario
    @game = RdGame.new(scenario.members, scenario.home)
    @save = RdSave.new("/home/" + app.app_handle_name + ".save.json")
    @view = RdView.new(app, gfx, scenario)
    @window = RdWindow.new(app)
    @runner = RdEventRunner.new(@window, RdPanes.new(app), @game, self)
    @stage = RdStage.new(app, @runner, scenario)
    @shop = RdShop.new(@runner, @game, scenario.items, self)
    @fighting = false
    @people = nil
    @anim = -1
    @want_ok = false
    @want_menu = false
    @settle = false
    s = scenario.start
    d = @save.read
    if d
      @game.load(d) { |id| scenario.member(id) }
      s = d["where"]
      puts "rpg_demo: save read"
    end
    party = @game.party
    @walk = RdWalk.new(party.size)
    @party = party.map { |m| @view.person(scenario.look_row(m.look)) }
    go_to(scenario.map_index(s["map"]), s["x"], s["y"], RdWalk::DIR_NAMES[s["dir"]])
  end

  # An event is running: arrows move its choice, not the party.
  def busy? = @runner.running?

  # The party is mid-step (a new step waits for it).
  def walking? = @walk.moving?

  # True once after the party came onto a map or an event ended: keys held
  # through it should not walk (the app waits for them to be let go).
  def settle
    s = @settle
    @settle = false
    s
  end

  # dir: an arrow (walking: held; in an event: just pressed) or nil; ok,
  # cancel: pressed since the last call. Returns ms until the next call.
  def update(now, dir, ok, cancel)
    if @runner.running?
      @runner.ok if ok
      @runner.cancel if cancel
      @runner.move(dir == RdWalk::UP ? -1 : 1) if dir == RdWalk::UP || dir == RdWalk::DOWN
      @dirty = true if @runner.update(now)
      unless @runner.running?   # an event, a battle or the menu is over: a pause
        @settle = true
        GC.start
      end
    else
      @want_ok ||= ok
      @want_menu ||= cancel
      if @walk.update(now)
        arrived
      end
      unless @walk.moving? || @runner.running?
        if @want_menu
          @want_menu = @want_ok = false
          @runner.start(proc { menu })
        elsif @want_ok
          @want_ok = false
          interact
        elsif dir
          try_step(dir, now)
        end
      end
    end
    return FRAME_MS if @fighting   # the battle draws itself
    @dirty = true if @people.update(now, @walk, @runner.running?)
    anim = (now / ANIM_MS) % 2
    if @walk.moving? || anim != @anim || @dirty
      @anim = anim
      @dirty = false
      draw(now)
    end
    @walk.moving? || @runner.running? ? FRAME_MS : IDLE_MS
  end

  # Go to the map named, at its own (x, y), facing dir (for RdScript#warp).
  def warp(name, x, y, dir)
    go_to(@sc.map_index(name), x, y, dir)
  end

  # The party's place, in the map's own coordinates (for the save and the inn).
  def where
    {"map" => @sc.map_name(@map.index), "x" => @walk.xs[0] - @map.pad_x,
     "y" => @walk.ys[0] - @map.pad_y, "dir" => RdWalk::DIR_NAMES.key(@walk.dirs[0])}
  end

  # The member of this id joins the party (for RdScript#join): the person
  # of the same id on this map walks off with it. The new RdMember.
  def join(id)
    m = @sc.member(id)
    @game.join(m)
    @walk.grow
    @party << @view.person(@sc.look_row(m.look))
    @people.leave(id.to_sym)
    @dirty = true
    m
  end

  # The menu (for RdScript#menu, in the event's fiber).
  def menu = RdMenu.new(@runner, @game, @sc.items, self).run

  # A dungeon: a map whose events file says where its way `outside` is.
  def dungeon? = !@outside.nil?

  # Out of the dungeon, to the way outside (the spell ヌケミチ).
  def leave_dungeon
    o = @outside
    go_to(@sc.map_index(o[0]), o[1], o[2], RdWalk::DIR_NAMES[o[3]])
  end

  # Back where the party last stayed (the spell カエリミチ, and a wipe-out).
  def return_home
    h = @game.home
    go_to(@sc.map_index(h["map"]), h["x"], h["y"], RdWalk::DIR_NAMES[h["dir"]])
  end

  def save_game
    @save.write(@game.save(where))
    puts "rpg_demo: saved"
  end

  # Fight the monsters of these ids (for RdScript#battle, in the event's
  # fiber): RdBattle::WON, FLED, or LOST -- then the party wakes at home and
  # the event stops (RdWipedOut).
  def battle(ids, boss)
    kinds = ids.map { |id| @sc.monster(id) }
    @fighting = true
    result = RdBattle.new(@game, @runner, @stage, kinds, boss, @sc.items, @sc.spells).run
    home if result == RdBattle::LOST   # under the battle, so the old map does not flash
    @stage.close
    @fighting = false
    @dirty = true
    @runner.char_ms = RdWindow::CHAR_MS
    @runner.clear
    @countdown = calm
    if result == RdBattle::LOST
      @runner.say("……ぶじに めを さました。\nおかねが はんぶんに なっている。")
      raise RdWipedOut
    end
    result
  end

  private

  # Go to map index's (x, y) in its own coordinates, facing dir.
  def go_to(index, x, y, dir)
    @people&.destroy
    @people = nil
    @map = nil
    @searches = @steps = @chests = @encounter = @outside = @arrive = nil
    GC.start
    @map = RdMap.new(index, @sc.map_path(index))
    opened = @game.opened(index)
    i = 0
    while i < opened.size
      @map.open(opened[i] % @map.width, opened[i] / @map.width)
      i += 1
    end
    load_events(@sc.events(index))
    @countdown = @encounter ? GRACE + calm : 0
    @view.map = @map
    sq = @map.to_square(x, y)
    @walk.enter(@map, sq[0], sq[1], dir)
    puts "rpg_demo: map #{@sc.map_name(index)} (#{x}, #{y})"
    @dirty = true
    @settle = true
    @want_ok = false
    @want_menu = false
    @runner.start(@arrive) if @arrive && !@runner.running?
  end

  # The map's people (but not those who walk with the party now), chests,
  # searches and steps, in squares.
  def load_events(dsl)
    list = []
    @chests = []
    @searches = []
    @steps = []
    if dsl
      i = 0
      while i < dsl.people.size
        p = dsl.people[i]
        unless @game.member?(p[0].to_s)
          sq = @map.to_square(p[2], p[3])
          list << [@sc.look_row(p[1]), sq[0], sq[1], p[4], p[5], p[6], p[0]]
        end
        i += 1
      end
      squares(dsl.chests, @chests)
      squares(dsl.searches, @searches)
      squares(dsl.steps, @steps)
      @encounter = dsl.foes
      @outside = dsl.way_out
      @arrive = dsl.on_arrive
    end
    @people = RdPeople.new(@view, @map, list)
  end

  # Copy [x, y, ...] entries to out with x, y turned into squares.
  def squares(from, out)
    i = 0
    while i < from.size
      e = from[i].dup
      sq = @map.to_square(e[0], e[1])
      e[0] = sq[0]
      e[1] = sq[1]
      out << e
      i += 1
    end
  end

  # The entry of list on square (x, y), or nil.
  def find(list, x, y)
    i = 0
    while i < list.size
      e = list[i]
      return e if e[0] == x && e[1] == y
      i += 1
    end
    nil
  end

  def try_step(dir, now)
    x = @walk.ahead_x(dir)
    y = @walk.ahead_y(dir)
    if @people.at(x, y)
      @walk.face(dir)
      @dirty = true
      return
    end
    r = @walk.step(dir, now)
    if r.is_a?(Array)
      go_to(r[0], r[1], r[2], r[3])
    elsif r == :blocked
      @dirty = true
      open_door(x, y) if @map.door?(x, y)
    end
  end

  # The leader's step ended: an exit, or a spot that runs when stepped on.
  def arrived
    poison_step
    x = @walk.xs[0]
    y = @walk.ys[0]
    ex = @map.exit_at(x, y)
    if ex
      go_to(ex[0], ex[1], ex[2], ex[3])
      return
    end
    e = find(@steps, x, y)
    if e
      @runner.start(e[2])
    elsif @encounter
      @countdown -= 1
      if @countdown <= 0
        ids = foes
        @runner.start(proc { battle(*ids) })
      end
    end
  end

  # Walking, the poisoned lose 1 HP a step -- but never the last one.
  def poison_step
    party = @game.party
    i = 0
    while i < party.size
      m = party[i]
      m.hp -= 1 if m.poisoned? && m.hp > 1
      i += 1
    end
  end

  # Steps until the next monsters: about @encounter's every, on average.
  def calm = @encounter ? 1 + rand(@encounter[0] * 2 - 1) : 0

  # The ids of 1 to most monsters of this map's list.
  def foes
    list = @encounter[1]
    n = 1 + rand(@encounter[2])
    ids = []
    while ids.size < n
      ids << list[rand(list.size)]
    end
    ids
  end

  # The party fell: it wakes at home with everyone well and half the gold.
  def home
    i = 0
    while i < @game.party.size
      @game.party[i].restore
      i += 1
    end
    @game.gold /= 2
    return_home
    draw(Machine.board_millis)
  end

  # The action key: talk to whoever is in front, open a chest there, or
  # look at the square in front, then the one underfoot.
  def interact
    x = @walk.ahead_x
    y = @walk.ahead_y
    i = @people.at(x, y)
    if i
      @people.face(i, OPPOSITE[@walk.dirs[0]])
      @dirty = true
      @runner.start(@people.block(i) || NOTHING)
    elsif @map.chest?(x, y)
      open_chest(x, y)
    else
      e = find(@searches, x, y) || find(@searches, @walk.xs[0], @walk.ys[0])
      @runner.start(e ? e[2] : NOTHING)
    end
  end

  def open_door(x, y)
    key = @sc.key_item
    if @map.locked?(x, y) && !@game.has?(key)
      @runner.start(proc { say "鍵が かかっている。" })
      return
    end
    locked = @map.locked?(x, y)
    opened(x, y)
    @runner.start(proc { say "#{key}で 扉を開けた。" }) if locked
  end

  def open_chest(x, y)
    e = find(@chests, x, y)
    opened(x, y)
    if e.nil? || (e[2].nil? && e[3] == 0)
      text = "宝箱を開けた。\nしかし、からっぽだった。"
    elsif e[2]
      @game.give(e[2])
      text = "宝箱を開けた。\n#{e[2]}を 手に入れた！"
    else
      @game.gold += e[3]
      text = "宝箱を開けた。\n#{e[3]}ゴールドを 手に入れた！"
    end
    @runner.start(proc { say text })
  end

  # Open the door or chest on square (x, y), and remember it for this map.
  def opened(x, y)
    @map.open(x, y)
    @game.opened(@map.index) << y * @map.width + x
    @view.refresh(x, y)
    @dirty = true
  end

  def draw(now)
    t0 = Machine.board_millis
    @view.look_at(@walk.px(0, now) - LEAD_X, @walk.py(0, now) - LEAD_Y)
    i = @walk.size - 1
    while i >= 0
      @view.place(@party[i], @walk.px(i, now), @walk.py(i, now), @walk.dirs[i] * 2 + @anim, @walk.size - i)
      i -= 1
    end
    @people.draw(now, @anim)
    @view.show
    t = Machine.board_millis - t0
    puts "rpg_demo: draw #{t} ms" if t > 20
  end
end
