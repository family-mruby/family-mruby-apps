# dungeon_tale engine: the party -- who is in it, and where it stands.
#
# Members come from the scenario's "party" list; their job (from "jobs")
# says how they grow and which spells they learn at which level. The first
# FRONT members stand in the front row: only they can strike with
# weapons, and they take most blows.

# One member of the party.
class DtMember
  attr_reader :name, :job, :level, :spells, :max_hp, :max_mp, :armor, :speed,
              :weapon, :gear
  attr_accessor :hp, :mp, :exp, :ward, :guarding,
                :status   # nil, "poison" or "sleep"

  # data: the member's entry; name and job_name already in the machine's
  # language; job: the job's entry ("grow", "spells": [[id, level], ...]).
  def initialize(data, name, job_name, job)
    @name = name
    @job = job_name
    @job_id = data["job"]
    @job_data = job
    @weapon = nil         # item ids, and what they add
    @weapon_bonus = 0
    @gear = nil
    @gear_bonus = 0
    @level = 1
    @max_hp = data["hp"]
    @max_mp = data["mp"] || 0
    @power = data["power"]
    @armor = data["armor"]
    @speed = data["speed"]
    @hp = @max_hp
    @mp = @max_mp
    @exp = 0
    @ward = 0             # armour a spell gives for one battle
    @guarding = false     # for one round
    @status = nil
    learn
  end

  # Go up one level: each number grows by the job's "grow" ([fewest, most]).
  # Returns the spells learnt now.
  def grow
    g = @job_data["grow"]
    hp = gain(g["hp"])
    @max_hp += hp
    @hp += hp if alive?
    @max_mp += gain(g["mp"])
    @power += gain(g["power"])
    @armor += gain(g["armor"])
    @speed += gain(g["speed"])
    @level += 1
    known = @spells
    learn
    @spells.reject { |id| known.include?(id) }
  end

  # Can this member's job use item (an entry of dt_items.json)?
  def can_equip?(item)
    item["jobs"].include?(@job_id)
  end

  # Put on item id (a weapon or armour) in place of what was worn there.
  # Returns the id taken off, or nil.
  def equip(id, item)
    if item["kind"] == "weapon"
      old = @weapon
      @weapon = id
      @weapon_bonus = item["power"]
    else
      old = @gear
      @gear = id
      @gear_bonus = item["armor"]
    end
    old
  end

  def power
    @power + @weapon_bonus
  end

  # What a save keeps of the member (base numbers; the items on top).
  def to_save
    { "level" => @level, "exp" => @exp, "hp" => @hp, "mp" => @mp,
      "max_hp" => @max_hp, "max_mp" => @max_mp,
      "power" => @power, "armor" => @armor, "speed" => @speed,
      "weapon" => @weapon, "gear" => @gear, "status" => @status }
  end

  def restore(s)
    @level = s["level"]
    @exp = s["exp"]
    @hp = s["hp"]
    @mp = s["mp"]
    @max_hp = s["max_hp"]
    @max_mp = s["max_mp"]
    @power = s["power"]
    @armor = s["armor"]
    @speed = s["speed"]
    @status = s["status"]
    learn
  end

  def alive?
    @hp > 0
  end

  # Alive and awake: can be given an order.
  def can_act?
    @hp > 0 && @status != "sleep"
  end

  def defense
    @armor + @gear_bonus + @ward
  end

  # Restore MP by n (not past the most); returns the points restored.
  def refill(n)
    n = @max_mp - @mp if @mp + n > @max_mp
    @mp += n
    n
  end

  def hurt(n)
    @hp -= n
    return if @hp > 0
    @hp = 0
    @status = nil         # the fallen are past poison
  end

  # Heal n points (not past the most); returns the points healed.
  def heal(n)
    n = @max_hp - @hp if @hp + n > @max_hp
    @hp += n
    n
  end

  # Back to full strength and well (a night at the inn).
  def rest
    @hp = @max_hp
    @mp = @max_mp
    @status = nil
  end

  private

  def learn
    @spells = []
    list = @job_data["spells"]
    list.each { |s| @spells << s[0] if s[1] <= @level } if list
  end

  def gain(range)
    return 0 unless range
    range[0] + rand(range[1] - range[0] + 1)
  end
end

# The party: its members, gold and bag, where it stands and which way it
# faces.
class DtParty
  FRONT = 2
  BAG_MAX = 9           # of each item

  attr_reader :members, :x, :y, :dir, :bag
  attr_accessor :gold

  def initialize(members)
    @members = members
    @gold = 0
    @bag = {}             # item id -> how many
  end

  def count(id)
    @bag[id] || 0
  end

  def bag_full?(id)
    count(id) >= BAG_MAX
  end

  def add_item(id)
    @bag[id] = count(id) + 1
  end

  # Take one id out of the bag; false when there is none.
  def take_item(id)
    n = count(id)
    return false if n == 0
    if n == 1
      @bag.delete(id)
    else
      @bag[id] = n - 1
    end
    true
  end

  # The ids in the bag, in the order they came.
  def items
    @bag.keys
  end

  def restore_bag(bag)
    @bag = bag || {}
  end

  def alive?
    i = 0
    while i < @members.length
      return true if @members[i].alive?
      i += 1
    end
    false
  end

  def front?(i)
    i < FRONT
  end

  def place(x, y, dir)
    @x = x
    @y = y
    @dir = dir
  end

  # by: -1 turns left, 1 turns right, 2 turns around.
  def turn(by)
    @dir = (@dir + by) & 3
  end

  # Step one cell; rel 0 = forward, 2 = backward (facing kept).
  # Returns the kind of side crossed (OPEN or DOOR), or nil when a wall
  # or a gate blocks the way.
  def step(floor, rel)
    d = (@dir + rel) & 3
    kind = floor.side(@x, @y, d)
    return nil unless DtFloor.passable?(kind)
    @x += DtFloor::DX[d]
    @y += DtFloor::DY[d]
    floor.mark_seen(@x, @y)
    sicken
    kind
  end

  private

  # Poison takes 1 HP a step from those who have it, but never the last.
  def sicken
    i = 0
    while i < @members.length
      m = @members[i]
      m.hp -= 1 if m.status == "poison" && m.hp > 1
      i += 1
    end
  end
end
