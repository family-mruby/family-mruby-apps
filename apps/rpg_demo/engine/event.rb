# rpg_demo engine: events -- the people, chests and spots of a map, written
# in the scenario language (scenario/events/<map>.rb), and running them.
#
#   person :guard, look: "Soldier-Red", at: [9, 12], dir: :up do
#     say "兵士「ようこそ。」"
#   end
#   person :girl, look: "Archer-Purple", at: [4, 6], walk: 2 do ... end
#   person :guard, look: "Soldier-Blue", at: [9, 4], gone: :gate_open do ... end
#                                      # not there once the flag is set
#   chest at: [2, 2], item: "銅の鍵"
#   chest at: [13, 2], gold: 120
#   search at: [16, 5] do ... end      # the action key on or before it
#   step at: [9, 13] do ... end        # walking onto it
#   encounter every: 20, foes: [:jelly, :bat], most: 3
#                                      # monsters met on this map: about once
#                                      # in `every` steps, 1 to `most` of them
#   encounter every: 18, foes: [:bee], area: [0, 0, 20, 10]
#                                      # ... in the rectangle (x0, y0)-(x1, y1);
#                                      # the first one the party stands in counts
#   outside :field, 8, 22, :down       # a dungeon: where ヌケミチ leads (and
#                                      # カエリミチ cannot be cast in it)
#   arrive do ... end                  # runs on entering the map on foot (not
#                                      # when an event or a spell moved the party)
#   music :field                       # the map's tune (scenario/sounds/field.fmsq)
#
# Places are the map's own coordinates. walk: how far from home a person
# wanders (0: stands). The blocks run with an RdScript as self, from the top
# down, in a Fiber: say waits for the player to read on, ask / choose for
# an answer (see RdScript).

# What a map's events file is evaluated with: it collects the map's events
# as plain data (RdWorld places them).
class RdMapDsl
  attr_reader :people, :chests, :searches, :steps, :foes, :way_out, :on_arrive, :tune

  def initialize
    @people = []                 # [id, look, x, y, dir, walk, block]
    @chests = []                 # [x, y, item or nil, gold]
    @searches = []               # [x, y, block]
    @steps = []                  # [x, y, block]
    @foes = nil                  # what `encounter` said: [[every, [monster id, ...], most, area], ...]
    @way_out = nil               # what `outside` said: [map, x, y, dir]
    @on_arrive = nil
    @tune = nil                  # what `music` said: a scenario/sounds name
  end

  def music(name)
    @tune = name
  end

  def arrive(&block)
    @on_arrive = block
  end

  def outside(map, x, y, dir = :down)
    @way_out = [map.to_s, x, y, dir.to_s]
  end

  def encounter(every:, foes:, most: 3, area: nil)
    (@foes ||= []) << [every, foes.map { |f| f.to_s }, most, area]
  end

  def person(id, look:, at:, dir: :down, walk: 0, gone: nil, &block)
    d = RdWalk::DIR_NAMES[dir.to_s] || raise(ArgumentError, "rpg_demo: #{id}: no direction #{dir}")
    @people << [id, look, at[0], at[1], d, walk, block, gone&.to_s]
  end

  def chest(at:, item: nil, gold: 0)
    @chests << [at[0], at[1], item, gold]
  end

  def search(at:, &block)
    @searches << [at[0], at[1], block]
  end

  def step(at:, &block)
    @steps << [at[0], at[1], block]
  end
end

