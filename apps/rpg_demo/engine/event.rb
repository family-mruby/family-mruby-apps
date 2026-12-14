# rpg_demo engine: events -- the people, chests and spots of a map, written
# in the scenario language (scenario/events/<map>.rb), and running them.
#
#   person :guard, look: "Soldier-Red", at: [9, 12], dir: :up do
#     say "兵士「ようこそ。」"
#   end
#   person :girl, look: "Archer-Purple", at: [4, 6], walk: 2 do ... end
#   chest at: [2, 2], item: "銅のかぎ"
#   chest at: [13, 2], gold: 120
#   search at: [16, 5] do ... end      # the action key on or before it
#   step at: [9, 13] do ... end        # walking onto it
#
# Places are the map's own coordinates. walk: how far from home a person
# wanders (0: stands). The blocks run with an RdScript as self, from the top
# down, in a Fiber: say waits for the player to read on, ask / choose for
# an answer (see RdScript).

# What a map's events file is evaluated with: it collects the map's events
# as plain data (RdWorld places them).
class RdMapDsl
  attr_reader :people, :chests, :searches, :steps

  def initialize
    @people = []                 # [id, look, x, y, dir, walk, block]
    @chests = []                 # [x, y, item or nil, gold]
    @searches = []               # [x, y, block]
    @steps = []                  # [x, y, block]
  end

  def person(id, look:, at:, dir: :down, walk: 0, &block)
    d = RdWalk::DIR_NAMES[dir.to_s] || raise(ArgumentError, "rpg_demo: #{id}: no direction #{dir}")
    @people << [id, look, at[0], at[1], d, walk, block]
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

# What an event's block runs with: its words.
#
#   say "text"             show it; wait until the player reads on
#   ask "text"             show it with はい / いいえ: true or false
#   choose "text", "a", .. show it with the options: the index chosen
#   flag?(:f) set(:f) clear(:f)
#   give "item"  take "item"  has?("item")  gold(n)  gold?(n)
#   warp :map, x, y, :dir  go to another map (the event goes on there)
class RdScript
  def initialize(runner, game, world)
    @runner = runner
    @game = game
    @world = world
  end

  def say(text) = @runner.say(text)
  def ask(text) = @runner.choose(text, ["はい", "いいえ"], 1) == 0
  def choose(text, *labels) = @runner.choose(text, labels, nil)

  def flag?(name) = @game.flag?(name.to_s)
  def set(name) = @game.set_flag(name.to_s, true)
  def clear(name) = @game.set_flag(name.to_s, false)
  def give(item) = @game.give(item)
  def take(item) = @game.take(item)
  def has?(item) = @game.has?(item)
  def gold?(amount) = @game.gold >= amount

  def gold(amount)
    @game.gold += amount
  end

  def warp(map, x, y, dir = :keep)
    @world.warp(map.to_s, x, y, dir == :keep ? RdWalk::KEEP : RdWalk::DIR_NAMES[dir.to_s])
  end
end

# Runs one event at a time in a Fiber. The app passes the player's keys in
# (ok, move, cancel) and calls update every frame.
class RdEventRunner
  def initialize(window, game, world)
    @window = window
    @script = RdScript.new(self, game, world)
    @fiber = nil
    @wait = nil                  # :read (say), :typing (before a choice), :choice
    @cancel_to = nil
  end

  def running? = !@fiber.nil?

  def start(block)
    @fiber = Fiber.new do
      @script.instance_eval(&block)
      nil
    end
    go(nil)
  end

  # ---- the player ----

  def ok
    case @wait
    when :read
      if @window.typed?
        go(nil)
      else
        @window.finish_line
      end
    when :typing then @window.finish_line
    when :choice then go(@window.choice)
    end
  end

  def move(d)
    @window.move(d) if @wait == :choice
  end

  def cancel
    go(@cancel_to) if @wait == :choice && @cancel_to
  end

  # Type and blink; go on once a choice's question is shown. True when the
  # screen changed.
  def update(now)
    drew = @window.update(now)
    if @wait == :typing && @window.typed?
      @wait = :choice
      @window.choose(@labels)
      drew = true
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

  private

  def wait(what)
    @wait = what
    Fiber.yield
  end

  def go(value)
    fiber = @fiber
    return unless fiber
    @wait = nil
    @window.waiting = false
    @window.hide_choice if @labels
    @labels = nil
    fiber.resume(value)
    return unless @fiber.equal?(fiber) && !fiber.alive?
    @fiber = nil
    @window.close
  end
end
