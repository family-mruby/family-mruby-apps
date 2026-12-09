# dungeon_tale engine: running events (written in the scenario language,
# see dsl.rb).
#
# An event's block runs in a Fiber, from the top down, doing what it says
# as it goes. Where it needs the player -- a talk's line (until proceed), a
# question (until answer), a choice (until its menu is chosen), a battle
# (until it is won) -- it waits: the fiber yields, and the player's answer
# resumes it with the value the script gets back. A battle lost or fled
# drops the fiber, which ends the event there.
#
# An event with once: true is marked done (a flag) only when it has run
# to its end.
class DtEventRunner
  attr_reader :menu

  def initialize(game)
    @game = game
    @script = DtScript.new(game, self, game.scenario.lang)
    reset
  end

  # Drop whatever was running.
  def reset
    @fiber = nil
    @wait = nil           # what the event waits for: :line, :ask, :choose, :fight
    @menu = nil           # the choice being made (a DtChoice)
    @said = 0             # lines said since the player last read on
  end

  def asking? = @wait == :ask
  def waiting? = @wait == :line

  # Run event (a DtEvent); once_key names it among the game's flags.
  def start(event, once_key)
    return if event.once && @game.flag?(once_key)
    reset
    @fiber = Fiber.new do
      @script.instance_eval(&event.block)
      @game.set_flag(once_key, true) if event.once
    end
    go(nil)
  end

  # ---- the player's answers ----

  def answer(yes)
    go(yes) if @wait == :ask
  end

  def proceed
    go(nil) if @wait == :line
  end

  def chosen(i)
    return unless @wait == :choose
    @menu = nil
    go(i)
  end

  # The event's battle was won.
  def won
    go(true) if @wait == :fight
  end

  # ---- for DtScript, inside the event's fiber ----

  # A line in the messages. When the box is full of lines the player has
  # not read on from, wait for them first.
  def say(text)
    wait(:line) if @said >= DtGame::MAX_MESSAGES
    @game.say_text(text)
    @said += 1
  end

  def line(text)
    say(text)
    wait(:line)
  end

  # true or false.
  def ask(text)
    say(text)
    wait(:ask)
  end

  # The index chosen.
  def choose(text, labels)
    say(text)
    @menu = DtChoice.new(self, labels)
    wait(:choose)
  end

  # Returns only when the battle is won.
  def fight(spec, can_run)
    @game.start_battle(spec, can_run, true)
    wait(:fight)
  end

  private

  def wait(what)
    @wait = what
    @said = 0
    Fiber.yield
  end

  def go(value)
    fiber = @fiber
    return unless fiber
    @wait = nil
    fiber.resume(value)
    @fiber = nil if @fiber.equal?(fiber) && !fiber.alive?
  end
end

# A choice an event offers: the same menu as DtBattle's (see battle.rb).
class DtChoice
  attr_reader :labels

  def initialize(runner, labels)
    @runner = runner
    @labels = labels
  end

  def actor = nil
  def enabled?(i) = i < @labels.length
  def cancellable? = false

  def choose(i)
    @runner.chosen(i) if enabled?(i)
  end

  def cancel; end
end
