# dungeon_tale engine: running events.
#
# An event (in a floor's "events") is a list of commands, each a one-key
# object. Text is always a key of the floor's or the scenario's "text".
#
#   {"msg": "key"}                          show a line
#   {"ask": "key", "yes": [...], "no": [...]}  wait for yes / no
#   {"set": "flag"}  {"clear": "flag"}      flags live for the whole game
#   {"if": "flag", "then": [...], "else": [...]}
#   {"floor": [n, x, y, "S"]}               go to floor n (0 = the first)
#   {"warp": [x, y, "N"]}                   move within this floor
#   {"spin": true}                          face a random way
#   {"back": true}                          return to the cell walked from
#   {"open": [x, y, "E"]}                   open that side (a gate) for good
#   {"town": true}                          back to town (and save)
#   {"fight": [["id", 1, 3], ...]}          a battle: groups of 1..3 of a
#                                           monster; "run": false forbids
#                                           fleeing. Winning goes on; fleeing
#                                           steps back and ends the event.
#
# An event may say "once": true (once it has run to its end, never again) and
# "mark": "up" / "down" (stairs, drawn in the view and on the map).
# An event with "bump": "E" runs not when its cell is entered but when the
# party walks into that side of it (a locked gate, a wall that speaks).
#
# Commands run until an "ask" or a "fight"; the answer, or winning,
# resumes them. Nested lists are a stack of (list, position) so nothing
# is copied.
class DtEventRunner
  attr_reader :question

  def initialize(game)
    @game = game
    reset
  end

  # Drop whatever was running.
  def reset
    @lists = []
    @pos = []
    @ask = nil
    @question = nil
    @fighting = false
    @once_key = nil
  end

  def asking?
    !@question.nil?
  end

  # Run event (a Hash); once_key names it among the game's flags.
  def start(event, once_key)
    return if event["once"] && @game.flag?(once_key)
    @once_key = event["once"] ? once_key : nil
    push(event["do"])
    run
  end

  def answer(yes)
    return unless @ask
    branch = @ask[yes ? "yes" : "no"]
    @ask = nil
    @question = nil
    push(branch)
    run
  end

  # The event's battle was won: go on.
  def resume
    @fighting = false
    run
  end

  private

  def push(list)
    return unless list
    @lists << list
    @pos << 0
  end

  def run
    while @question.nil? && !@fighting && !@lists.empty?
      top = @lists.length - 1
      list = @lists[top]
      i = @pos[top]
      if i >= list.length
        @lists.pop
        @pos.pop
      else
        @pos[top] = i + 1
        exec(list[i])
      end
    end
    finish if @lists.empty? && @question.nil? && !@fighting
  end

  def finish
    @game.set_flag(@once_key, true) if @once_key
    @once_key = nil
  end

  def exec(cmd)
    if (key = cmd["msg"])
      @game.say(key)
    elsif (key = cmd["ask"])
      @game.say(key)
      @ask = cmd
      @question = key
    elsif (flag = cmd["set"])
      @game.set_flag(flag, true)
    elsif (flag = cmd["clear"])
      @game.set_flag(flag, false)
    elsif (flag = cmd["if"])
      push(@game.flag?(flag) ? cmd["then"] : cmd["else"])
    elsif (to = cmd["floor"])
      @game.go_floor(to[0], to[1], to[2], DtFloor.dir_of(to[3]))
    elsif (to = cmd["warp"])
      @game.warp(to[0], to[1], to[2] ? DtFloor.dir_of(to[2]) : nil)
    elsif cmd["spin"]
      @game.spin
    elsif cmd["back"]
      @game.step_back
    elsif (groups = cmd["fight"])
      @fighting = true
      @game.start_battle(groups, cmd["run"] != false, true)
    elsif cmd["town"]
      @game.go_town
    elsif (at = cmd["open"])
      @game.open_side(at[0], at[1], DtFloor.dir_of(at[2]))
    else
      puts "dungeon_tale: unknown command #{cmd.inspect}"
    end
  end
end
