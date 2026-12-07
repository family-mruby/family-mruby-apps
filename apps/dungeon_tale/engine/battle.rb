# dungeon_tale engine: battles.
#
# A battle is a few groups of monsters (from monsters.json). Each round
# every member is given an order through a menu -- fight, a spell, guard,
# run, or an item from the bag -- then everyone acts, quickest first, one action per step() so
# the app can show them one by one.
#
# The menu (shared with DtCamp): labels, enabled?(i), choose(i), cancel,
# cancellable?, actor (the member being asked, or nil).

# One monster.
class DtFoe
  attr_reader :hp

  def initialize(kind)
    @kind = kind
    @hp = kind["hp"]
  end

  def name = @kind["name"]
  def power = @kind["power"]
  def defense = @kind["armor"]
  def speed = @kind["speed"]
  def hits = @kind["hits"] || 1
  def inflict = @kind["inflict"]   # [status, chance %] a hit may bring, or nil
  def guarding = false

  def alive?
    @hp > 0
  end

  def hurt(n)
    @hp -= n
    @hp = 0 if @hp < 0
  end
end

# Monsters of one kind, fought as one.
class DtFoeGroup
  attr_reader :kind, :foes

  def initialize(kind, count)
    @kind = kind
    @foes = Array.new(count) { DtFoe.new(kind) }
  end

  def name = @kind["name"]
  def sprite = @kind["sprite"]

  def living
    n = 0
    i = 0
    while i < @foes.length
      n += 1 if @foes[i].alive?
      i += 1
    end
    n
  end

  def first_alive
    i = 0
    while i < @foes.length
      return @foes[i] if @foes[i].alive?
      i += 1
    end
    nil
  end
end

