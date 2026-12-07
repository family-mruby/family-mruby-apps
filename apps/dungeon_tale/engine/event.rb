# dungeon_tale engine: running events (written in the scenario language,
# see dsl.rb).
#
# An event's block is run with the script, which queues steps; the steps
# are then played in order until one waits for the player: a talk's line
# (until proceed), a question (until answer), a choice (until its menu is
# chosen), or a battle (until it is won). The block given to the step that
# waited then runs, and its steps are played before the rest. The lists
# being played are a stack of (list, position).
#
# An event with once: true is marked done (a flag) only when it has played
# to its end.
class DtEventRunner
  attr_reader :menu

  def initialize(game)
    @game = game
    @script = DtScript.new(game, game.scenario.lang)
    reset
  end

  # Drop whatever was running.
  def reset
    @lists = []
    @pos = []
    @asking = nil         # the block awaiting a yes / no
    @menu = nil           # the choice being made (a DtChoice)
    @waiting = false      # a line awaiting proceed
    @won = nil            # the battle being fought: its step
    @once_key = nil
  end

  def asking? = !@asking.nil?
  def waiting? = @waiting

  # Run event (a DtEvent); once_key names it among the game's flags.
  def start(event, once_key)
    return if event.once && @game.flag?(once_key)
    @once_key = event.once ? once_key : nil
    @script.speaker = nil
    steps = []
    @script.into(steps)
    @script.instance_eval(&event.block)
    push(steps)
    run
  end

  def answer(yes)
    block = @asking
    return unless block
    @asking = nil
    follow(block, yes)
  end

  def proceed
    return unless @waiting
    @waiting = false
    run
  end

  def chosen(i)
    choice = @menu
    return unless choice
    @menu = nil
    follow(choice.block, i)
  end

  # The event's battle was won: its block, then the rest.
  def resume
    step = @won
    return unless step
    @won = nil
    @script.speaker = step[4]
    step[3] ? follow(step[3], nil) : run
  end

  private

  def busy?
    @asking || @menu || @waiting || @won
  end

  # Run the block that follows an answer, then go on.
  def follow(block, value)
    steps = []
    @script.into(steps)
    block.call(value)
    push(steps)
    run
  end

  def push(list)
    return if list.empty?
    @lists << list
    @pos << 0
  end

  def run
    while !busy? && !@lists.empty?
      top = @lists.length - 1
      list = @lists[top]
      i = @pos[top]
      if i >= list.length
        @lists.pop
        @pos.pop
      else
        @pos[top] = i + 1
        play(list[i])
      end
    end
    finish if @lists.empty? && !busy?
  end

  def finish
    @game.set_flag(@once_key, true) if @once_key
    @once_key = nil
  end

  def play(s)
    g = @game
    case s[0]
    when :say then g.say_text(s[1])
    when :line
      g.say_text(s[1])
      @waiting = true
    when :ask
      g.say_text(s[1])
      @script.speaker = s[3]
      @asking = s[2]
    when :choose
      g.say_text(s[1])
      @script.speaker = s[4]
      @menu = DtChoice.new(self, s[2], s[3])
    when :fight
      @won = s
      g.start_battle(s[1], s[2], true)
    when :set then g.set_flag(s[1], true)
    when :clear then g.set_flag(s[1], false)
    when :add then g.add_count(s[1], s[2])
    when :give then g.receive(s[1])
    when :take then g.party.take_item(s[1])
    when :gold then g.add_gold(s[1])
    when :go then g.go_floor(s[1], s[2], s[3], s[4])
    when :warp then g.warp(s[1], s[2], s[3])
    when :recover then g.party.members.each { |m| m.rest if m.alive? }
    when :spin then g.spin
    when :back then g.step_back
    when :town then g.go_town
    when :open then g.open_side(s[1], s[2], s[3])
    end
  end
end

# A choice an event offers: the same menu as DtBattle's (see battle.rb).
class DtChoice
  attr_reader :labels, :block

  def initialize(runner, labels, block)
    @runner = runner
    @labels = labels
    @block = block
  end

  def actor = nil
  def enabled?(i) = i < @labels.length
  def cancellable? = false

  def choose(i)
    @runner.chosen(i) if enabled?(i)
  end

  def cancel; end
end