# What an event's block runs with: its words, in three kinds.
#
# Reading the game (views, script_view.rb; nothing here changes it):
#   party                  the members in walking order: party.size,
#                          party.leader, party[:id] (nil when not in it),
#                          party.include?(:id), party.ids, each / map /
#                          any? / all? / count
#   party[:id], party.leader
#                          id name level hp max_hp mp max_mp exp next_exp
#                          power armor speed alive? asleep? poisoned?
#                          equipped?("name") equip (names) knows?("spell")
#   bag                    bag["薬草"] (how many, 0 when none),
#                          bag.has?("薬草"), bag.items, bag.size
#   money                  the gold the party has
#   player                 map (a Symbol), x, y, facing (:up ..), in?(:map)
#   stats                  steps battles wins escapes play_time (seconds) saves
#   me                     the event running: id, x, y, first_time?, self[:a]
#   rand(n)                Ruby's own: 0 to n - 1
#
# Plain values, written through the views (they go in the save):
#   flags[:f] = true / false        (flags[:f] reads it)
#   vars[:v] = n, vars[:v] += n     whole numbers; vars[:v] is 0 until written
#   me.self[:a] = true / false / n  the event's own record (nil until written)
#
# me.first_time? is true for the whole of an event's first run: the event
# is noted as run when it starts, so "if me.first_time?" picks the first
# talk however the event ends (a person's event is its id on its map;
# a search, step or arrive is its map and place).
#
# Verbs (they do something; some wait for the player):
#   say "text"             show it; wait until the player reads on
#   ask "text"             show it with はい / いいえ: true or false
#   choose "text", "a", .. show it with the options: the index chosen
#   set :f  clear :f       a flag on / off (the same as flags[:f] = ..)
#   give "item"  take "item"  gold(n)   (n < 0 pays)
#   warp :map, x, y, :dir  go to another map (the event goes on there)
#   join :id               a member (members.json) joins the party, as strong
#                          as its weakest; the person of that id on the map goes
#                          with it (a person whose id walks in the party is
#                          not put on its map)
#   leave :id              the person of that id on this map goes away (until
#                          the map is entered again: pair it with gone:)
#   battle :id, .. [boss: true]
#                          fight these monsters (a boss cannot be fled):
#                          true if won. A wipe-out ends the event there.
#   shop "薬草", ..    a shop selling these (buy and sell)
#   inn 5                  an inn: gold a person for the night; it becomes
#                          where the party wakes after a wipe-out
#   church                 bring the fallen back, for gold
#   recover                everyone standing gets HP and MP back (for nothing)
#   ending                 the credits, then the title (the event's last word)
class RdScript
  def initialize(runner, game, world)
    @runner = runner
    @game = game
    @world = world
    @party = RdPartyView.new(game)
    @bag = RdBagView.new(game)
    @flags = RdFlagsView.new(game)
    @vars = RdVarsView.new(game)
    @me = RdMeView.new(game)
    @player = RdPlayerView.new(world)
    @stats = RdStatsView.new(game)
  end

  # An event starts: owner is [id, key, x, y] (RdWorld) or nil (the
  # engine's own events: the menu, a chest, a battle on the way).
  def begin_event(owner)
    @me.set(owner, owner ? @game.first_run(owner[1]) : false)
  end

  def party = @party
  def bag = @bag
  def money = @game.gold
  def flags = @flags
  def vars = @vars
  def me = @me
  def player = @player
  def stats = @stats

  def say(text) = @runner.say(text)
  def ask(text) = @runner.choose(text, ["はい", "いいえ"], 1) == 0
  def choose(text, *labels) = @runner.choose(text, labels, nil)

  def set(name) = @game.set_flag(name.to_s, true)
  def clear(name) = @game.set_flag(name.to_s, false)
  def give(item) = @game.give(item)
  def take(item) = @game.take(item)

  def gold(amount)
    @game.gold += amount
  end

  def leave(id) = @world.leave(id)

  def join(id)
    m = @world.join(id.to_s)
    say "#{m.name}が仲間に加わった！"
  end

  def warp(map, x, y, dir = :keep)
    @world.warp(map.to_s, x, y, dir == :keep ? RdWalk::KEEP : RdWalk::DIR_NAMES[dir.to_s])
  end

  def battle(*ids, boss: false)
    @world.battle(ids.map { |id| id.to_s }, boss) == RdBattle::WON
  end

  def shop(*goods) = @world.shop.shop(goods)
  def inn(price) = @world.shop.inn(price)
  def church = @world.shop.church

  # The game's end: the credits roll, then the title (the event's last word).
  def ending = @world.ending
  def title_screen = @world.title_screen

  def recover
    party = @game.party
    i = 0
    while i < party.size
      party[i].restore if party[i].alive?
      i += 1
    end
  end
  def menu = @world.menu
end

# Raised in an event's fiber when the party was wiped out: the event stops.
class RdWipedOut < StandardError
end

