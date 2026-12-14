# rpg_demo engine: RdMember, one of the party -- its level, experience,
# strengths and what it wears, and how it grows.
#
# A member is made from its entry in scenario/members.json (the strengths at
# level 1, what it wears at the start, and under "grow" what each level adds:
# [fewest, most]); the levels table there is the experience each level needs.
# power and armor are its own plus what it wears (RdItems). save / load give
# and take plain data for the save file.
class RdMember
  STATS = ["hp", "mp", "power", "armor", "speed"]

  attr_reader :id, :name, :look, :level, :max_hp, :max_mp, :speed, :equip
  attr_accessor :hp, :mp, :exp

  # entry: the member's members.json entry; levels: the table; items: RdItems.
  def initialize(entry, levels, items)
    @entry = entry
    @levels = levels
    @items = items
    @id = entry["id"]
    @name = entry["name"]
    @look = entry["look"]
    @level = 1
    @exp = 0
    @max_hp = @hp = entry["hp"]
    @max_mp = @mp = entry["mp"]
    @base_power = entry["power"]
    @base_armor = entry["armor"]
    @speed = entry["speed"]
    @equip = (entry["equip"] || [nil, nil, nil, nil]).dup
  end

  def alive? = @hp > 0

  # The strength of a blow: its own and its weapon's.
  def power
    w = @equip[0]
    w ? @base_power + @items.bonus(w) : @base_power
  end

  # Its defence: its own and what it wears.
  def armor
    a = @base_armor
    i = 1
    while i < @equip.size
      a += @items.bonus(@equip[i]) if @equip[i]
      i += 1
    end
    a
  end

  def base_power = @base_power
  def base_armor = @base_armor

  # Put on name in its place: what was there before (or nil).
  def wear(name)
    i = @items.slot(name)
    old = @equip[i]
    @equip[i] = name
    old
  end

  # Take off what is in place i: it (or nil).
  def take_off(i)
    old = @equip[i]
    @equip[i] = nil
    old
  end

  def hurt(n)
    @hp -= n
    @hp = 0 if @hp < 0
  end

  # HP back, not past the most: how much it took.
  def heal(n)
    n = @max_hp - @hp if @hp + n > @max_hp
    @hp += n
    n
  end

  # Back on its feet with everything full (after a wipe-out, at the church).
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
    @base_power += gains[2]
    @base_armor += gains[3]
    @speed += gains[4]
    gains
  end

  def save
    {"id" => @id, "level" => @level, "exp" => @exp, "hp" => @hp, "mp" => @mp,
     "max_hp" => @max_hp, "max_mp" => @max_mp, "power" => @base_power,
     "armor" => @base_armor, "speed" => @speed, "equip" => @equip}
  end

  def load(d)
    @level = d["level"]
    @exp = d["exp"]
    @hp = d["hp"]
    @mp = d["mp"]
    @max_hp = d["max_hp"]
    @max_mp = d["max_mp"]
    @base_power = d["power"]
    @base_armor = d["armor"]
    @speed = d["speed"]
    @equip = d["equip"]
  end
end
