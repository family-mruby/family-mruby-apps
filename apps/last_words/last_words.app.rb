# Last Words -- a roguelike you watch.
#
# An adventurer walks down a cave on their own. When they fall, you choose
# their last words from three; the words become a family rule (at most
# three are kept), and the next generation walks by them.
#
# Nature and nurture: each adventurer also carries four genes (strength,
# vitality, caution, curiosity; 1 to 5), passed on with an occasional
# mutation. The genes set how they act; caution also decides whether they
# heed the family rules at all. A rule kept for three generations without
# anyone defying it goes into the blood: it becomes an instinct (or, for
# the strength and vitality rules, a gene point), and its slot is free
# again. Gold carried home goes to the family purse and buys potions.
#
# The game rules live in LwGame (no drawing, no sound: it can be tried on a
# PC). LastWordsApp draws the 17x11 map of 8x8 pixel tiles shown at 2x,
# redrawing only the cells whose tile changed, and plays a small step
# sequencer on the APU: melody on pulse 2, bass on the triangle, effects
# on pulse 1 and the noise channel.

class LwGame
  W = 17
  H = 11
  VIEW = 2                       # how far the adventurer sees (Chebyshev)
  DI = [1, -1, 17, -17]          # neighbour offsets in the flat map
  DX = [1, -1, 0, 0]
  DY = [0, 0, 1, -1]

  # map cells
  WALL = 0
  FLOOR = 1
  STAIRS = 2
  # items
  POTION = 1
  GOLD = 2

  # a kind of monster: from which depth it comes, how it moves
  Kind = Data.define(:name, :hp, :atk, :depth, :moves)
  WALKS = 0
  FLUTTERS = 1                   # half its moves are random
  SLOW = 2                       # moves every other turn
  MONS = [
    Kind.new("ネズミ", 3, 1, 1, WALKS),
    Kind.new("コウモリ", 2, 1, 1, FLUTTERS),
    Kind.new("スライム", 6, 1, 2, SLOW),
    Kind.new("ゴブリン", 6, 2, 3, WALKS),
    Kind.new("ガイコツ", 9, 2, 4, WALKS),
    Kind.new("オーガ", 15, 4, 6, SLOW)
  ]
  BAT = 1
  SLIME = 2
  GOBLIN = 3
  OGRE = 5

  # a monster on the floor (deeper ones are harder); lost: turns it has
  # lost sight of the adventurer. Two never share a cell, so == (which
  # compares the values) tells them apart.
  Mon = Struct.new(:kind, :x, :y, :hp, :atk, :lost)

  # genes
  STR = 0
  VIT = 1
  CAU = 2
  CUR = 3
  GENES = ["腕力", "体力", "慎重さ", "好奇心"]
  GENE_MAX = 5

  # a rule a family can keep: the rule, the dying words that leave it,
  # what it does, one letter for the panel
  Will = Data.define(:rule, :words, :effect, :mark)
  STRONG = 0
  TOUGH = 1
  STOCK = 2
  DRINK = 3
  FLEE = 4
  REST = 5
  WAIT = 6
  GREEDY = 7
  WILLS = [
    Will.new("腕を鍛えよ", "もっと 強ければ…", "攻撃+1 (血になれば腕力+1)", "腕"),
    Will.new("身体を厚くせよ", "この身が 頑丈なら…", "最大HP+4 (血になれば体力+1)", "体"),
    Will.new("薬を携えて出よ", "薬が…足りない…", "薬を1つ多く持って出る", "携"),
    Will.new("薬を惜しむな", "薬を…惜しむな…", "HPが半分で薬を飲む", "薬"),
    Will.new("弱ったら退け", "退く 勇気を…", "HPが4割で退く (敵が見失う)", "退"),
    Will.new("静かな所で休め", "少し 休めば…", "敵がいなければ休んで回復", "休"),
    Will.new("先手を取れ", "先に 斬って いれば…", "敵を待ち受けて先に斬る", "先"),
    Will.new("宝を見逃すな", "あの 宝さえ あれば…", "宝を全部拾ってから降りる", "宝")
  ]
  CREED_MAX = 3
  INSTINCT_MAX = 4               # the blood holds this many; the oldest fades
  ENGRAVE_AGE = 3                # lives a rule is kept before it is blood
  POTION_PRICE = 40

  attr_reader :map, :seen, :item, :mons, :hx, :hy, :hp, :maxhp, :atk,
              :potions, :gold, :lvl, :depth, :dead, :killer, :purse,
              :genes, :instinct, :creed, :creed_age, :creed_clean,
              :disobeyed, :used, :heeded

  # fam: the family as saved (see to_data); {} for a new family
  def initialize(fam)
    n = W * H
    @genes = fam["genes"] || [3, 3, 3, 3]
    @inst_list = fam["instinct"] || []   # oldest first
    @instinct = Array.new(WILLS.size) { |w| @inst_list.include?(w) }
    @creed = fam["creed"] || []
    age = fam["age"] || []
    clean = fam["clean"] || []
    @creed_age = Array.new(@creed.size) { |i| age[i] || 0 }
    @creed_clean = Array.new(@creed.size) { |i| clean[i] != false }
    @purse = fam["purse"] || 0
    @dist = Array.new(n, -1)
    @prev = Array.new(n, 0)
    @queue = Array.new(n, 0)
    @events = []
    new_life
  end

  def to_data
    { "genes" => @genes, "instinct" => @inst_list, "creed" => @creed,
      "age" => @creed_age, "clean" => @creed_clean, "purse" => @purse }
  end

  def has?(w)
    @instinct[w] || @creed.include?(w)
  end

  # the instincts, oldest first
  def instincts
    @inst_list
  end

  # a rule that applies right now: true when it is followed. The first
  # time in a life one is defied, that is told (and the rule will not go
  # into the blood).
  def heed(w)
    return false unless has?(w)
    if @instinct[w] || @obey[w]
      @used = w
      return true
    end
    unless @disobeyed[w]
      @disobeyed[w] = true
      ev(:defy, "〔背いた〕家訓「#{WILLS[w].rule}」")
    end
    false
  end

  # ---- a new adventurer ---------------------------------------------------

  def new_life
    g = @genes
    @atk = (g[STR] + 2) / 2 + (has?(STRONG) ? 1 : 0)
    @maxhp = 8 + g[VIT] * 2 + (has?(TOUGH) ? 4 : 0)
    @hp = @maxhp
    @potions = has?(STOCK) ? 2 : 1
    while @purse >= POTION_PRICE && @potions < 4
      @purse -= POTION_PRICE
      @potions += 1
    end
    # whether this one will heed each rule: caution makes a dutiful child
    # (the rules before DRINK only add to the start, so all heed them)
    @obey = Array.new(WILLS.size) { |w| w < DRINK || rand(100) < 40 + g[CAU] * 12 }
    @disobeyed = Array.new(WILLS.size, false)
    @heeded = 0
    @used = nil
    @resting = false
    @fleeing = false
    @gold = 0
    @lvl = 1
    @xp = 0
    @depth = 1
    @turn = 0
    @waited = 0
    @dead = false
    @killer = ""
    new_floor
  end

  def new_floor
    n = W * H
    @map = Array.new(n, WALL)
    @seen = Array.new(n, false)
    @item = Array.new(n, 0)
    @mons = []
    @retreats = 2                  # backing off works this many times a floor
    @hx = -1
    @hy = -1
    carve
    c = random_floor
    @hx = c % W
    @hy = c / W
    bfs(@hx, @hy, false)
    @map[@queue[@qlen - 1]] = STAIRS   # the farthest cell
    put_items(POTION, rand(2) + (has?(GREEDY) ? 1 : 0))
    put_items(GOLD, 2 + rand(3))
    [2 + @depth, 8].min.times { put_monster }
    reveal
  end

  # a cave: a walk that mostly keeps going the way it went
  def carve
    x = W / 2
    y = H / 2
    count = 0
    target = 68 + rand(16)
    d = 0
    guard = 0
    while count < target && guard < 5000
      i = y * W + x
      if @map[i] == WALL
        @map[i] = FLOOR
        count += 1
      end
      d = rand(4) if rand(3) == 0
      nx = x + DX[d]
      ny = y + DY[d]
      if nx >= 1 && nx < W - 1 && ny >= 1 && ny < H - 1
        x = nx
        y = ny
      else
        d = rand(4)
      end
      guard += 1
    end
  end

  def random_floor
    n = W * H
    while true
      c = rand(n)
      next unless @map[c] == FLOOR && @item[c] == 0
      next if c == @hy * W + @hx
      return c if mon_at(c) == nil
    end
  end

  def put_items(kind, k)
    k.times { @item[random_floor] = kind }
  end

  def put_monster
    choices = (0...MONS.size).select { |t| MONS[t].depth <= @depth }
    # the newer kinds of the depth come more often
    t = choices[rand(choices.size)]
    t = [t, choices[rand(choices.size)]].max
    c = 0
    30.times do
      c = random_floor
      break if (c % W - @hx).abs + (c / W - @hy).abs >= 4
    end
    k = MONS[t]
    @mons << Mon.new(t, c % W, c / W, k.hp + @depth, k.atk + @depth / 3, 0)
  end

  # ---- looking around -----------------------------------------------------
  # (what runs every step uses while: a block costs memory and time here)

  def reveal
    y = @hy - VIEW
    while y <= @hy + VIEW
      x = @hx - VIEW
      while x <= @hx + VIEW
        @seen[y * W + x] = true if x >= 0 && x < W && y >= 0 && y < H
        x += 1
      end
      y += 1
    end
  end

  def visible?(x, y)
    (x - @hx).abs <= VIEW && (y - @hy).abs <= VIEW
  end

  # steps from the adventurer to m, walls aside
  def dist(m)
    (m.x - @hx).abs + (m.y - @hy).abs
  end

  def mon_at(c)
    x = c % W
    y = c / W
    i = 0
    while i < @mons.size
      m = @mons[i]
      return m if m.x == x && m.y == y
      i += 1
    end
    nil
  end

  # breadth-first from (sx, sy) over open cells (only seen ones when
  # known_only); @queue[0...@qlen] holds them nearest first
  def bfs(sx, sy, known_only)
    @dist.fill(-1)
    s = sy * W + sx
    @dist[s] = 0
    @queue[0] = s
    head = 0
    tail = 1
    while head < tail
      c = @queue[head]
      head += 1
      d = 0
      while d < 4
        nb = c + DI[d]
        if @dist[nb] < 0 && @map[nb] != WALL && (!known_only || @seen[nb])
          @dist[nb] = @dist[c] + 1
          @prev[nb] = c
          @queue[tail] = nb
          tail += 1
        end
        d += 1
      end
    end
    @qlen = tail
  end

  # after bfs from the adventurer: the nearest cell of a kind, or nil
  def find(kind, limit)
    i = 1
    while i < @qlen
      c = @queue[i]
      return nil if @dist[c] > limit
      return c if goal?(kind, c)
      i += 1
    end
    nil
  end

  # after bfs: the cell next to the adventurer on the way to c
  def first_step(c)
    start = @hy * W + @hx
    c = @prev[c] while @prev[c] != start
    c
  end

  def go_to(kind, limit)
    c = find(kind, limit)
    return false unless c
    c = first_step(c)
    step_to(c % W, c / W)
    true
  end

  def goal?(kind, c)
    case kind
    when :stairs then @map[c] == STAIRS
    when :item then @item[c] != 0
    else                           # the edge of what is known
      d = 0
      while d < 4
        return true unless @seen[c + DI[d]]
        d += 1
      end
      false
    end
  end

  # ---- a turn -------------------------------------------------------------

  def take_events
    e, @events = @events, []
    e
  end

  def step
    return if @dead
    @used = nil
    @turn += 1
    hero_turn
    return if @dead
    monsters_turn
    @hp += 1 if @turn % 10 == 0 && @hp < @maxhp
  end

  def drink(text)
    @potions -= 1
    @hp = [@hp + 6 + @maxhp / 2, @maxhp].min
    ev(:potion, text)
  end

  def hero_turn
    g = @genes
    # potions: only the cautious think of them by nature, at the last
    # moment; the rule makes anyone drink at half
    if @potions > 0
      if @hp * 15 <= @maxhp * (g[CAU] - 2)
        drink("薬を飲んだ")
        return
      end
      if @hp * 2 <= @maxhp && has?(DRINK) && heed(DRINK)
        drink("〔家訓〕HPが半分、薬を飲んだ")
        return
      end
    end
    bfs(@hx, @hy, true)
    adj = adjacent_monster
    # weak: get away (two steps a turn, for the stairs when known), then
    # lie low until half the strength is back
    near = monster_in_view
    if (@fleeing ? @hp * 2 < @maxhp : @hp * 10 < @maxhp * 4) && has?(FLEE) && heed(FLEE)
      if adj && @retreats > 0
        @retreats -= 1
        ev(:flee, "〔家訓〕退いた")
        @fleeing = true
        run(adj)
        lose_track
        return
      end
      unless near
        ev(:rest, "〔家訓〕身を潜めて息を整える") unless @fleeing
        @fleeing = true
        @hp += 1
        return
      end
    end
    @fleeing = false
    if adj
      attack(adj)
      return
    end
    if near && @waited < 2 && dist(near) == 2 && has?(WAIT) && heed(WAIT)
      ev(:wait, "〔家訓〕敵を待ち受ける") if @waited == 0
      @waited += 1
      return
    end
    @waited = 0
    if !near && @hp * 10 < @maxhp * 7 && has?(REST) && heed(REST)
      ev(:rest, "〔家訓〕ひと休みする") unless @resting
      @resting = true
      @hp += 1
      return
    end
    @resting = false
    # curiosity: how far off the way to go for a treasure, and whether to
    # look round the whole floor before going down
    greedy = g[CUR] >= GENE_MAX
    if !greedy && has?(GREEDY) && find(:item, 99) && heed(GREEDY)
      greedy = true
    end
    return if go_to(:item, greedy ? 99 : g[CUR])
    if !greedy && find(:stairs, 99)
      return if go_to(:stairs, 99)
    end
    return if go_to(:frontier, 99)
    go_to(:stairs, 99)
  end

  # the weakest one next to the adventurer
  def adjacent_monster
    best = nil
    i = 0
    while i < @mons.size
      m = @mons[i]
      best = m if dist(m) == 1 && (best == nil || m.hp < best.hp)
      i += 1
    end
    best
  end

  def monster_in_view
    i = 0
    while i < @mons.size
      m = @mons[i]
      return m if visible?(m.x, m.y)
      i += 1
    end
    nil
  end

  # one step away from m: toward the stairs when they are known and that
  # way does not lead into it, else any step that opens the gap
  def run(m)
    bfs(@hx, @hy, true)
    c = find(:stairs, 99)
    if c
      c = first_step(c)
      unless mon_at(c)
        step_to(c % W, c / W)
        return
      end
    end
    now = dist(m)
    4.times do |k|
      x = @hx + DX[k]
      y = @hy + DY[k]
      c = y * W + x
      if @map[c] != WALL && !mon_at(c) && (m.x - x).abs + (m.y - y).abs > now
        step_to(x, y)
        return
      end
    end
  end

  # the monsters next to the one who backed off lose sight of them for a
  # while (they wander instead of chasing)
  def lose_track
    @mons.each { |m| m.lost = 4 if dist(m) <= 2 }
  end

  def step_to(x, y)
    c = y * W + x
    m = mon_at(c)
    if m
      attack(m)
      return
    end
    @hx = x
    @hy = y
    reveal
    if @item[c] == POTION
      @item[c] = 0
      @potions += 1
      ev(:pickup, "薬を拾った")
    elsif @item[c] == GOLD
      @item[c] = 0
      g = 5 + rand(@depth * 5)
      @gold += g
      ev(:gold, "#{g}ゴールド拾った")
    end
    if @map[c] == STAIRS
      @depth += 1
      @hp = [@hp + 3, @maxhp].min
      ev(:stairs, "地下#{@depth}階へ降りた")
      new_floor
    end
  end

  def attack(m)
    m.hp -= @atk + rand(2)
    if m.hp > 0
      ev(:hit, nil)
      return
    end
    @mons.delete(m)
    k = MONS[m.kind]
    ev(:kill, "#{k.name}を倒した")
    @xp += k.hp
    if @xp >= @lvl * 12
      @xp -= @lvl * 12
      @lvl += 1
      @maxhp += 2
      @hp += 2
      @atk += 1 if @lvl % 2 == 0
      ev(:level, "レベル#{@lvl}になった")
    end
  end

  def monsters_turn
    i = 0
    while i < @mons.size
      m = @mons[i]
      i += 1
      k = MONS[m.kind]
      next if k.moves == SLOW && @turn % 2 == 1
      dx = @hx - m.x
      dy = @hy - m.y
      if m.lost > 0
        m.lost -= 1
        d = rand(4)
        mon_move(m, DX[d], DY[d])
        next
      end
      if dx.abs + dy.abs == 1
        @hp -= m.atk + rand(2)
        ev(:hurt, nil)
        if @hp <= 0
          @hp = 0
          @dead = true
          @killer = k.name
          ev(:die, "#{k.name}に倒された")
          return
        end
        next
      end
      # chase when near, along the longer way first
      if dx.abs <= 5 && dy.abs <= 5 && !(k.moves == FLUTTERS && rand(2) == 0)
        if dx.abs >= dy.abs
          moved = mon_move(m, dx <=> 0, 0) || mon_move(m, 0, dy <=> 0)
        else
          moved = mon_move(m, 0, dy <=> 0) || mon_move(m, dx <=> 0, 0)
        end
        next if moved
      end
      d = rand(4)
      mon_move(m, DX[d], DY[d]) if rand(3) == 0 || k.moves == FLUTTERS
    end
  end

  def mon_move(m, dx, dy)
    return false if dx == 0 && dy == 0
    x = m.x + dx
    y = m.y + dy
    c = y * W + x
    return false if @map[c] == WALL || (x == @hx && y == @hy) || mon_at(c)
    m.x = x
    m.y = y
    true
  end

  def ev(kind, text)
    @heeded += 1 if text && text.start_with?("〔家訓")
    @events << [kind, text]
  end

  # ---- death --------------------------------------------------------------

  # a line on how they fell
  def death_note
    w = @disobeyed.index(true)
    return "家訓「#{WILLS[w].rule}」に背いた" if w
    return "薬を#{@potions}つ残したまま" if @potions > 0
    "薬は尽きていた"
  end

  # rules the fallen might pass on, the likeliest first; nil when there is
  # nothing left to say. STRONG and TOUGH may come again after going into
  # the blood (they raise the gene).
  def last_words
    want = []
    want << DRINK if @potions > 0
    want << STOCK if @potions == 0
    want << FLEE if @killer == MONS[SLIME].name || @killer == MONS[OGRE].name || @hp == 0
    want << WAIT if @killer == MONS[BAT].name || @killer == MONS[GOBLIN].name
    want << (@genes[STR] <= @genes[VIT] ? STRONG : TOUGH)
    want << GREEDY if @gold < 10
    want << REST
    out = []
    want.each { |w| out << w if out.size < 3 && new_words?(w, out) }
    tries = 0
    while out.size < 3 && tries < 50
      w = rand(WILLS.size)
      out << w if new_words?(w, out)
      tries += 1
    end
    out << nil while out.size < 3
    out
  end

  def new_words?(w, out)
    !has?(w) && !out.include?(w)
  end

  # after a death: rules age, the faithful ones go into the blood, the
  # chosen words join, genes drift. Returns lines to tell.
  def inherit(w)
    msgs = []
    @creed.each_with_index do |r, i|
      @creed_age[i] += 1
      @creed_clean[i] = false if @disobeyed[r]
    end
    i = 0
    while i < @creed.size
      if @creed_age[i] >= ENGRAVE_AGE && @creed_clean[i]
        engrave(@creed[i], msgs)
        @creed.delete_at(i)
        @creed_age.delete_at(i)
        @creed_clean.delete_at(i)
      else
        i += 1
      end
    end
    if w
      @creed << w
      @creed_age << 0
      @creed_clean << true
    end
    if @creed.size > CREED_MAX
      old = @creed.shift
      @creed_age.shift
      @creed_clean.shift
      msgs << "「#{WILLS[old].rule}」は忘れられた"
    end
    @purse += @gold
    mutate(msgs)
    msgs
  end

  def engrave(w, msgs)
    gene = w == STRONG ? STR : (w == TOUGH ? VIT : -1)
    if gene >= 0 && @genes[gene] < GENE_MAX
      @genes[gene] += 1
      msgs << "「#{WILLS[w].rule}」が血になった (#{GENES[gene]}+1)"
    else
      @instinct[w] = true
      @inst_list << w
      msgs << "「#{WILLS[w].rule}」が本能になった"
      if @inst_list.size > INSTINCT_MAX
        old = @inst_list.shift
        @instinct[old] = false
        msgs << "本能「#{WILLS[old].rule}」が薄れた"
      end
    end
  end

  def mutate(msgs)
    GENES.each_with_index do |name, i|
      next unless rand(4) == 0
      d = rand(2) == 0 ? 1 : -1
      v = @genes[i] + d
      next if v < 1 || v > GENE_MAX
      @genes[i] = v
      msgs << "突然変異 #{name}#{d > 0 ? '+1' : '-1'}"
    end
  end
