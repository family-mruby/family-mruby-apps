# rpg_demo engine: battles, seen from the front.
#
# RdBattle#run plays one battle from start to end inside an event's fiber
# (RdEventRunner): it asks each member for a command through the choice box,
# then everyone acts, quickest first, each action told in the message box.
# What the screen shows (the monsters, the party's strengths) is RdStage's.
#
# A round: each member able to fight chooses たたかう (and which monster),
# どうぐ (a tool from the bag, and for whom) or にげる. にげる is tried at once: on success the battle ends; on failure
# only the monsters act that round. A boss cannot be fled.

# One monster in a battle.
class RdFoe
  attr_reader :kind, :hp
  attr_accessor :label           # its name, with A, B, .. if there are more of its kind

  def initialize(kind)
    @kind = kind
    @hp = kind["hp"]
    @label = kind["name"]
  end

  def name = @kind["name"]
  def power = @kind["power"]
  def armor = @kind["armor"]
  def speed = @kind["speed"]
  def alive? = @hp > 0

  def hurt(n)
    @hp -= n
    @hp = 0 if @hp < 0
  end
end

class RdBattle
  WON = 0
  FLED = 1
  LOST = 2
  CHAR_MS = 15                   # battle text types faster than talk
  COMMANDS = ["たたかう", "どうぐ", "にげる"]
  FIGHT = 0
  TOOL = 1
  RUN = 2
  TOOLS_SHOWN = 4                # the choice box's room
  BACK = -1                      # what cancel answers in a choice
  LETTERS = ["A", "B", "C", "D"]
  STATS = ["HP", "MP", "ちから", "まもり", "はやさ"]

  attr_reader :foes

  # io: the RdEventRunner (say, pause, choose, clear); stage: an RdStage (or
  # anything with its methods); kinds: the monsters' monsters.json entries.
  # items: RdItems.
  def initialize(game, io, stage, kinds, boss, items)
    @game = game
    @items = items
    @io = io
    @stage = stage
    @members = game.party
    @boss = boss
    @foes = []
    i = 0
    while i < kinds.size
      @foes << RdFoe.new(kinds[i])
      i += 1
    end
    name_foes
  end

  # Fight it out: WON, FLED or LOST.
  def run
    @io.char_ms = CHAR_MS
    @stage.open(@foes, @members)
    @io.pause(@foes.size == 1 ? "#{@foes[0].label}が あらわれた！" : "まものの むれが あらわれた！")
    while true
      orders = ask_orders
      if orders.nil?             # にげる
        return FLED if try_run
        orders = []
      end
      result = play(orders)
      return finish(result) if result
    end
  end

  private

  # A, B, .. after the names of kinds met more than once.
  def name_foes
    i = 0
    while i < @foes.size
      f = @foes[i]
      same = @foes.select { |o| o.kind.equal?(f.kind) }
      f.label = f.name + LETTERS[same.index(f)] if same.size > 1
      i += 1
    end
  end

  # Each member able to fight is asked in turn; cancel goes back one.
  # Returns [[member, foe or [tool, member]], ...], or nil when にげる was chosen.
  def ask_orders
    orders = Array.new(@members.size)
    i = next_member(-1)
    while i
      m = @members[i]
      @io.clear
      c = @io.choose("#{m.name}は どうする？", COMMANDS, BACK)
      if c == BACK
        back = prev_member(i)
        i = back if back
      elsif c == RUN
        return nil
      else
        o = c == TOOL ? ask_tool : ask_target
        if o
          orders[i] = o
          i = next_member(i)
        end
      end
    end
    list = []
    i = 0
    while i < @members.size
      list << [@members[i], orders[i]] if orders[i]
      i += 1
    end
    list
  end

  # The monster to strike, or nil if the player went back.
  def ask_target
    living = @foes.select { |f| f.alive? }
    return living[0] if living.size == 1
    labels = living.map { |f| f.label }
    c = @io.choose("どれを ねらう？", labels, BACK)
    c == BACK ? nil : living[c]
  end

  # [tool, member] to use it on, or nil if there is none or the player
  # went back.
  def ask_tool
    tools = []
    i = 0
    while i < @game.bag.size && tools.size < TOOLS_SHOWN
      tools << @game.bag[i][0] if @items.tool?(@game.bag[i][0])
      i += 1
    end
    if tools.empty?
      @io.pause("つかえる どうぐを もっていない！")
      return nil
    end
    t = @io.choose("どれを つかう？", tools, BACK)
    return nil if t == BACK
    names = @members.map { |m| m.name }
    w = @io.choose("だれに つかう？", names, BACK)
    w == BACK ? nil : [tools[t], @members[w]]
  end

  def next_member(i)
    i += 1
    while i < @members.size
      return i if @members[i].alive?
      i += 1
    end
    nil
  end

  def prev_member(i)
    i -= 1
    while i >= 0
      return i if @members[i].alive?
      i -= 1
    end
    nil
  end

  # True if the party got away.
  def try_run
    @io.clear
    lead = @members[next_member(-1)]
    @io.pause("#{lead.name}たちは にげだした！")
    if @boss
      @io.pause("しかし この あいてからは にげられない！")
      return false
    end
    chance = 50 + (average_speed(@members) - average_speed(@foes)) * 4
    return true if rand(100) < chance.clamp(15, 90)
    @io.pause("しかし にげきれなかった！")
    false
  end

  # One round: everyone acts, quickest first. WON or LOST when it is over,
  # else nil.
  def play(orders)
    queue = []
    i = 0
    while i < orders.size
      queue << [orders[i][0], orders[i][1], initiative(orders[i][0])]
      i += 1
    end
    i = 0
    while i < @foes.size
      queue << [@foes[i], nil, initiative(@foes[i])] if @foes[i].alive?
      i += 1
    end
    queue = queue.sort_by { |e| -e[2] }
    i = 0
    while i < queue.size
      who = queue[i][0]
      if who.alive?
        @io.clear
        o = queue[i][1]
        if o.is_a?(Array)
          use_tool(who, o[0], o[1])
        elsif who.is_a?(RdMember)
          strike(who, aim(o))
        else
          bite(who, foe_target)
        end
        return WON unless @foes.any? { |f| f.alive? }
        return LOST unless @game.alive?
      end
      i += 1
    end
    nil
  end

  def initiative(who) = who.speed + rand(who.speed / 2 + 4)

  # The foe chosen, or the first one standing if it fell already.
  def aim(foe)
    foe.alive? ? foe : @foes.find { |f| f.alive? }
  end

  # A member strikes a monster.
  def strike(m, foe)
    @io.pause("#{m.name}の こうげき！")
    unless hits?(m, foe)
      @io.pause("ミス！ #{foe.label}は ひらりと かわした！")
      return
    end
    n = damage(m.power, foe.armor)
    if n == 0
      @io.pause("#{foe.label}に ダメージを あたえられない！")
      return
    end
    @stage.foe_hit(@foes.index(foe))
    foe.hurt(n)
    @io.pause("#{foe.label}に #{n}の ダメージ！")
    return if foe.alive?
    @stage.foe_gone(@foes.index(foe))
    @io.pause("#{foe.label}を たおした！")
  end

  def use_tool(m, tool, to)
    @io.pause("#{m.name}は #{tool}を つかった！")
    unless @game.take(tool)
      @io.pause("しかし #{tool}は もう なかった！")
      return
    end
    unless to.alive?
      @io.pause("しかし #{to.name}は たおれている！")
      return
    end
    n = to.heal(@items[tool]["heal"])
    @stage.show_party
    @io.pause("#{to.name}の HPが #{n} かいふくした！")
  end

  # A monster strikes a member.
  def bite(foe, m)
    @io.pause("#{foe.label}の こうげき！")
    unless hits?(foe, m)
      @io.pause("#{m.name}は ひらりと みを かわした！")
      return
    end
    n = damage(foe.power, m.armor)
    if n == 0
      @io.pause("#{m.name}は ダメージを うけなかった！")
      return
    end
    m.hurt(n)
    @stage.party_hit
    @io.pause("#{m.name}は #{n}の ダメージを うけた！")
    @io.pause("#{m.name}は たおれた！") unless m.alive?
  end

  def hits?(a, d) = rand(100) < (88 + (a.speed - d.speed) * 2).clamp(60, 98)

  # About power - armor / 2, halved and a little uneven; a weak blow does 0 or 1.
  def damage(power, armor)
    base = power - armor / 2
    return rand(2) if base < 2
    base / 2 + rand(base / 4 + 1)
  end

  # Mostly the ones in front: the leader is struck four times as often as
  # the last.
  def foe_target
    total = 0
    i = 0
    while i < @members.size
      total += @members.size - i if @members[i].alive?
      i += 1
    end
    r = rand(total)
    i = 0
    while i < @members.size
      if @members[i].alive?
        r -= @members.size - i
        return @members[i] if r < 0
      end
      i += 1
    end
    @members[0]
  end

  def finish(result)
    if result == WON
      win
    else
      @io.clear
      @io.say("#{@members[0].name}たちは ぜんめつしてしまった……")
    end
    result
  end

  # Experience is shared among those standing; the gold goes to the purse.
  def win
    exp = 0
    gold = 0
    i = 0
    while i < @foes.size
      exp += @foes[i].kind["exp"]
      gold += @foes[i].kind["gold"]
      i += 1
    end
    living = @members.select { |m| m.alive? }
    share = (exp + living.size - 1) / living.size
    @game.gold += gold
    lines = ["まものたちを やっつけた！", "それぞれ #{share}ポイントの けいけんちを えた！",
             "#{gold}ゴールドを てにいれた！"]
    i = 0
    while i < living.size
      m = living[i]
      m.exp += share
      while (gains = m.level_up)
        lines << "#{m.name}は レベル#{m.level}に あがった！"
        lines << gains_text(gains)
      end
      i += 1
    end
    @io.clear
    i = 0
    while i < lines.size - 1
      @io.pause(lines[i])
      @stage.show_party if lines[i].include?("レベル")
      i += 1
    end
    @io.say(lines[-1])
  end

  def gains_text(gains)
    parts = []
    i = 0
    while i < gains.size
      parts << "#{STATS[i]}+#{gains[i]}" if gains[i] > 0
      i += 1
    end
    parts.join(" ")
  end

  def average_speed(list)
    sum = 0
    n = 0
    i = 0
    while i < list.size
      if list[i].alive?
        sum += list[i].speed
        n += 1
      end
      i += 1
    end
    n == 0 ? 0 : sum / n
  end
end
