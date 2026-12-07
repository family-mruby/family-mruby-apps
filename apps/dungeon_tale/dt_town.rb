# dungeon_tale engine: the town -- the inn, the stable, the temple, and
# the way back to the maze. The same menu as DtBattle's (see
# dt_battle.rb). What each place does is the game's (DtGame#stay_inn ...);
# this only asks.
class DtTown
  ASK_PLACE = 0
  ASK_RAISE = 1           # whom the temple raises

  INN = 0
  STABLE = 1
  TEMPLE = 2
  LEAVE = 3

  attr_reader :labels

  def initialize(game)
    @game = game
    @sc = game.scenario
    ask(ASK_PLACE)
  end

  def actor = nil

  def enabled?(i)
    @enabled[i]
  end

  def cancellable?
    @ask == ASK_RAISE
  end

  def choose(i)
    return unless i < @labels.length && @enabled[i]
    if @ask == ASK_RAISE
      @game.raise_member(@dead[i])
      return ask(ASK_PLACE)
    end
    case i
    when INN then @game.stay_inn
    when STABLE then @game.stay_stable
    when TEMPLE then return temple
    when LEAVE then return @game.leave_town
    end
    ask(ASK_PLACE)        # the inn's price may now be out of reach
  end

  def cancel
    ask(ASK_PLACE) if cancellable?
  end

  private

  def temple
    @dead = @game.party.members.reject { |m| m.alive? }
    return @game.say("no_dead") if @dead.empty?
    ask(ASK_RAISE)
  end

  def ask(what)
    @ask = what
    @labels = []
    @enabled = []
    gold = @game.party.gold
    if what == ASK_PLACE
      @labels << format(@sc.text("town_inn"), @sc.inn_cost) << @sc.text("town_stable") <<
        @sc.text("town_temple") << @sc.text("town_leave")
      @enabled << (gold >= @sc.inn_cost) << true << true << true
    else
      @dead.each do |m|
        cost = @game.raise_cost(m)
        @labels << format(@sc.text("raise_label"), m.name, cost)
        @enabled << (gold >= cost)
      end
    end
  end
end
