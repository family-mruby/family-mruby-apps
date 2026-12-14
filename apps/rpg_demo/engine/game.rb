# rpg_demo engine: RdGame, what the story has come to -- the party, flags,
# the bag, the gold, and the doors and chests opened on each map.
#
# Plain data: the save (step 4) writes it as it is. Items are names for now;
# step 4 gives them a table.
class RdGame
  attr_reader :bag, :party
  attr_accessor :gold

  # party: the RdMembers, in walking order.
  def initialize(party)
    @party = party
    @flags = {}
    @bag = []
    @gold = 0
    @opened = {}        # map index => squares opened (y * width + x)
  end

  # Anyone still standing.
  def alive?
    i = 0
    while i < @party.size
      return true if @party[i].alive?
      i += 1
    end
    false
  end

  def flag?(name) = @flags[name] == true

  def set_flag(name, on)
    if on
      @flags[name] = true
    else
      @flags.delete(name)
    end
  end

  def give(item)
    @bag << item
  end

  def has?(item) = !@bag.index(item).nil?

  def take(item)
    i = @bag.index(item)
    @bag.delete_at(i) if i
    !i.nil?
  end

  # The squares opened on map index (a list the caller adds to).
  def opened(index) = (@opened[index] ||= [])
end