end

class LastWordsApp < FmrbApp
  TS = 16                        # a tile on screen (8x8 shown at 2x)
  MX = 4
  MY = 4
  PX = 282                       # the side panel
  LOG_Y = 184
  STEP_MS = 160
  FAST_MS = 45
  CHOOSE_MS = 9000               # time before the words choose themselves
  FLASH_MS = 700                 # a rule's line lights up this long
  HIST_MAX = 28

  NAMES = ["アル", "ベル", "カイ", "ドナ", "エマ", "フィン", "ギル", "ハナ",
           "イオ", "ジン", "ケイ", "ルカ", "ミナ", "ノア", "オト", "リオ",
           "サラ", "トマ", "ユナ", "ゼン"]

  # hair by the strongest gene: strength, vitality, caution, curiosity
  HAIR = [0xE0, 0x1C, 0x13, 0xFC]
  GENE_COLOR = [0xE0, 0x1C, 0x13, 0xFC]

  # tiles: 0 unknown, 1 wall, 2 floor, 3 stairs, 4 hero, 5 potion, 6 gold,
  # 7.. monsters in LwGame::MONS order
  ART = [
    nil,
    ["=======%", "#######%", "%%%%%%%%", "===%====",
     "###%####", "%%%%%%%%", "=======%", "#######%"],
    ["........", ".,......", "........", "....,...",
     "........", "......,.", "..,.....", "........"],
    ["kkkkkkkk", "keeeeeek", "kkmmmmmk", "kkkeeeek",
     "kkkkmmmk", "kkkkkeek", "kkkkkkmk", "kkkkkkkk"],
    ["..hhhh..", "..ssss.e", "..sksk.e", "..ssss.e",
     ".bbbbbbn", "s.bbbb..", "..b..b..", ".nn..nn."],
    ["........", "...ee...", "...nn...", "..BBBB..",
     ".BrrrrB.", ".BrrrrB.", ".BrrrrB.", "..BBBB.."],
    ["........", "........", "...yy...", "..yooy..",
     ".yyyyyy.", "yoyyoyyy", "yyyyyyyy", "........"],
    ["........", "........", "...eeek.", "..eeeeee",
     ".eeeeee.", "r.e..e..", ".r......", "........"],
    ["........", "p......p", "pp.pp.pp", "pppppppp",
     ".pprrpp.", "..pppp..", "...pp...", "........"],
    ["........", "........", "...gg...", "..gggg..",
     ".gwgwgg.", ".gkgkgg.", "gggggggG", ".GGGGGG."],
    ["..GGGG..", "gGrGGrGg", "..GkkG..", "..nnnn.e",
     ".Gnnnn.e", "..nnnnne", "..n..n..", ".kk..kk."],
    ["..wwww..", ".wkwwkw.", ".wwwwww.", "..wkkw..",
     "...ww...", ".wwwwww.", "...ww...", "..w..w.."],
    [".oooooo.", "oorooroo", "oooooooo", "owwwwwwo",
     "oooooooo", "nnoooonn", ".oo..oo.", ".nn..nn."]
  ]
  PAL = {
    "." => 0x25, "," => 0x29, "=" => 0x92, "#" => 0x6D, "%" => 0x49,
    "k" => 0x00, "w" => 0xFF, "r" => 0xE0, "y" => 0xFC, "o" => 0xF0,
    "g" => 0x1C, "G" => 0x14, "b" => 0x03, "B" => 0x13, "s" => 0xF6,
    "n" => 0x8C, "p" => 0xA3, "e" => 0xB6, "m" => 0x6D, "h" => 0xFC
  }

  # the music: 32 steps a line; "-" holds, "." rests
  MEL_A = "a4 - c5 - e5 - d5 c5  b4 - g4 - a4 - - .  e5 - f5 - e5 - d5 c5  b4 - c5 - d5 - - ."
  MEL_B = "c5 - b4 a4 g4 - a4 -  e4 - g4 - a4 - - .  f4 - a4 - c5 - b4 a4  g#4 - b4 - a4 - - ."
  BASS = "a2 . a2 . a2 . a3 .  g2 . g2 . g2 . g3 .  f2 . f2 . f2 . f3 .  e2 . e2 . e2 . e3 ."
  DIRGE = "e5 - d5 - c5 - b4 - a4 - - - - - - ."
  DIRGE_BASS = "a2 - - - - - - - f2 - - - e2 - - ."
  FREQ4 = [262, 277, 294, 311, 330, 349, 370, 392, 415, 440, 466, 494]
  NOTE_INDEX = { "c" => 0, "d" => 2, "e" => 4, "f" => 5, "g" => 7, "a" => 9, "b" => 11 }

  def on_create
    @gfx.set_font(:ja, 12)
    @gfx.picture_limit = 16
    make_tiles
    @audio = FmrbAudio.new(self)
    @mel_a = parse_tune(MEL_A)
    @mel_b = parse_tune(MEL_B)
    @bass = parse_tune(BASS)
    @dirge = parse_tune(DIRGE)
    @dirge_bass = parse_tune(DIRGE_BASS)
    @sfx = []
    @sfx_i = 0
    @sfx_at = 0
    @noise_off = 0
    @mute = false
    @fast = false
    @flash_w = nil
    @flash_until = 0
    @log = []
    @game = LwGame.new(load_family)
    @drawn = Array.new(LwGame::W * LwGame::H, -1)
    @mon_at = Array.new(LwGame::W * LwGame::H, -1)
    @state = :play
    @next_step = 0
    begin_life
    start_bgm(:main)
    redraw_all
  end

  def on_destroy
    sound_off
  end

  def on_resize(w, h)
    redraw_all
  end

  # ---- the family (kept across restarts) -----------------------------------

  def load_family
    s = app_settings
    @gen = (s["gen"] || 1).to_i
    @best = (s["best"] || 0).to_i
    @hist = int_list(s["hist"])
    fam = {}
    if s["genes"] == nil              # a new family (or one saved before genes)
      @gen = 1
      @best = 0
      @hist = []
      return fam
    end
    fam["genes"] = int_list(s["genes"])
    fam["instinct"] = int_list(s["instinct"])
    fam["creed"] = int_list(s["creed"])
    fam["age"] = int_list(s["age"])
    fam["clean"] = int_list(s["clean"]).map { |v| v == 1 }
    fam["purse"] = (s["purse"] || 0).to_i
    fam
  end

  def save_family
    d = @game.to_data
    save_app_settings({ "gen" => @gen, "best" => @best, "hist" => @hist.join(","),
                        "genes" => d["genes"].join(","),
                        "instinct" => d["instinct"].join(","),
                        "creed" => d["creed"].join(","), "age" => d["age"].join(","),
                        "clean" => d["clean"].map { |c| c ? 1 : 0 }.join(","),
                        "purse" => d["purse"] })
  end

  # "3,1,4" (or nil) to [3, 1, 4]
  def int_list(str)
    str.to_s.split(",").map { |v| v.to_i }
  end

  def hero_name
    NAMES[(@gen - 1) % NAMES.size]
  end

  def begin_life
    make_hero
    say("第#{@gen}代 #{hero_name}が 迷宮に入った")
  end

  # ---- time ----------------------------------------------------------------

  def on_update
    now = Machine.board_millis
    sound_step(now)
    if @state == :play
      if now >= @next_step
        @game.step
        handle_events
        if @game.used
          @flash_w = @game.used
          @flash_until = now + FLASH_MS
        end
        if @game.dead
          die(now)
        else
          draw_map
          draw_panel(now)
          @gfx.present
        end
        @next_step = now + (@fast ? FAST_MS : STEP_MS)
      end
    elsif @state == :choose
      left = @choose_end - now
      if @picked
        choose(@picked)
      elsif left <= 0
        choose(rand(3))
      else
        draw_countdown(left)
        @gfx.present
      end
    end
    20
  end

  # every step: while, not blocks (so in the drawing below too)
  def handle_events
    evs = @game.take_events
    i = 0
    while i < evs.size
      kind, text = evs[i]
      i += 1
      say(text) if text
      case kind
      when :hit then sfx([880, 25, 660, 25]); noise(30)
      when :hurt then sfx([196, 40, 147, 50])
      when :kill then sfx([660, 35, 880, 35, 1320, 50]); noise(40)
      when :potion then sfx([523, 50, 659, 50, 784, 50, 1047, 80])
      when :pickup then sfx([784, 40, 1047, 60])
      when :gold then sfx([1319, 40, 1760, 70])
      when :level then sfx([523, 60, 659, 60, 784, 60, 1047, 60, 1319, 120])
      when :flee then sfx([440, 30, 330, 30])
      when :rest, :wait then sfx([392, 60, 494, 80])
      when :defy then sfx([233, 90, 220, 90, 208, 160])
      when :stairs
        sfx([392, 70, 523, 70, 659, 70, 784, 120])
        @drawn = Array.new(LwGame::W * LwGame::H, -1)
        @bgm_ms = bgm_tempo
      end
    end
  end

  # ---- input ---------------------------------------------------------------

  # A choice of words is only noted here; on_update passes it on. Starting
  # the next life from on_event rebooted a P4-Nano (the C stack there is
  # shorter, and the new floor nests blocks); from on_update it is fine.
  def on_event(ev)
    case ev[:type]
    when :key_down
      sc = ev[:scancode]
      if sc == FmrbConst::KEY_ESC
        request_close_confirm
      elsif sc == FmrbConst::KEY_SPACE
        @fast = !@fast
        draw_panel(0)
        @gfx.present
      elsif sc == FmrbConst::KEY_M
        @mute = !@mute
        sound_off if @mute
        start_bgm(@bgm_kind) unless @mute
        draw_panel(0)
        @gfx.present
      elsif @state == :choose
        n = sc - FmrbConst::KEY_1      # KEY_1..KEY_3 are consecutive
        @picked = n if n >= 0 && n <= 2
      end
    when :mouse_up
      return unless @state == :choose && ev[:x] >= 16 && ev[:x] < 274
      @picked = (0...3).find { |k| ev[:y] >= choice_y(k) - 2 && ev[:y] < choice_y(k) + 24 }
    end
  end

  # ---- death and the words -------------------------------------------------

  def die(now)
    @state = :choose
    @choices = @game.last_words
    @choose_end = now + CHOOSE_MS
    @best = @game.depth if @game.depth > @best
    @hist << @game.depth
    @hist.shift while @hist.size > HIST_MAX
    start_bgm(:dirge)
    sfx([330, 120, 247, 160, 196, 300])
    draw_map
    draw_panel(0)
    draw_choice
    @gfx.present
  end

  def choice_y(i)
    78 + i * 26
  end

  def draw_choice
    g = @gfx
    gm = @game
    g.fill_rect(16, 18, 258, 146, 0x00)
    g.draw_rect(16, 18, 258, 146, 0xB6)
    g.draw_text(24, 24, "#{hero_name}は 地下#{gm.depth}階で #{gm.killer}に倒れた", 0xFF)
    g.draw_text(24, 40, g.fit_text(gm.death_note, 242, ".."), 0x92)
    g.draw_text(24, 58, "最期の言葉は… (1〜3)", 0xB6)
    n = "家訓が#{gm.heeded}回働いた"
    g.draw_text(266 - g.text_width(n), 58, n, 0x92)
    @choices.each_with_index do |w, i|
      y = choice_y(i)
      g.draw_text(24, y, "#{i + 1}", 0xFC)
      if w
        g.draw_text(36, y, "「#{LwGame::WILLS[w].words}」", 0xFF)
        g.draw_text(48, y + 12, "→ #{LwGame::WILLS[w].effect}", 0x6E)
      else
        g.draw_text(36, y, "「……」 (何も残さない)", 0x92)
      end
    end
  end

  def draw_countdown(left)
    w = 240 * left / CHOOSE_MS
    @gfx.fill_rect(24, 158, 240, 3, 0x24)
    @gfx.fill_rect(24, 158, w, 3, 0x92)
  end

  def choose(i)
    return unless @state == :choose
    @picked = nil
    w = @choices[i]
    msgs = @game.inherit(w)
    @gen += 1
    save_family
    say("家訓に「#{LwGame::WILLS[w].rule}」が加わった") if w
    msgs.each { |m| say(m) }
    @game.new_life
    begin_life
    @state = :play
    @next_step = Machine.board_millis + 600
    sfx([523, 70, 659, 70, 784, 70, 1047, 140])
    start_bgm(:main)
    redraw_all
  end

  # ---- drawing -------------------------------------------------------------

  def make_tiles
    (1...ART.size).each { |t| put_tile(t, 0) }
  end

  def put_tile(t, hair)
    px = "\x01" * 64
    ART[t].each_with_index do |row, y|
      8.times do |x|
        ch = row[x]
        px.setbyte(y * 8 + x, ch == "h" ? hair : PAL[ch])
      end
    end
    @gfx.put_picture("lw#{t}", 8, 8, px)
  end

  # the hero's hair shows the family's strongest gene (the first of equals)
  def make_hero
    genes = @game.genes
    put_tile(4, HAIR[genes.index(genes.max)])
    @drawn = Array.new(LwGame::W * LwGame::H, -1)
  end

  def redraw_all
    clear_user_area(FmrbGfx::BLACK)
    @drawn = Array.new(LwGame::W * LwGame::H, -1)
    draw_map
    draw_panel(0)
    draw_log
    draw_choice if @state == :choose
    @gfx.present
  end

  def tile_for(c)
    gm = @game
    return 0 unless gm.seen[c]
    x = c % LwGame::W
    y = c / LwGame::W
    return 4 if x == gm.hx && y == gm.hy
    m = @mon_at[c]
    return 7 + m if m >= 0 && gm.visible?(x, y)
    it = gm.item[c]
    return 5 if it == LwGame::POTION
    return 6 if it == LwGame::GOLD
    v = gm.map[c]
    return 3 if v == LwGame::STAIRS
    v == LwGame::WALL ? 1 : 2
  end

  def draw_map
    @mon_at.fill(-1)
    mons = @game.mons
    i = 0
    while i < mons.size
      m = mons[i]
      @mon_at[m.y * LwGame::W + m.x] = m.kind
      i += 1
    end
    n = @drawn.size
    i = 0
    while i < n
      t = tile_for(i)
      if t != @drawn[i]
        @drawn[i] = t
        x = MX + (i % LwGame::W) * TS
        y = MY + (i / LwGame::W) * TS
        if t == 0
          @gfx.fill_rect(x, y, TS, TS, 0x00)
        else
          @gfx.draw_picture("lw#{t}", x, y, scale: 2)
        end
      end
      i += 1
    end
  end

  def draw_panel(now)
    g = @gfx
    gm = @game
    g.fill_rect(PX, 0, 426 - PX, LOG_Y - 2, 0x00)
    g.draw_text(PX, 2, "第#{@gen}代 #{hero_name}", 0xFC)
    g.draw_text(PX, 16, "地下#{gm.depth}階  Lv#{gm.lvl}", 0xFF)
    g.draw_text(PX, 30, "HP #{gm.hp}/#{gm.maxhp}", 0xFF)
    bw = 136
    g.fill_rect(PX, 44, bw, 3, 0x24)
    g.fill_rect(PX, 44, bw * gm.hp / gm.maxhp, 3, gm.hp * 3 < gm.maxhp ? 0xE0 : 0x1C)
    g.draw_text(PX, 50, "攻#{gm.atk} 薬#{gm.potions} 金#{gm.gold}", 0xFF)
    draw_genes(PX, 66)
    # the rules: kept ones with their age (three dots fill, then blood)
    ins = String.new
    list = gm.instincts
    i = 0
    while i < list.size
      ins << LwGame::WILLS[list[i]].mark
      i += 1
    end
    g.draw_text(PX, 82, "家訓", 0x92)
    g.draw_text(PX + 30, 82, ins == "" ? "本能 なし" : "本能 #{ins}", 0x6E)
    i = 0
    while i < LwGame::CREED_MAX
      w = gm.creed[i]
      y = 96 + i * 14
      if w
        lit = w == @flash_w && now < @flash_until
        c = lit ? 0xFC : (gm.disobeyed[w] ? 0xE0 : 0xFF)
        g.draw_text(PX, y, "・#{LwGame::WILLS[w].rule}", c)
        draw_age(PX + 124, y + 4, gm.creed_age[i], gm.creed_clean[i])
      else
        g.draw_text(PX, y, "・…", 0x49)
      end
      i += 1
    end
    g.draw_text(PX, 140, "最深#{@best}階 家財#{gm.purse}", 0x92)
    draw_history(PX, 180)
    flags = String.new
    flags << ">>" if @fast
    flags << " 無音" if @mute
    g.draw_text(426 - 4 - g.text_width(flags), 2, flags, 0x92) if flags != ""
  end

  # four genes as a letter and five pips
  def draw_genes(x0, y)
    g = @gfx
    genes = @game.genes
    i = 0
    while i < genes.size
      x = x0 + i * 35
      g.draw_text(x, y, LwGame::GENES[i][0], 0xB6)
      k = 0
      while k < LwGame::GENE_MAX
        g.fill_rect(x + 13 + k * 4, y + 3, 3, 8, k < genes[i] ? GENE_COLOR[i] : 0x24)
        k += 1
      end
      i += 1
    end
  end

  # lives kept so far, out of three; grey when someone defied it
  def draw_age(x, y, age, clean)
    k = 0
    while k < LwGame::ENGRAVE_AGE
      c = k < age ? (clean ? 0xFC : 0x6D) : 0x24
      @gfx.fill_rect(x + k * 4, y, 3, 4, c)
      k += 1
    end
  end

  # one bar per generation: how deep they went
  def draw_history(x0, base)
    i = 0
    while i < @hist.size
      depth = @hist[i]
      h = depth * 3 > 24 ? 24 : depth * 3
      @gfx.fill_rect(x0 + i * 5, base - h, 4, h, depth == @best ? 0xFC : 0x6D)
      i += 1
    end
  end

  def say(text)
    @log << text
    @log.shift while @log.size > 4
    draw_log
  end

  def draw_log
    g = @gfx
    g.fill_rect(0, LOG_Y, 426, 240 - LOG_Y, 0x00)
    g.draw_line(MX, LOG_Y - 1, 422, LOG_Y - 1, 0x24)
    i = 0
    while i < @log.size
      t = @log[i]
      c = i == @log.size - 1 ? 0xFF : 0x92
      c = 0xFC if t.start_with?("〔家訓")
      c = 0xE0 if t.start_with?("〔背")
      g.draw_text(MX, LOG_Y + 2 + i * 13, t, c)
      i += 1
    end
  end

  # ---- sound ---------------------------------------------------------------

  # a step: -1 holds the note, 0 rests, else the frequency
  def parse_tune(str)
    str.split.map do |tok|
      case tok
      when "-" then -1
      when "." then 0
      else note_freq(tok)
      end
    end
  end

  # "a4", "g#4", "c5" to Hz (FREQ4 is the octave from middle C)
  def note_freq(tok)
    sharp = tok[1] == "#"
    semi = NOTE_INDEX[tok[0]] + (sharp ? 1 : 0)
    octave = tok[sharp ? 2 : 1].to_i
    f = FREQ4[semi % 12]
    f *= 2 if semi >= 12
    octave >= 4 ? f << (octave - 4) : f >> (4 - octave)
  end

  def bgm_tempo
    ms = 170 - @game.depth * 5
    ms < 110 ? 110 : ms
  end

  def start_bgm(kind)
    @bgm_kind = kind
    @bgm_i = 0
    @bgm_at = Machine.board_millis
    @bgm_ms = kind == :dirge ? 220 : bgm_tempo
    @audio.note_off(FmrbAudio::CH_PULSE2)
    @audio.note_off(FmrbAudio::CH_TRIANGLE)
  end

  def bgm_step
    if @bgm_kind == :dirge
      return if @bgm_i >= @dirge.size
      mel = @dirge[@bgm_i]
      bass = @dirge_bass[@bgm_i]
    else
      line = (@bgm_i / 32) % 2 == 0 ? @mel_a : @mel_b
      mel = line[@bgm_i % 32]
      bass = @bass[@bgm_i % 32]
    end
    if mel > 0
      @audio.note_on_raw(FmrbAudio::CH_PULSE2, mel, 5, 2, 0)
    elsif mel == 0
      @audio.note_off(FmrbAudio::CH_PULSE2)
    end
    if bass > 0
      @audio.note_on_raw(FmrbAudio::CH_TRIANGLE, bass, 10, 2, 0)
    elsif bass == 0
      @audio.note_off(FmrbAudio::CH_TRIANGLE)
    end
    @bgm_i += 1
  end

  def sfx(list)
    return if @mute
    @sfx = list
    @sfx_i = 0
    @sfx_at = 0
  end

  def noise(ms)
    return if @mute
    @audio.note_on_raw(FmrbAudio::CH_NOISE, 2000, 6, 0, 0)
    @noise_off = Machine.board_millis + ms
  end

  def sound_step(now)
    return if @mute
    while now >= @bgm_at
      bgm_step
      @bgm_at += @bgm_ms
      @bgm_at = now + @bgm_ms if now - @bgm_at > 500
    end
    if @noise_off > 0 && now >= @noise_off
      @audio.note_off(FmrbAudio::CH_NOISE)
      @noise_off = 0
    end
    return if @sfx_i > @sfx.size || now < @sfx_at
    if @sfx_i == @sfx.size
      @audio.note_off(FmrbAudio::CH_PULSE1)
      @sfx_i += 1
      return
    end
    @audio.note_on_raw(FmrbAudio::CH_PULSE1, @sfx[@sfx_i], 9, 1, 0)
    @sfx_at = now + @sfx[@sfx_i + 1]
    @sfx_i += 2
  end

  def sound_off
    [FmrbAudio::CH_PULSE1, FmrbAudio::CH_PULSE2, FmrbAudio::CH_TRIANGLE,
     FmrbAudio::CH_NOISE].each { |ch| @audio.note_off(ch) }
  end
end