# Runs one event at a time in a Fiber. The app passes the player's keys in
# (ok, move, cancel) and calls update every frame.
class RdEventRunner
  PAUSE_MS = 350                 # a line of a battle stays this long once typed

  attr_reader :panes

  # sound: the RdSound (a choice clicks as its cursor moves).
  def initialize(window, panes, game, world, sound)
    @window = window
    @panes = panes
    @sound = sound
    @script = RdScript.new(self, game, world)
    @fiber = nil
    @wait = nil                  # :read (say), :typing (before a choice), :choice,
                                 # :pause (a line that goes on by itself), :sleep,
                                 # :pick (a list of RdPanes), :key (any key)
    @pane = nil
    @cancel_to = nil
    @due = nil
  end

  def running? = !@fiber.nil?

  # owner: what the event belongs to, for `me` (RdWorld#owner), or nil.
  def start(block, owner = nil)
    @script.begin_event(owner)
    @fiber = Fiber.new do
      begin
        @script.instance_eval(&block)
      rescue RdWipedOut
      end
      nil
    end
    go(nil)
  end

  # ---- the player ----

  def ok
    case @wait
    when :read, :pause
      if @window.typed?
        go(nil)
      else
        @window.finish_line
      end
    when :typing then @window.finish_line
    when :choice
      @sound.se(:ok)
      go(@window.choice)
    when :pick
      if @pane.size > 0 && @pane.enabled?(@pane.index)
        @sound.se(:ok)
        go(@pane.index)
      end
    when :key then go(nil)
    end
  end

  def move(d)
    case @wait
    when :choice
      @sound.se(:move)
      @window.move(d)
    when :pick
      @sound.se(:move)
      @pane.move(d)
    end
  end

  def cancel
    case @wait
    when :choice
      if @cancel_to
        @sound.se(:back)
        go(@cancel_to)
      end
    when :pick
      @sound.se(:back)
      go(-1)
    when :key then go(nil)
    end
  end

  # Type and blink; go on once a choice's question is shown. True when the
  # screen changed.
  def update(now)
    drew = @window.update(now)
    if @wait == :typing && @window.typed?
      @wait = :choice
      @window.choose(@labels)
      drew = true
    elsif @wait == :pause && @window.typed?
      @due ||= now + PAUSE_MS
      go(nil) if now >= @due
    elsif @wait == :sleep
      @due ||= now + @sleep_ms
      go(nil) if now >= @due
    end
    drew
  end

  # ---- for RdScript, inside the fiber ----

  def say(text)
    @window.say(text)
    @window.waiting = true
    wait(:read)
  end

  # cancel_to: the index cancel answers (nil: cannot cancel).
  def choose(text, labels, cancel_to)
    @window.say(text)
    @labels = labels
    @cancel_to = cancel_to
    wait(:typing)
  end

  # Show text in an emptied box and go on at once (a prompt over a list
  # being picked from).
  def show(text)
    @window.clear_text
    @window.say(text)
  end

  # Show text; go on by itself a moment after it is typed (or on a press).
  def pause(text)
    @window.say(text)
    wait(:pause)
  end

  # Pick from a list pane (RdPanes#list): the index, or -1 when cancelled.
  def pick(pane)
    @pane = pane
    @panes.active = pane
    i = wait(:pick)
    @panes.active = nil
    @pane = nil
    i
  end

  # Wait for the action or cancel key (after showing something).
  def wait_key = wait(:key)

  # Close the message box (the event goes on).
  def hush = @window.close

  # Wait ms, showing nothing new.
  def sleep(ms)
    @sleep_ms = ms
    wait(:sleep)
  end

  def clear = @window.clear_text
  def char_ms=(ms)
    @window.char_ms = ms
  end

  private

  def wait(what)
    @wait = what
    Fiber.yield
  end

  def go(value)
    fiber = @fiber
    return unless fiber
    @wait = nil
    @due = nil
    @window.waiting = false
    @window.hide_choice if @labels
    @labels = nil
    fiber.resume(value)
    return unless @fiber.equal?(fiber) && !fiber.alive?
    @fiber = nil
    @window.close
    @panes.close
  end
end