class DtBattle
  CHOOSE = 0      # the menu is up
  PLAY = 1        # actions are being shown
  WON = 2
  LOST = 3
  FLED = 4

  ASK_COMMAND = 0
  ASK_SPELL = 1
  ASK_GROUP = 2
  ASK_ALLY = 3
  ASK_ITEM = 4

  # The command menu's slots.
  FIGHT = 0
  SPELL = 1
  GUARD = 2
  RUN = 3
  ITEM = 4
  COMMANDS = ["cmd_fight", "cmd_spell", "cmd_guard", "cmd_run", "cmd_item"]

  attr_reader :groups, :state, :labels

  # spec: [[monster id, fewest, most], ...]; can_run: false for a battle
  # that cannot be fled.
  def initialize(game, spec, can_run)
    @game = game
    @sc = game.scenario
    @members = game.party.members
    @can_run = can_run
    @groups = []
    spec.each do |g|
      n = g[1] + rand(g[2] - g[1] + 1)
      group = DtFoeGroup.new(@sc.monster(g[0]), n)
      @groups << group
      @game.line("encounter", group.name, n)
    end
    @orders = Array.new(@members.length)
    @queue = []
    @qi = 0
    begin_round
  end

  def playing? = @state == PLAY
  def over? = @state >= WON
  def won? = @state == WON
  def fled? = @state == FLED

  # The member being asked for an order.
  def actor
    @state == CHOOSE ? @actor : nil
  end

  # The members' state after the battle: sleepers wake; poison stays.
  def finish
    i = 0
    while i < @members.length
      m = @members[i]
      m.ward = 0
      m.guarding = false
      m.status = nil if m.status == "sleep"
      i += 1
    end
  end

  # ---- the menu ----

  def enabled?(i)
    @enabled[i]
  end

  def cancellable?
    @state == CHOOSE && (@ask != ASK_COMMAND || !prev_actor(@actor).nil?)
  end

  def choose(i)
    return unless @state == CHOOSE && i < @labels.length && @enabled[i]
    case @ask
    when ASK_COMMAND then command(i)
    when ASK_SPELL
      id = @members[@actor].spells[i]
      @pending = [:spell, id]
      case @sc.spell(id)["target"]
      when "enemy", "group" then ask(ASK_GROUP)
      when "ally" then ask(ASK_ALLY)
      else order(@pending)
      end
    when ASK_ITEM
      @pending = [:item, @game.party.items[i]]
      ask(ASK_ALLY)
    when ASK_GROUP then order(@pending + [@choices[i]])
    when ASK_ALLY then order(@pending + [i])
    end
  end

  def cancel
    return unless cancellable?
    if @ask == ASK_COMMAND
      @actor = prev_actor(@actor)
    end
    ask(ASK_COMMAND)
  end

  # ---- playing a round ----

  # Show the next action. When the round is over, the menu comes back.
  def step
    return unless @state == PLAY
    while @qi < @queue.length
      who = @queue[@qi]
      order = @queue[@qi + 1]
      @qi += 3
      next unless order ? who.can_act? : who.alive?   # fell asleep: no turn
      order ? member_acts(who, order) : foe_acts(who)
      check_end
      return
    end
    end_round
    check_end
    begin_round if @state == PLAY
  end

  private

  def command(i)
    case i
    when FIGHT
      @pending = [:fight]
      ask(ASK_GROUP)
    when SPELL then ask(ASK_SPELL)
    when GUARD then order([:guard])
    when RUN then run
    when ITEM then ask(ASK_ITEM)
    end
  end

  def ask(what)
    @ask = what
    @labels = []
    @enabled = []
    m = @members[@actor]
    case what
    when ASK_COMMAND
      COMMANDS.each { |key| @labels << @sc.text(key) }
      @enabled << @game.party.front?(@actor) << (!m.spells.empty? && !@game.quiet?) << true << @can_run <<
        !@game.party.items.empty?
    when ASK_ITEM
      @game.party.items.each do |id|
        @labels << "#{@sc.item(id)["name"]} #{@game.party.count(id)}"
        @enabled << true
      end
    when ASK_SPELL
      m.spells.each do |id|
        spell = @sc.spell(id)
        @labels << "#{spell["name"]} #{spell["mp"]}"
        @enabled << (m.mp >= spell["mp"])
      end
    when ASK_GROUP
      @choices = []
      @groups.each_with_index do |g, gi|
        n = g.living
        next if n == 0
        @labels << "#{g.name} #{n}"
        @enabled << true
        @choices << gi
      end
    when ASK_ALLY
      @members.each do |t|
        @labels << t.name
        @enabled << t.alive?
      end
    end
  end

  def order(o)
    @orders[@actor] = o
    nxt = next_actor(@actor)
    if nxt
      @actor = nxt
      ask(ASK_COMMAND)
    else
      play
    end
  end

  def begin_round
    i = 0
    while i < @members.length
      @orders[i] = nil
      @members[i].guarding = false
      i += 1
    end
    @actor = next_actor(-1)
    return play unless @actor            # all asleep: the monsters act
    @state = CHOOSE
    ask(ASK_COMMAND)
  end

  # After everyone has acted: poison bites, and sleepers may wake.
  def end_round
    i = 0
    while i < @members.length
      m = @members[i]
      i += 1
      if m.status == "poison" && m.alive?
        dmg = m.max_hp / 8
        hurt(m, dmg < 1 ? 1 : dmg, "poison_hurt")
      elsif m.status == "sleep" && rand(2) == 0
        m.status = nil
        @game.line("woke", m.name)
      end
    end
  end

  def next_actor(i)
    i += 1
    while i < @members.length
      return i if @members[i].can_act?
      i += 1
    end
    nil
  end

  def prev_actor(i)
    i -= 1
    while i >= 0
      return i if @members[i].can_act?
      i -= 1
    end
    nil
  end

  # Everyone acts this round, quickest first. The queue is flat:
  # who, order (nil for a monster), initiative.
  def play
    entries = []
    @members.each_with_index do |m, i|
      o = @orders[i]
      next unless o
      if o[0] == :guard
        m.guarding = true
      else
        entries << [m, o, initiative(m)]
      end
    end
    @groups.each do |g|
      g.foes.each { |f| entries << [f, nil, initiative(f)] if f.alive? }
    end
    entries = entries.sort { |a, b| b[2] <=> a[2] }
    @queue = []
    entries.each { |e| @queue << e[0] << e[1] << e[2] }
    @qi = 0
    @state = PLAY
  end

  def initiative(who)
    who.speed + rand(6)
  end

  def run
    chance = 50 + (average_speed(@members) - average_foe_speed) * 5
    if rand(100) < limit(chance, 10, 95)
      @game.line("run_ok")
      @state = FLED
    else
      @game.line("run_fail")
      @orders.each_index { |i| @orders[i] = nil }
      play
    end
  end

  def member_acts(m, o)
    case o[0]
    when :fight then attack(m, target(o[1]))
    when :item then @game.use_item(m, o[1], @members[o[2]])
    else cast(m, o[1], o[2])
    end
  end

  def cast(m, id, at)
    spell = @sc.spell(id)
    return @game.line("no_mp", m.name) if m.mp < spell["mp"]
    m.mp -= spell["mp"]
    @game.line("cast", m.name, spell["name"])
    case spell["kind"]
    when "harm"
      if spell["target"] == "group"
        g = @groups[at]
        g = @groups[target_group(at)] unless g.living > 0
        g.foes.each { |f| hurt(f, @game.roll(spell["power"])) if f.alive? }
      else
        hurt(target(at), @game.roll(spell["power"]))
      end
    when "heal" then @game.heal(at ? @members[at] : nil, spell)
    when "cure" then @game.cure(@members[at])
    when "ward"
      @members.each { |t| t.ward += spell["power"][0] if t.alive? }
      @game.line("ward_on")
    end
  end

  # A monster strikes "hits" times, each at a member of its choosing.
  def foe_acts(f)
    n = f.hits
    while n > 0 && @game.party.alive?
      attack(f, foe_target)
      n -= 1
    end
  end

  # Mostly someone in the front row, while anyone stands there.
  def foe_target
    front = []
    all = []
    @members.each_with_index do |m, i|
      next unless m.alive?
      all << m
      front << m if @game.party.front?(i)
    end
    pool = !front.empty? && rand(4) != 0 ? front : all
    pool[rand(pool.length)]
  end

  def attack(a, d)
    @game.line("attack", a.name)
    if rand(100) >= limit(70 + (a.speed - d.speed) * 3, 30, 95)
      return @game.line("miss", d.name)
    end
    dmg = a.power / 2 + rand(a.power / 2 + 1) - d.defense / 2
    dmg = (dmg + 1) / 2 if d.guarding
    hurt(d, dmg < 1 ? 1 : dmg)
    afflict(a.inflict, d) if a.is_a?(DtFoe) && a.inflict
  end

  # A monster's hit may bring a status (inflict: [status, chance %]).
  def afflict(inflict, d)
    return unless d.alive? && d.status.nil? && rand(100) < inflict[1]
    d.status = inflict[0]
    @game.line("st_" + inflict[0], d.name)
  end

  def hurt(d, dmg, key = "hit")
    d.hurt(dmg)
    @game.line(key, d.name, dmg)
    return if d.alive?
    @game.line(d.is_a?(DtFoe) ? "slain" : "fallen", d.name)
  end

  # The first living monster of group gi, or of the first group left.
  def target(gi)
    @groups[target_group(gi)].first_alive
  end

  def target_group(gi)
    return gi if gi && @groups[gi].living > 0
    i = 0
    i += 1 while @groups[i].living == 0
    i
  end

  def check_end
    if @groups.all? { |g| g.living == 0 }
      win
    elsif !@game.party.alive?
      @game.line("lost")
      @state = LOST
    end
  end

  def win
    exp = 0
    gold = 0
    @groups.each do |g|
      exp += g.kind["exp"] * g.foes.length
      gold += g.kind["gold"] * g.foes.length
    end
    living = @members.select { |m| m.alive? }
    share = exp / living.length
    living.each { |m| m.exp += share }
    @game.party.gold += gold
    @game.line("won")
    @game.line("reward", share, gold)
    @state = WON
  end

  def average_speed(list)
    sum = 0
    n = 0
    list.each do |m|
      next unless m.alive?
      sum += m.speed
      n += 1
    end
    n == 0 ? 0 : sum / n
  end

  def average_foe_speed
    sum = 0
    n = 0
    @groups.each do |g|
      g.foes.each do |f|
        next unless f.alive?
        sum += f.speed
        n += 1
      end
    end
    n == 0 ? 0 : sum / n
  end

  def limit(v, lo, hi)
    v < lo ? lo : (v > hi ? hi : v)
  end
end
