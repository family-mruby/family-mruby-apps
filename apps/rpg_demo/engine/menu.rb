# rpg_demo engine: RdMenu, the menu while walking (Esc): つよさ, どうぐ,
# そうび, じゅもん (from step 5) and セーブ.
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
    cmd = @panes.list(LEFT, TOP, CMD_W, COMMANDS, [true, true, true, false, true])
    @gold = @panes.text(LEFT, cmd.bottom + 4, CMD_W, [gold_line])
    while true
      c = @io.pick(cmd)
      case c
      when STRENGTH then strength
      when BAG then bag
      when WEAR then wear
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
             ["つぎのレベルまで", nxt ? nxt - m.exp : "-"]]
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
    n = m.heal(@items[item]["heal"])
    say "#{item}を つかった。\n#{m.name}の HPが #{n} かいふくした！"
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
