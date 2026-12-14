# rpg_demo engine: RdMenu, the menu while walking (Esc): つよさ, どうぐ,
# そうび, じゅもん (the spells for walking: healing, curing, and the two
# that take the party elsewhere, which close the menu) and セーブ.
#
# Like an event, it runs in the event fiber from the top down: each list is
# picked from through io.pick (RdEventRunner), cancel goes back a list.
# Messages use the message window below the panes.
class RdMenu
  COMMANDS = ["つよさ", "どうぐ", "そうび", "じゅもん", "セーブ"]
  STRENGTH = 0
  BAG = 1
  WEAR = 2
  SPELLS = 3
  SAVE = 4
  LEFT = 8                       # the command list
  TOP = 8
  CMD_W = 92
  SIDE = LEFT + CMD_W + 4        # what a command opens, beside it
  NAME_W = 84
  BAG_W = 200
  RIGHT = SIDE + NAME_W + 4      # beside the member list
  RIGHT_W = 426 - 8 - RIGHT

  def initialize(io, game, items, world)
    @io = io
    @panes = io.panes
    @game = game
    @items = items
    @world = world
    @party = game.party
  end

  def run
    cmd = @panes.list(LEFT, TOP, CMD_W, COMMANDS)
    @gold = @panes.text(LEFT, cmd.bottom + 4, CMD_W, [gold_line])
    while true
      c = @io.pick(cmd)
      case c
      when STRENGTH then strength
      when BAG then bag
      when WEAR then wear
      when SPELLS then break if spells   # the party went elsewhere
      when SAVE then save
      else break
      end
      @gold.lines = [gold_line]
    end
  end

  private

  def gold_line = ["G", @game.gold]

  def names
    list = []
    i = 0
    while i < @party.size
      list << @party[i].name
      i += 1
    end
    list
  end

  # Pick a member from a list at x: its index, or -1.
  def pick_member(list) = @io.pick(list)

  def say(text)
    @io.say(text)
    @io.hush
  end

  # ---- つよさ ----

  def strength
    who = @panes.list(SIDE, TOP, NAME_W, names)
    while (i = pick_member(who)) >= 0
      box = @panes.text(RIGHT, TOP, RIGHT_W, stats(@party[i]))
      @io.wait_key
      @panes.remove(box)
    end
    @panes.remove(who)
  end

  def stats(m)
    nxt = m.next_exp
    lines = [[m.name, "Lv #{m.level}"],
             ["HP", "#{m.hp}/#{m.max_hp}"], ["MP", "#{m.mp}/#{m.max_mp}"],
             ["こうげき", m.power], ["しゅび", m.armor], ["すばやさ", m.speed],
             ["つぎのレベルまで", nxt ? nxt - m.exp : "-"],
             ["じょうたい", !m.alive? ? "しに" : m.poisoned? ? "どく" : "ふつう"]]
    i = 0
    while i < RdItems::SLOTS.size
      lines << [RdItems::SLOT_NAMES[i], m.equip[i] || "-"]
      i += 1
    end
    lines
  end

  # ---- どうぐ ----

  def bag
    if @game.bag.empty?
      say "どうぐを なにも もっていない。"
      return
    end
    while true
      list = @panes.list(SIDE, TOP, BAG_W, bag_labels)
      i = @io.pick(list)
      if i < 0
        @panes.remove(list)
        return
      end
      item = @game.bag[i][0]
      what = @panes.list(SIDE + BAG_W + 4, TOP, 92, ["つかう", "すてる"])
      a = @io.pick(what)
      @panes.remove(what)
      if a == 0
        use(item)
      elsif a == 1
        drop(item)
      end
      @panes.remove(list)
      return if @game.bag.empty?
    end
  end

  def bag_labels
    labels = []
    i = 0
    while i < @game.bag.size
      e = @game.bag[i]
      labels << [e[0], e[1]]
      i += 1
    end
    labels
  end

  def use(item)
    unless @items.tool?(item)
      say(@items.slot(item) ? "そうびは 「そうび」で えらぼう。" : "いまは つかえない。")
      return
    end
    who = @panes.list(SIDE + BAG_W + 4, TOP, NAME_W, names)
    t = @io.pick(who)
    @panes.remove(who)
    return if t < 0
    m = @party[t]
    unless m.alive?
      say "#{m.name}は たおれている。\nきょうかいで いきかえらせよう。"
      return
    end
    @game.take(item)
    if @items[item]["cure"]
      say(m.cure ? "#{item}を つかった。\n#{m.name}の どくが きえた！" : "#{item}を つかった。\nしかし なにも おこらなかった。")
    else
      n = m.heal(@items[item]["heal"])
      say "#{item}を つかった。\n#{m.name}の HPが #{n} かいふくした！"
    end
  end

  def drop(item)
    if @items.key?(item)
      say "それを すてるなんて とんでもない！"
    elsif @io.choose("#{item}を すてますか？", ["はい", "いいえ"], 1) == 0
      @game.take(item)
      say "#{item}を すてた。"
    else
      @io.hush
    end
  end

  # ---- そうび ----

  def wear
    who = @panes.list(SIDE, TOP, NAME_W, names)
    while (i = pick_member(who)) >= 0
      wear_member(@party[i])
    end
    @panes.remove(who)
  end

  def wear_member(m)
    slots = @panes.list(RIGHT, TOP, RIGHT_W, slot_labels(m))
    sums = @panes.text(RIGHT, slots.bottom + 4, RIGHT_W, sum_lines(m))
    while (s = @io.pick(slots)) >= 0
      choices = []
      labels = []
      i = 0
      while i < @game.bag.size
        name = @game.bag[i][0]
        if @items.slot(name) == s && @items.wears?(name, m.id)
          choices << name
          labels << [name, "+#{@items.bonus(name)}"]
        end
        i += 1
      end
      if m.equip[s]
        choices << nil
        labels << "はずす"
      end
      if choices.empty?
        say "#{m.name}が そうびできる #{RdItems::SLOT_NAMES[s]}が ない。"
        next
      end
      list = @panes.list(RIGHT, sums.bottom + 4, RIGHT_W, labels, nil, rows: 3)
      c = @io.pick(list)
      @panes.remove(list)
      next if c < 0
      if choices[c]
        @game.take(choices[c])
        old = m.wear(choices[c])
      else
        old = m.take_off(s)
      end
      @game.give(old) if old
      @panes.remove(slots)
      @panes.remove(sums)
      slots = @panes.list(RIGHT, TOP, RIGHT_W, slot_labels(m))
      slots.move(s)
      sums = @panes.text(RIGHT, slots.bottom + 4, RIGHT_W, sum_lines(m))
    end
    @panes.remove(slots)
    @panes.remove(sums)
  end

  def slot_labels(m)
    labels = []
    i = 0
    while i < RdItems::SLOTS.size
      labels << [RdItems::SLOT_NAMES[i], m.equip[i] || "-"]
      i += 1
    end
    labels
  end

  def sum_lines(m) = [["こうげき", m.power], ["しゅび", m.armor]]

  # ---- じゅもん ----

  # True if a spell took the party elsewhere (the menu closes).
  def spells
    able = @party.map { |m| m.alive? && m.spells? }
    who = @panes.list(SIDE, TOP, NAME_W, names, able)
    moved = false
    while !moved && (i = @io.pick(who)) >= 0
      moved = spell_list(@party[i])
    end
    @panes.remove(who)
    moved
  end

  # A caster's spells (those for walking are bright) and its MP.
  def spell_list(m)
    list = m.spells
    labels = list.map { |s| [s["name"], s["mp"]] }
    box = @panes.list(RIGHT, TOP, RIGHT_W, labels, list.map { |s| RdSpells.field?(s) })
    mp = @panes.text(RIGHT, box.bottom + 4, RIGHT_W, [mp_line(m)])
    moved = false
    while !moved && (k = @io.pick(box)) >= 0
      moved = cast(m, list[k], mp.bottom + 4)
      mp.lines = [mp_line(m)]
    end
    @panes.remove(box)
    @panes.remove(mp)
    moved
  end

  def mp_line(m) = ["MP", "#{m.mp}/#{m.max_mp}"]

  # Cast s outside a battle; y: where a list of whom to cast it on goes.
  # True if the party went elsewhere.
  def cast(m, s, y)
    if m.mp < s["mp"]
      say "MPが たりない。"
      return false
    end
    kind = s["kind"]
    if kind == "exit" || kind == "home"
      if (kind == "exit") != @world.dungeon?
        say "ここでは つかえない。"
        return false
      end
      m.mp -= s["mp"]
      say "#{m.name}は #{s["name"]}を となえた！"
      @panes.close
      kind == "exit" ? @world.leave_dungeon : @world.return_home
      return true
    end
    if s["all"]                  # heal everyone standing
      m.mp -= s["mp"]
      @party.each { |t| t.heal(RdSpells.roll(s)) if t.alive? }
      say "#{m.name}は #{s["name"]}を となえた！\nみんなの HPが かいふくした！"
      return false
    end
    who = @panes.list(RIGHT, y, NAME_W, names)
    t = @io.pick(who)
    @panes.remove(who)
    return false if t < 0
    t = @party[t]
    unless t.alive?
      say "#{t.name}は たおれている。\nきょうかいで いきかえらせよう。"
      return false
    end
    m.mp -= s["mp"]
    if kind == "cure"
      say(t.cure ? "#{m.name}は #{s["name"]}を となえた！\n#{t.name}の どくが きえた！" :
                   "#{m.name}は #{s["name"]}を となえた！\nしかし なにも おこらなかった。")
    else
      say "#{m.name}は #{s["name"]}を となえた！\n#{t.name}の HPが #{t.heal(RdSpells.roll(s))} かいふくした！"
    end
    false
  end

  # ---- セーブ ----

  def save
    if @io.choose("ぼうけんの きろくを のこしますか？", ["はい", "いいえ"], 1) == 0
      @world.save_game
      say "きろくしました。"
    else
      @io.hush
    end
  end
end
