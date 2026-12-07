# dungeon_tale engine: the town -- the inn, the stable, the temple, the
# shop (DtShop), the way back to the maze, and starting over. The same menu as DtBattle's
# (see dt_battle.rb). What each place does is the game's
# (DtGame#stay_inn ...); this only asks.
class DtTown
  ASK_PLACE = 0
  ASK_RAISE = 1           # whom the temple raises
  ASK_RESTART = 2         # really throw the journey away?

  INN = 0
  STABLE = 1
  TEMPLE = 2
  SHOP = 3
  LEAVE = 4
  RESTART = 5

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
    @ask != ASK_PLACE
  end

  def choose(i)
    return unless i < @labels.length && @enabled[i]
    case @ask
    when ASK_RAISE
      @game.raise_member(@dead[i])
      return ask(ASK_PLACE)
    when ASK_RESTART
      return @game.new_journey if i == 0
      @game.say("stay")
      return ask(ASK_PLACE)
    end
    case i
    when INN then @game.stay_inn
    when STABLE then @game.stay_stable
    when TEMPLE then return temple
    when SHOP then return @game.open_shop
    when LEAVE then return @game.leave_town
    when RESTART
      @game.say("restart_ask")
      return ask(ASK_RESTART)
    end
    ask(ASK_PLACE)        # the inn's price may now be out of reach
  end

  def cancel
    ask(ASK_PLACE) if cancellable?
  end

  # Ask again where to go (after the shop: the gold may have changed).
  def refresh
    ask(ASK_PLACE)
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
    case what
    when ASK_PLACE
      @labels << format(@sc.text("town_inn"), @sc.inn_cost) << @sc.text("town_stable") <<
        @sc.text("town_temple") << @sc.text("town_shop") << @sc.text("town_leave") <<
        @sc.text("town_restart")
      @enabled << (gold >= @sc.inn_cost) << true << true << true << true << true
    when ASK_RAISE
      @dead.each do |m|
        cost = @game.raise_cost(m)
        @labels << format(@sc.text("raise_label"), m.name, cost)
        @enabled << (gold >= cost)
      end
    when ASK_RESTART
      @labels << @sc.text("yes") << @sc.text("no")
      @enabled << true << true
    end
  end
end
