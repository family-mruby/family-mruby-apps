# nova_front engine: the CPU. It looks at the board and makes commands for
# the side whose turn it is, one at a time (next_command), so the screen can
# show each before asking for the next. It changes nothing itself: the
# commands go through NfRules#apply like a player's.
#
# Each call takes one unit that has not acted yet (guns that can shoot from
# where they stand first, then the unit nearest the enemy) and returns the
# best of its actions:
#   attack   damage dealt, valued by the target's price, minus the damage
#            taken back, valued by ours; a kill counts extra
#   capture  large, larger when it finishes, largest for a headquarters
#   move     the steps saved towards its goal (a base to take for units that
#            capture, an enemy for the others), plus the ground's defence
# When no unit is left it builds at its empty factories, then ends the turn.
# In the fog it knows only the enemies its side sees (NfRules#sees?); with
# none in sight its fighters head for the enemy's bases.
class NfAi
  DX = [0, 1, 0, -1]
  DY = [-1, 0, 1, 0]
  FAR = 999                 # "no way there" in a goal map
  STEP_VALUE = 100          # a move's worth per step nearer the goal
  CAPTURE_VALUE = 2000
  FINISH_VALUE = 3000       # extra when the capture takes the base
  HQ_VALUE = 50000
  KILL_VALUE = 1000         # extra for a kill, on top of the price
  NONE = [].freeze

  def initialize(rules)
    @rules = rules
    @board = rules.board
    @maps = {}        # goal maps, kept while @maps_key stays the same
    @maps_key = nil
  end

  # The next command for the side whose turn it is.
  def next_command
    side = @rules.turn
    @bases = base_goals(side)
    @foes = foe_goals(side)
    key = "#{@rules.day}:#{side}:#{@bases.size}:#{@foes.join(",")}"
    if key != @maps_key           # a new turn, a base taken or an enemy gone
      @maps = {}
      @maps_key = key
    end
    u = next_unit(side)
    return best_for(u, @maps)[1] if u
    build_command || [:end_turn]
  end

  # The unit to act next: a gun that can shoot from where it stands, else
  # the one nearest the enemy (the front moves first and clears the way).
  def next_unit(side)
    best = nil
    best_d = FAR + 1
    us = @board.units
    i = 0
    while i < us.size
      u = us[i]
      if u.owner == side && !u.done
        return u if u.kind.indirect && !@rules.targets(u, u.x, u.y).empty?
        d = nearest_enemy(side, u.x, u.y)
        if d < best_d
          best = u
          best_d = d
        end
      end
      i += 1
    end
    best
  end

  # [score, command]: the best thing unit u can do.
  def best_for(u, maps)
    b = @board
    w = b.w
    reach = @rules.reach(u)
    goal = goal_map(u, maps)
    here = goal[u.y * w + u.x]
    best = [:move, u.id, u.x, u.y]
    best_score = -FAR * STEP_VALUE
    shoots = foe_within?(u, u.kind.move + u.kind.far)   # else no cell has a target
    m = u.kind.move               # only the cells a move could reach
    x0 = u.x - m < 0 ? 0 : u.x - m
    x1 = u.x + m >= w ? w - 1 : u.x + m
    y1 = u.y + m >= b.h ? b.h - 1 : u.y + m
    y = u.y - m < 0 ? 0 : u.y - m
    x = x0
    while y <= y1
      c = y * w + x
      if reach[c] >= 0 && @rules.can_stop?(u, reach, x, y)
        score = place_score(u, x, y, here, goal[c])
        if score > best_score
          best_score = score
          best = [:move, u.id, x, y]
        end
        if @rules.can_capture?(u, x, y)
          s = capture_score(u, x, y)
          if s > best_score
            best_score = s
            best = [:capture, u.id, x, y]
          end
        end
        ts = shoots ? @rules.targets(u, x, y) : NONE
        j = 0
        while j < ts.size
          s = attack_score(u, x, y, ts[j])
          if s > 0 && s + place_score(u, x, y, here, goal[c]) / 4 > best_score
            best_score = s + place_score(u, x, y, here, goal[c]) / 4
            best = [:attack, u.id, x, y, ts[j].id]
          end
          j += 1
        end
      end
      x += 1
      if x > x1
        x = x0
        y += 1
      end
    end
    [best_score, best]
  end

  # What standing at x, y is worth for u (goal_here, goal_there: the goal
  # map at u's cell and at x, y).
  def place_score(u, x, y, goal_here, goal_there)
    b = @board
    score = 0
    if goal_there < FAR && goal_here < FAR
      score += (goal_here - goal_there) * STEP_VALUE
    elsif goal_there < FAR
      score += STEP_VALUE
    end
    score += b.terrain(x, y).defense * 20
    t = b.terrain(x, y)
    score -= 300 if t.factory && b.owner(x, y) == u.owner     # keep factories free
    if u.kind.indirect            # stop where an enemy is in range, not nearer
      d = nearest_enemy(u.owner, x, y)
      score += 600 if d >= u.kind.near && d <= u.kind.far
    end
    score -= 600 if keeps_away?(u) && nearest_enemy(u.owner, x, y) <= 1
    score
  end

  def capture_score(u, x, y)
    s = CAPTURE_VALUE
    s += FINISH_VALUE if @board.hold(x, y) <= u.hp
    s += HQ_VALUE if @board.terrain(x, y).hq && @board.hold(x, y) <= u.hp
    s + @board.terrain(x, y).income / 2
  end

  def attack_score(u, x, y, t)
    f = @rules.forecast(u, x, y, t)
    dealt = (f[0] + f[1]) / 2
    s = dealt * t.kind.cost / 100
    s += t.kind.cost + KILL_VALUE if f[0] >= t.hp
    if f[2]
      taken = (f[2] + f[3]) / 2
      s -= taken * u.kind.cost / 100
      s -= u.kind.cost if f[2] >= u.hp
    end
    s += 500 if capturing?(t)        # stop it taking our base
    s
  end

  # Units that should not stand next to an enemy: the guns that shoot from
  # afar, and the ones that cannot shoot.
  def keeps_away?(u)
    u.kind.indirect || u.kind.attack.empty?
  end

  def capturing?(t)
    @board.base?(t.x, t.y) && @board.owner(t.x, t.y) != t.owner &&
      @board.hold(t.x, t.y) < FULL_HOLD
  end

  # Is any enemy (seen or not) within r steps of u?
  def foe_within?(u, r)
    us = @board.units
    i = 0
    while i < us.size
      e = us[i]
      return true if e.owner != u.owner && (e.x - u.x).abs + (e.y - u.y).abs <= r
      i += 1
    end
    false
  end

  # Steps (as the crow flies) from x, y to the nearest enemy unit.
  def nearest_enemy(side, x, y)
    best = FAR
    us = @board.units
    i = 0
    while i < us.size
      e = us[i]
      if e.owner != side && @rules.sees?(side, e.x, e.y)
        d = (e.x - x).abs + (e.y - y).abs
        best = d if d < best
      end
      i += 1
    end
    best
  end

  # The goal map for u: for every cell, the cost of the cheapest way from
  # there to a goal (FAR where none). Units that capture head for bases that
  # are not theirs; the others (and capturers when no base is left) for the
  # enemy. One map per way of moving and goal, kept in maps for this call.
  def goal_map(u, maps)
    capt = u.kind.capture && !@bases.empty?
    key = u.kind.way + (capt ? ":base" : ":foe")
    m = maps[key]
    return m if m
    goals = capt ? @bases : @foes
    m = distances(u.kind.way, goals)
    maps[key] = m
    m
  end

  def open_base?(side)
    !base_goals(side).empty?
  end

  def base_goals(side)
    b = @board
    found = []
    cells = base_cells
    i = 0
    while i < cells.size
      c = cells[i]
      found << c if b.owner(c % b.w, c / b.w) != side
      i += 1
    end
    found
  end

  # Every base's cell (y * w + x), found once: the bases never move.
  def base_cells
    return @base_cells if @base_cells
    b = @board
    @base_cells = []
    c = 0
    while c < b.w * b.h
      @base_cells << c if b.base?(c % b.w, c / b.w)
      c += 1
    end
    @base_cells
  end

  # The enemies the side sees; with none in sight, the enemy's bases.
  def foe_goals(side)
    b = @board
    found = []
    us = b.units
    i = 0
    while i < us.size
      e = us[i]
      found << e.y * b.w + e.x if e.owner != side && @rules.sees?(side, e.x, e.y)
      i += 1
    end
    return found unless found.empty?
    cells = base_cells
    i = 0
    while i < cells.size
      c = cells[i]
      found << c if b.owner(c % b.w, c / b.w) == 3 - side
      i += 1
    end
    found
  end

  # Cost from every cell to the nearest goal for one way of moving (units
  # are not in the way: this is where to head, not where to go this turn).
  # Goals are taken in order of cost, one bucket per cost, so each cell is
  # settled once.
  def distances(way, goals)
    w = @board.w
    h = @board.h
    steps = step_costs(way)
    dist = Array.new(w * h, FAR)
    buckets = [goals.dup]
    i = 0
    while i < goals.size
      dist[goals[i]] = 0
      i += 1
    end
    d = 0
    while d < buckets.size
      list = buckets[d]
      if list
        k = 0
        while k < list.size
          c = list[k]
          k += 1
          next if dist[c] != d
          nd = d + steps[c]         # stepping onto c from a neighbour
          cx = c % w
          if cx > 0
            n = c - 1
            reach_out(dist, buckets, steps, n, nd)
          end
          if cx < w - 1
            n = c + 1
            reach_out(dist, buckets, steps, n, nd)
          end
          reach_out(dist, buckets, steps, c - w, nd) if c >= w
          reach_out(dist, buckets, steps, c + w, nd) if c + w < w * h
        end
        buckets[d] = nil
      end
      d += 1
    end
    dist
  end

  def reach_out(dist, buckets, steps, n, nd)
    return if steps[n] == 0 || nd >= dist[n]
    dist[n] = nd
    (buckets[nd] ||= []) << n
  end

  # For one way of moving, the price of stepping onto each cell (0: cannot).
  # The ground never changes, so it is made once.
  def step_costs(way)
    @steps ||= {}
    s = @steps[way]
    return s if s
    b = @board
    s = Array.new(b.w * b.h, 0)
    c = 0
    while c < s.size
      s[c] = b.terrain(c % b.w, c / b.w).move[way] || 0
      c += 1
    end
    @steps[way] = s
    s
  end

  # A unit for an empty factory of ours, or nil. Units that capture while
  # there are bases to take and few of them; otherwise the fighter that does
  # best against the enemy's units that the funds can pay for.
  def build_command
    side = @rules.turn
    b = @board
    y = 0
    while y < b.h
      x = 0
      while x < b.w
        if b.terrain(x, y).factory && b.owner(x, y) == side && b.unit_at(x, y).nil?
          k = pick_kind(side, x, y)
          return [:build, x, y, k] if k
        end
        x += 1
      end
      y += 1
    end
    nil
  end

  def pick_kind(side, x, y)
    kinds = @board.kinds.values
    capturers = 0
    mine = {}
    foes = []
    us = @board.units
    i = 0
    while i < us.size
      u = us[i]
      if u.owner == side
        capturers += 1 if u.kind.capture
        mine[u.kind.id] = (mine[u.kind.id] || 0) + 1
      else
        foes << u if @rules.sees?(side, u.x, u.y)   # in the fog, only those seen
      end
      i += 1
    end
    want_capture = capturers < 3 && open_base?(side)
    best = nil
    best_score = 0
    i = 0
    while i < kinds.size
      k = kinds[i]
      if @rules.can_build?(x, y, k.id) && !k.attack.empty?
        s = kind_score(k, foes)
        s += 2000 if want_capture && k.capture
        s -= (mine[k.id] || 0) * 600      # a mix, not one kind over and over
        s += (k.vision - 2) * 400 if @rules.fog   # eyes for the guns in the fog
        if best.nil? || s > best_score
          best = k.id
          best_score = s
        end
      end
      i += 1
    end
    best
  end

  # How well kind k does against these foes: what it deals minus half what
  # it takes, plus its price (a dearer unit is a stronger one).
  def kind_score(k, foes)
    s = k.cost / 10
    i = 0
    while i < foes.size
      e = foes[i].kind
      s += (k.attack[e.id] || 0) * 10
      s -= (e.attack[k.id] || 0) * 5
      i += 1
    end
    s
  end
end
