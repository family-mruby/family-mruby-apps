# rpg_demo engine: RdMember, one of the party -- its level, experience and
# strengths, and how it grows.
#
# A member is made from its entry in scenario/members.json (the strengths at
# level 1 and, under "grow", what each level adds: [fewest, most]); the
# levels table there is the experience each level needs. Strengths are
# plain numbers kept here, so the save (step 4) writes them as they are.
class RdMember
  STATS = ["hp", "mp", "power", "armor", "speed"]

  attr_reader :id, :name, :look, :level, :max_hp, :max_mp, :power, :armor, :speed
  attr_accessor :hp, :mp, :exp

  # entry: the member's members.json entry; levels: the table.
  def initialize(entry, levels)
    @entry = entry
    @levels = levels
    @id = entry["id"]
    @name = entry["name"]
    @look = entry["look"]
    @level = 1
    @exp = 0
    @max_hp = @hp = entry["hp"]
    @max_mp = @mp = entry["mp"]
    @power = entry["power"]
    @armor = entry["armor"]
    @speed = entry["speed"]
  end

  def alive? = @hp > 0

  def hurt(n)
    @hp -= n
    @hp = 0 if @hp < 0
  end

  # Back on its feet with everything full (an inn, or after a wipe-out).
  def restore
    @hp = @max_hp
    @mp = @max_mp
  end

  # The experience the next level needs, or nil at the top.
  def next_exp = @levels[@level]

  # Up one level if the experience is there: what each strength gained,
  # [hp, mp, power, armor, speed], or nil.
  def level_up
    need = next_exp
    return nil unless need && @exp >= need
    @level += 1
    grow = @entry["grow"]
    gains = []
    i = 0
    while i < STATS.size
      r = grow[STATS[i]]
      gains << r[0] + rand(r[1] - r[0] + 1)
      i += 1
    end
    @max_hp += gains[0]
    @hp += gains[0]
    @max_mp += gains[1]
    @mp += gains[1]
    @power += gains[2]
    @armor += gains[3]
    @speed += gains[4]
    gains
  end
end
