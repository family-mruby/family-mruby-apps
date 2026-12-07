# dungeon_tale engine: the shop in town. The same menu as DtBattle's (see
# dt_battle.rb): which sort (weapons, armour, tools), which item, and for
# something worn, who wears it. Buying is the game's (DtGame#buy_gear,
# #buy_tool); this only asks. Cancelling at the first question leaves.
class DtShop
  ASK_SORT = 0
  ASK_ITEM = 1
  ASK_WHO = 2

  SORTS = ["weapon", "armor", "tool"]

  attr_reader :labels

  def initialize(game)
    @game = game
    @sc = game.scenario
    @party = game.party
    @closed = false
    ask(ASK_SORT)
  end

  def closed? = @closed
  def actor = nil
  def cancellable? = true

  def enabled?(i)
    @enabled[i]
  end

  def choose(i)
    return unless i < @labels.length && @enabled[i]
    case @ask
    when ASK_SORT
      @sort = SORTS[i]
      @ids = @sc.shop_items(@sort)
      ask(ASK_ITEM)
    when ASK_ITEM
      @id = @ids[i]
      if @sort == "tool"
        @game.buy_tool(@id)
        ask(ASK_ITEM)                     # the gold left may change the list
      else
        item = @sc.item(@id)
        @game.line("shop_#{@sort}_ask", item["name"], item[@sort == "weapon" ? "power" : "armor"])
        ask(ASK_WHO)
      end
    when ASK_WHO
      @game.buy_gear(@party.members[i], @id)
      ask(ASK_ITEM)
    end
  end

  def cancel
    if @ask == ASK_SORT
      @closed = true
    else
      ask(@ask - 1)
    end
  end

  private

  def ask(what)
    @ask = what
    @labels = []
    @enabled = []
    gold = @party.gold
    case what
    when ASK_SORT
      SORTS.each do |s|
        @labels << @sc.text("shop_" + s)
        @enabled << !@sc.shop_items(s).empty?
      end
    when ASK_ITEM
      @ids.each do |id|
        item = @sc.item(id)
        @labels << "#{item["name"]} #{item["price"]}"
        @enabled << (gold >= item["price"] && !(@sort == "tool" && @party.bag_full?(id)))
      end
    when ASK_WHO
      item = @sc.item(@id)
      @party.members.each do |m|
        @labels << m.name
        @enabled << (m.can_equip?(item) && m.weapon != @id && m.gear != @id)
      end
    end
  end
end
