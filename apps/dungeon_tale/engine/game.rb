# dungeon_tale engine: the game's state and rules, apart from the screen.
#
# The app asks it to walk, turn, answer and choose, and draws what it
# holds: the floor, the party, the message lines, and the question or the
# menu (a battle's, the camp's or the town's) that is up. mode says which.
#
# The journey is saved (DtSave) whenever the party is in town: on coming
# back, and after each rest. A fallen party starts again from that save.
class DtGame
  MAX_MESSAGES = 4

  WALK = 0
  ASK = 1        # a yes / no question
  BATTLE = 2
  CAMP = 3
  OVER = 4       # the party has fallen
  TOWN = 5
  WAIT = 6       # an event's line, until proceed
  CHOICE = 7     # an event's choice: the menu

  attr_reader :scenario, :floor, :party, :messages, :battle

  # store: a DtSave, or nil to keep nothing.
  def initialize(scenario, store)
    @scenario = scenario
    @store = store
    @runner = DtEventRunner.new(self)
    @messages = []
  end

  # Start in town: the saved journey, or a fresh party.
  def start
    @party = @scenario.new_party
    @flags = {}
    @counts = {}          # the scenario's counters, name -> Integer
    @zone = 0             # the zone bits of the party's cell
    @seen = {}            # floor number -> its automap, kept between visits
    @opened = {}          # floor number -> [x, y, dir, ...] sides opened
    @floor = nil
    @floor_no = nil
    @battle = nil
    @camp = nil
    @town = nil
    @shop = nil
    @event_battle = false
    @over = false
    @runner.reset
    @messages.clear
    data = @store ? @store.read : nil
    restore(data) if data
    go_town(data ? "loaded" : "new_game")
  end

  # Throw the saved journey away and start with a fresh party.
  def new_journey
    @store.erase if @store
    start
  end

  def mode
    return OVER if @over
    return TOWN if @town
    return BATTLE if @battle
    return ASK if @runner.asking?
    return WAIT if @runner.waiting?
    return CHOICE if @runner.menu
    return CAMP if @camp
    WALK
  end

  # The menu that is up (a battle's, an event's choice, the camp's, the
  # shop's or the town's), or nil.
  def menu
    return @shop if @shop
    return @town if @town
    return @battle if @battle && !@battle.playing?
    return @runner.menu if @runner.menu
    @camp
  end

  # The name of where the party is.
  def place_name
    @town ? @scenario.town_name : @floor.name
  end

  # Is something being shown that needs tick() to go on?
  def busy?
    !@battle.nil? && @battle.playing?
  end

  # The look the view draws the current floor in.
  def look
    @floor.look || @scenario.look
  end

  # ---- what the player does ----

  def answer(yes)
    @runner.answer(yes) if mode == ASK
  end

  # On from an event's line.
  def proceed
    @runner.proceed if mode == WAIT
  end

  def turn(by)
    @party.turn(by) if mode == WALK
  end

  # rel 0 = forward, 2 = backward.
  def walk(rel)
    return unless mode == WALK
    @from_x = @party.x
    @from_y = @party.y
    case @party.step(@floor, rel)
    when nil then return bump((@party.dir + rel) & 3)
    when DtFloor::DOOR then say("door")
    end
    note_zone
    id = @floor.event_id_at(@party.x, @party.y)
    if id && @floor.event(id).on_enter?
      run_event(id)
    else
      encounter
    end
  end

  # Look about the party's cell: its search event, if it has one for the
  # way the party faces.
  def search
    return unless mode == WALK
    id = @floor.event_id_at(@party.x, @party.y)
    ev = id ? @floor.event(id) : nil
    s = ev ? ev.search : nil
    if s && (s == true || s == @party.dir) && !(ev.once && flag?(once_key(id)))
      run_event(id)
    else
      say("found_nothing")
    end
  end

  # Is the party standing in the dark, or where spells fail?
  def dark? = !@floor.nil? && @floor.dark?(@party.x, @party.y)
  def quiet? = !@floor.nil? && @floor.quiet?(@party.x, @party.y)

  def choose(i)
    m = menu
    return unless m
    m.choose(i)
    after_menu
  end

  def cancel
    m = menu
    return unless m
    m.cancel
    after_menu
  end

  def open_camp
    @camp = DtCamp.new(self) if mode == WALK
  end

  # Show the battle's next action.
  def tick
    return unless busy?
    @battle.step
    end_battle if @battle.over?
  end

  # ---- what events and battles do ----

  # Add the text for key (scenario.json's "text") to the message lines.
  def say(key)
    say_text(@scenario.text(key))
  end

  # The text for key with args put into its %s / %d.
  def line(key, *args)
    say_text(format(@scenario.text(key), *args))
  end

  def say_text(text)
    @messages.shift if @messages.length >= MAX_MESSAGES
    @messages << text
  end

  # A number in [lo, hi].
  def roll(range)
    range[0] + rand(range[1] - range[0] + 1)
  end

  # A healing spell on member, or on every living member for a spell
  # whose target is "party".
  def heal(member, spell)
    if spell["target"] == "party"
      @party.members.each { |m| line("healed", m.name, m.heal(roll(spell["power"]))) if m.alive? }
      return
    end
    return line("no_effect") unless member.alive?
    line("healed", member.name, member.heal(roll(spell["power"])))
  end

  # Rid member of poison or sleep.
  def cure(member)
    return line("no_effect") unless member.alive? && member.status
    member.status = nil
    line("cured", member.name)
  end

  # Would an effect ("heal", "mana" or "cure") do member any good now?
  def helps?(kind, member)
    return false unless member.alive?
    case kind
    when "heal" then member.hp < member.max_hp
    when "mana" then member.mp < member.max_mp
    when "cure" then !member.status.nil?
    else false
    end
  end

  # An item put into the bag (not past its limit).
  def receive(id)
    @party.add_item(id) unless @party.bag_full?(id)
  end

  # Gold gained, or lost (not below none).
  def add_gold(amount)
    @party.gold += amount
    @party.gold = 0 if @party.gold < 0
  end

  # user (nil in camp) uses item id from the bag on target.
  def use_item(user, id, target)
    item = @scenario.item(id)
    return line("no_item", item["name"]) unless @party.take_item(id)
    user ? line("use_item", user.name, item["name"]) : line("used", item["name"])
    return line("no_effect") unless target.alive?
    case item["kind"]
    when "heal" then heal(target, item)
    when "mana" then line("mp_back", target.name, target.refill(roll(item["power"])))
    when "cure" then cure(target)
    end
  end

  # ---- the town ----

  # Into town (saying the text for key, if any), and save.
  def go_town(key = "town_back")
    @seen[@floor_no] = @floor.seen_cells if @floor
    @floor = nil
    @floor_no = nil
    @zone = 0
    @camp = nil
    @shop = nil
    @town = DtTown.new(self)
    say(key) if key
    save
  end

  def leave_town
    @town = nil
    load_floor(0)
    @party.place(@floor.start_x, @floor.start_y, @floor.start_dir)
    arrive
    say("enter")
    say_text(@floor.intro) if @floor.intro
  end

  # A night at the inn: the living rest, and those with exp enough grow.
  def stay_inn
    return if @party.gold < @scenario.inn_cost
    @party.gold -= @scenario.inn_cost
    say("slept")
    grow_all              # first, so the rest fills the new maximum
    @party.members.each { |m| m.rest if m.alive? }
    save
  end

  # A night in the stable: free, but only power (MP) comes back.
  def stay_stable
    say("stable_slept")
    grow_all
    @party.members.each { |m| m.mp = m.max_mp if m.alive? }
    save
  end

  def open_shop
    @shop = DtShop.new(self) if @town
  end

  # Buy one of a tool into the bag.
  def buy_tool(id)
    item = @scenario.item(id)
    return if @party.gold < item["price"] || @party.bag_full?(id)
    @party.gold -= item["price"]
    @party.add_item(id)
    line("bought", item["name"], @party.count(id))
    save
  end

  # Buy a weapon or armour for member, who puts it on at once; what it
  # wore before is taken back for half its price.
  def buy_gear(member, id)
    item = @scenario.item(id)
    return if @party.gold < item["price"] || !member.can_equip?(item)
    @party.gold -= item["price"]
    old = member.equip(id, item)
    line("equipped", member.name, item["name"])
    if old
      back = @scenario.item(old)
      @party.gold += back["price"] / 2
      line("traded", back["name"], back["price"] / 2)
    end
    save
  end

  def raise_cost(member)
    @scenario.temple_cost * member.level
  end

  def raise_member(member)
    cost = raise_cost(member)
    return if member.alive? || @party.gold < cost
    @party.gold -= cost
    member.rest
    line("raised", member.name)
    save
  end

  def flag?(name)
    @flags[name] == true
  end

  # Clearing a name clears its count too.
  def set_flag(name, on)
    if on
      @flags[name] = true
    else
      @flags.delete(name)
      @counts.delete(name)
    end
  end

  def count(name)
    @counts[name] || 0
  end

  def add_count(name, by)
    @counts[name] = count(name) + by
  end

  # A scene of the floor's, or of the scenario's common ones; nil if none.
  def scene(name)
    (@floor && @floor.scene(name)) || @scenario.scene(name)
  end

  def go_floor(n, x, y, dir)
    load_floor(n) if n != @floor_no
    @party.place(x, y, dir)
    arrive
    say_text(@floor.intro) if @floor.intro
  end

  def warp(x, y, dir)
    @party.place(x, y, dir || @party.dir)
    arrive
  end

  def spin
    @party.turn(1 + rand(3))
  end

  def step_back
    @party.place(@from_x, @from_y, @party.dir) if @from_x
  end

  # Open a side of this floor, and remember it for later visits.
  def open_side(x, y, dir)
    @floor.set_side(x, y, dir, DtFloor::OPEN)
    list = (@opened[@floor_no] ||= [])
    list << x << y << dir
  end

  # spec: [[monster id, fewest, most], ...]. An event's battle holds the
  # event until it ends.
  def start_battle(spec, can_run, from_event)
    @camp = nil
    @event_battle = from_event
    @battle = DtBattle.new(self, spec, can_run)
  end

  private

  # Every living member with exp enough goes up, a level at a time; one
  # line each (and one for each spell learnt), so they fit the messages.
  def grow_all
    @party.members.each do |m|
      next unless m.alive?
      level = m.level
      hp = m.max_hp
      learnt = []
      while (need = @scenario.exp_to_grow(m.level)) && m.exp >= need
        learnt.concat(m.grow)
      end
      next if m.level == level
      line("level_up", m.name, m.level, m.max_hp - hp)
      learnt.each { |id| line("learned", m.name, @scenario.spell(id)["name"]) }
    end
  end

  def save
    @store.write(save_data) if @store
  end

  # The journey as plain data. An automap is a string of "0" and "1".
  def save_data
    seen = {}
    @seen.each do |n, cells|
      s = ""
      cells.each { |c| s << (c ? "1" : "0") }
      seen[n.to_s] = s
    end
    opened = {}
    @opened.each { |n, list| opened[n.to_s] = list }
    { "version" => 1, "gold" => @party.gold, "members" => @party.members.map { |m| m.to_save },
      "bag" => @party.bag, "flags" => @flags, "counts" => @counts, "seen" => seen,
      "opened" => opened }
  end

  def restore(data)
    @party.gold = data["gold"]
    @party.restore_bag(data["bag"])
    saved = data["members"]
    @party.members.each_with_index do |m, i|
      s = saved[i]
      next unless s
      m.restore(s)
      [s["weapon"], s["gear"]].each { |id| m.equip(id, @scenario.item(id)) if id }
    end
    @flags = data["flags"] || {}
    @counts = data["counts"] || {}
    (data["seen"] || {}).each do |n, s|
      cells = Array.new(s.length, false)
      i = 0
      while i < s.length
        cells[i] = s[i] == "1"
        i += 1
      end
      @seen[n.to_i] = cells
    end
    (data["opened"] || {}).each { |n, list| @opened[n.to_i] = list }
  end

  # A random battle, by the floor's "encounters".
  def encounter
    enc = @floor.encounters
    return unless enc && rand(100) < enc["rate"]
    table = enc["parties"]
    start_battle(table[rand(table.length)], true, false)
  end

  # Fleeing from the battle closes its menu; the camp closes itself.
  def after_menu
    @camp = nil if @camp && @camp.closed?
    if @shop && @shop.closed?
      @shop = nil
      @town.refresh
    end
    end_battle if @battle && @battle.over?
  end

  def end_battle
    b = @battle
    @battle = nil
    b.finish
    if b.state == DtBattle::LOST
      @over = true
      @runner.reset
      return
    end
    return unless @event_battle
    @event_battle = false
    if b.won?
      @runner.resume
    else
      @runner.reset
      step_back
    end
  end

  # The way dir from the party's cell is shut: its cell's bump event for
  # that side, if it has one.
  def bump(dir)
    id = @floor.event_id_at(@party.x, @party.y)
    side = id ? @floor.event(id).bump : nil
    if side == dir
      run_event(id)
    else
      say("bump")
    end
  end

  def run_event(id)
    @runner.start(@floor.event(id), once_key(id))
  end

  # The flag that marks a once: event of this floor done.
  def once_key(id)
    "#{@floor_no}:#{id}"
  end

  # Say so when the party steps into the dark, or where spells fail.
  def note_zone
    was = @zone
    @zone = 0
    @zone |= DtFloor::DARK if dark?
    @zone |= DtFloor::QUIET if quiet?
    say("dark") if (@zone & ~was & DtFloor::DARK) != 0
    say("quiet") if (@zone & ~was & DtFloor::QUIET) != 0
  end

  # Read floor n, keeping the automap of the one being left.
  def load_floor(n)
    @seen[@floor_no] = @floor.seen_cells if @floor
    @floor = nil          # let the old floor go before the new one is read
    GC.start              # its compiled events too, or they pile up (~8KB a load)
    @floor = @scenario.load_floor(n)
    @floor_no = n
    cells = @seen[n]
    @floor.restore_seen(cells) if cells
    list = @opened[n]
    if list
      i = 0
      while i < list.length
        @floor.set_side(list[i], list[i + 1], list[i + 2], DtFloor::OPEN)
        i += 3
      end
    end
  end

  def arrive
    @floor.mark_seen(@party.x, @party.y)
    note_zone
  end
end
