# nova_front engine: the rules. Every change to the board is a command:
#
#   [:move, unit_id, x, y]               go to x, y and wait (the turn is spent)
#   [:attack, unit_id, x, y, target_id]  go to x, y, then shoot the target
#   [:capture, unit_id, x, y]            go to the base at x, y and wear its
#                                        hold down by the unit's health
#   [:build, x, y, kind_id]              the factory at x, y makes a unit
#   [:end_turn]                          the other side's turn begins and
#                                        gets its bases' income
#                                        (over the network it also carries
#                                        the battle after it: see ui/net.rb)
#
# The battle is won by taking the other side's headquarters or leaving it
# without units; winner then names the side and no command is taken.
#
# The screen, the CPU and (later) a player over the network only make
# commands; apply checks one and carries it out. Draws nothing.
#
# Health is a whole number, 0 to FULL_HP (100), and the screen shows it as
# it is: nothing is hidden behind a rounded figure. Damage, in the same units:
#   base (units.json) * the shooter's health / 100
#     * (10 - the target ground's defence) / 10, plus a wobble of 0-4
# (worked as one integer division at the end).
# The wobble comes from a seed the rules keep, so the same commands always
# give the same battle (two boards over the network stay the same).
#
# In the fog a side sees only the cells within its units' vision and next
# to its bases (sees?). It cannot shoot what it does not see, and enemies it
# does not see do not stop its moves (but it cannot end on their cell). The
# sight follows the board, so it is the same on both machines too.
class NfRules
  DX = [0, 1, 0, -1]
  DY = [-1, 0, 1, 0]
  WOBBLE = 5        # the damage's wobble is 0 .. WOBBLE - 1
  SEEDS = 65535     # the seeds that work: 1 .. SEEDS
  SHUT = -2         # in spread: a cell with an enemy on it

  attr_reader :board, :turn, :day, :last, :winner, :fog
  # What a search over the board works with (spread here, NfAi#flood): a ring
  # of cells to look at, and which cells wait in it. Empty between searches.
  attr_reader :queue, :waits

  def initialize(board, seed = 1, fog = false)
    @board = board
    @turn = 1      # 1 red, 2 blue
    @day = 1
    @seed = (seed - 1) % SEEDS + 1   # 1 .. 65535: 65536 would never change (see wobble)
    @last = nil    # after an attack: [target, damage, counter damage or nil]
    @winner = nil
    @funds = [0, 0, 0]
    @funds[1] = board.income_of(1)
    @made = [0, 0, 0]    # by side: units built, units lost, bases taken
    @lost = [0, 0, 0]
    @taken = [0, 0, 0]
    @fog = fog
    n = board.w * board.h
    @queue = Array.new(n, 0)
    @waits = Array.new(n, false)
    @sight = fog ? [nil, Array.new(n, false), Array.new(n, false)] : nil
    update_sight
  end

  # Does side see the cell x, y? (Always, without fog.)
  def sees?(side, x, y)
    !@fog || @sight[side][y * @board.w + x]
  end

  # What side sees in the fog, by the cell.
  def sight_of(side)
    @sight[side]
  end

  def funds(side)
    @funds[side]
  end

  # For the results: [units built, units lost, bases taken] by side.
  def tally(side)
    [@made[side], @lost[side], @taken[side]]
  end

  # Can u (standing at x, y after its move) capture there?
  def can_capture?(u, x, y)
    u.kind.capture && @board.base?(x, y) && @board.owner(x, y) != u.owner
  end

  # Can the side whose turn it is build kind_id at the factory at x, y?
  def can_build?(x, y, kind_id)
    kind = @board.kinds[kind_id]
    return false if kind.nil? || @winner
    @board.inside?(x, y) && @board.terrain(x, y).factory && @board.owner(x, y) == @turn &&
      @board.unit_at(x, y).nil? && @funds[@turn] >= kind.cost
  end

  # How far unit u can go this turn: an Array, one entry per cell (y * w + x),
  # the cost of the cheapest way there, or -1 where it cannot go. It passes
  # its own side's units but not the other side's.
  def reach(u)
    b = @board
    w = b.w
    cost = Array.new(w * b.h, -1)
    shut = []
    us = b.units
    i = 0
    while i < us.size
      e = us[i]
      if e.owner != u.owner && sees?(u.owner, e.x, e.y)
        c = e.y * w + e.x
        shut << c
        cost[c] = SHUT
      end
      i += 1
    end
    spread(cost, b.step_costs(u.kind.way), @queue, @waits, u.y * w + u.x, u.kind.move, w)
    i = 0
    while i < shut.size
      cost[shut[i]] = -1
      i += 1
    end
    cost
  end

  # From start to all cells no dearer than limit, in cost (-1: not reached,
  # SHUT: no way through). A cell waits once at most, so the ring is as long
  # as the board.
  # @native
  #: (Array[int32], Array[int32], Array[int32], Array[bool], int32, int32, int32) -> void
  def spread(cost, steps, queue, waits, start, limit, w)
    n = cost.size
    cost[start] = 0
    queue[0] = start
    head = 0
    len = 1
    while len > 0
      c = queue[head]
      head += 1
      head = 0 if head == n
      len -= 1
      waits[c] = false
      x = c % w
      d = 0
      while d < 4
        m = -1
        if d == 0
          m = c - w if c >= w
        elsif d == 1
          m = c + 1 if x < w - 1
        elsif d == 2
          m = c + w if c + w < n
        elsif x > 0
          m = c - 1
        end
        d += 1
        next if m < 0 || steps[m] == 0
        old = cost[m]
        nc = cost[c] + steps[m]
        next if old == SHUT || nc > limit || (old >= 0 && nc >= old)
        cost[m] = nc
        next if waits[m]
        waits[m] = true
        queue[(head + len) % n] = m
        len += 1
      end
    end
  end

  # The cells u goes through to x, y, from where it stands: [x0, y0, x1, y1,
  # ...], ending at x, y. reach: what reach(u) gave. Traced back from x, y
  # through the neighbour each step's cost came from (the first in DX
  # order when several did), so it is one of the cheapest ways.
  def path(u, reach, x, y)
    b = @board
    w = b.w
    way = u.kind.way
    back = [x, y]
    c = y * w + x
    start = u.y * w + u.x
    while c != start
      cx = c % w
      cy = c / w
      came = reach[c] - b.terrain(cx, cy).move[way]
      d = 0
      while d < 4
        nx = cx + DX[d]
        ny = cy + DY[d]
        if b.inside?(nx, ny) && reach[ny * w + nx] == came
          c = ny * w + nx
          break
        end
        d += 1
      end
      return [u.x, u.y, x, y] if d == 4    # cannot happen with reach(u)'s answer
      back.push(c % w, c / w)
    end
    cells = []
    i = back.size - 2
    while i >= 0
      cells.push(back[i], back[i + 1])
      i -= 2
    end
    cells
  end

  # Can u end its move at x, y? reach: what reach(u) gave.
  def can_stop?(u, reach, x, y)
    return false unless @board.inside?(x, y)
    return false if reach[y * @board.w + x] < 0
    other = @board.unit_at(x, y)
    other.nil? || other.id == u.id
  end

  # The enemies u could shoot standing at x, y (an indirect unit only from
  # where it stands).
  def targets(u, x, y)
    found = []
    return found if u.kind.indirect && (x != u.x || y != u.y)
    us = @board.units
    i = 0
    while i < us.size
      t = us[i]
      d = dist(x, y, t.x, t.y)
      if t.owner != u.owner && can_hit?(u, t, d) && (d <= u.kind.vision || sees?(u.owner, t.x, t.y))
        found << t
      end
      i += 1
    end
    found
  end

  # What shooting t from x, y would do: [least, most damage to t, least,
  # most damage back] (the last two nil when t cannot answer).
  def forecast(u, x, y, t)
    hit = damage(u, u.hp, t)
    lo = hit > t.hp ? t.hp : hit
    hi = hit + WOBBLE - 1 > t.hp ? t.hp : hit + WOBBLE - 1
    return [lo, hi, nil, nil] unless answers?(t, u, dist(x, y, t.x, t.y))
    back_lo = t.hp - hi > 0 ? damage_at(t, t.hp - hi, u, x, y) : 0
    back_hi = t.hp - lo > 0 ? damage_at(t, t.hp - lo, u, x, y) + WOBBLE - 1 : 0
    back_lo = u.hp if back_lo > u.hp
    back_hi = u.hp if back_hi > u.hp
    [lo, hi, back_lo, back_hi]
  end

  # The whole battle as plain values: the turn, the day, the seed, both
  # sides' funds, the winner (0: none), the board's state and both sides'
  # tallies. Two boards that agree give equal Arrays.
  def state
    [@turn, @day, @seed, @funds[1], @funds[2], @winner || 0, @board.state,
     @made[1], @made[2], @lost[1], @lost[2], @taken[1], @taken[2]]
  end

  # Puts back what state gave (from the other board).
  def load_state(s)
    @board.load_state(s[6])
    @turn = s[0]
    @day = s[1]
    @seed = s[2]
    @funds[1] = s[3]
    @funds[2] = s[4]
    @winner = s[5] == 0 ? nil : s[5]
    @made[1] = s[7]
    @made[2] = s[8]
    @lost[1] = s[9]
    @lost[2] = s[10]
    @taken[1] = s[11]
    @taken[2] = s[12]
    @last = nil
    update_sight
  end

  # Carries out a command. True if it was allowed and done.
  def apply(cmd)
    return false if @winner
    done = case cmd[0]
           when :move then move(cmd[1], cmd[2], cmd[3])
           when :attack then attack(cmd[1], cmd[2], cmd[3], cmd[4])
           when :capture then capture(cmd[1], cmd[2], cmd[3])
           when :build then build(cmd[1], cmd[2], cmd[3])
           when :end_turn then end_turn
           else false
           end
    update_sight if done
    done
  end

  private

  # Each side's sight: the cells within its units' vision, and its bases
  # with the cells next to them.
  def update_sight
    return unless @fog
    b = @board
    see_none(@sight[1])
    see_none(@sight[2])
    see_bases(@sight[1], @sight[2], b.base_cells, b.owner_at, b.w, b.h)
    us = b.units
    i = 0
    while i < us.size
      u = us[i]
      see_around(@sight[u.owner], b.w, b.h, u.x, u.y, u.kind.vision)
      i += 1
    end
  end

  # @native
  #: (Array[bool]) -> void
  def see_none(s)
    i = 0
    n = s.size
    while i < n
      s[i] = false
      i += 1
    end
  end

  # @native
  #: (Array[bool], Array[bool], Array[int32], Array[int32], int32, int32) -> void
  def see_bases(red, blue, bases, owner, w, h)
    i = 0
    n = bases.size
    while i < n
      c = bases[i]
      if owner[c] == 1
        see_around(red, w, h, c % w, c / w, 1)
      elsif owner[c] == 2
        see_around(blue, w, h, c % w, c / w, 1)
      end
      i += 1
    end
  end

  # w, h: the board's size
  # @native
  #: (Array[bool], int32, int32, int32, int32, int32) -> void
  def see_around(s, w, h, cx, cy, r)
    dy = -r
    while dy <= r
      y = cy + dy
      if y >= 0 && y < h
        span = r - dy.abs
        x = cx - span
        x = 0 if x < 0
        last = cx + span
        last = w - 1 if last >= w
        while x <= last
          s[y * w + x] = true
          x += 1
        end
      end
      dy += 1
    end
  end

  def dist(ax, ay, bx, by)
    (ax - bx).abs + (ay - by).abs
  end

  def can_hit?(u, t, d)
    !u.kind.attack[t.kind.id].nil? && d >= u.kind.near && d <= u.kind.far
  end

  # Does t shoot back at u, d cells away? Indirect units never do.
  def answers?(t, u, d)
    !t.kind.indirect && can_hit?(t, u, d)
  end

  # Damage from u (with health hp) to t where t stands, before the wobble.
  def damage(u, hp, t)
    damage_at(u, hp, t, t.x, t.y)
  end

  # Units in the air get no cover from the ground under them.
  def damage_at(u, hp, t, x, y)
    cover = t.kind.air ? 0 : @board.terrain(x, y).defense
    u.kind.attack[t.kind.id] * hp * (10 - cover) / 1000
  end

  # 0 .. WOBBLE - 1, from the seed (kept small: the board's Integer is 32-bit).
  # Lehmer's generator in disguise ((seed + 1) * 75 mod 65537, the ZX81's):
  # every seed 1 .. 65535 runs through all 65536 values before it comes
  # back; 65536 is a fixed point, so the constructor keeps the seed off it.
  def wobble
    @seed = (@seed * 75 + 74) % 65537
    @seed % WOBBLE
  end

  def unit_to_act(id)
    u = @board.unit(id)
    return nil if u.nil? || u.owner != @turn || u.done
    u
  end

  def move(id, x, y)
    u = unit_to_act(id)
    return false if u.nil? || !can_stop?(u, reach(u), x, y)
    @board.move_unit(u, x, y)
    u.done = true
    true
  end

  def attack(id, x, y, target_id)
    u = unit_to_act(id)
    return false if u.nil? || !can_stop?(u, reach(u), x, y)
    t = @board.unit(target_id)
    return false if t.nil?
    found = targets(u, x, y)
    ok = false
    i = 0
    while i < found.size
      ok = true if found[i].id == t.id
      i += 1
    end
    return false unless ok

    @board.move_unit(u, x, y)
    u.done = true
    hit = damage(u, u.hp, t) + wobble
    hit = t.hp if hit > t.hp
    t.hp -= hit
    back = nil
    if t.hp <= 0
      @board.remove_unit(t)
      @lost[t.owner] += 1
    elsif answers?(t, u, dist(x, y, t.x, t.y))
      back = damage(t, t.hp, u) + wobble
      back = u.hp if back > u.hp
      u.hp -= back
      if u.hp <= 0
        @board.remove_unit(u)
        @lost[u.owner] += 1
      end
    end
    @last = [t, hit, back]
    @winner = 3 - t.owner if @board.count_units(t.owner) == 0
    @winner = 3 - u.owner if @board.count_units(u.owner) == 0
    true
  end

  def capture(id, x, y)
    u = unit_to_act(id)
    return false if u.nil? || !can_stop?(u, reach(u), x, y) || !can_capture?(u, x, y)
    @board.move_unit(u, x, y)
    u.done = true
    left = @board.hold(x, y) - u.hp
    if left > 0
      @board.set_hold(x, y, left)
    else
      @winner = u.owner if @board.terrain(x, y).hq
      @board.set_owner(x, y, u.owner)
      @taken[u.owner] += 1
    end
    true
  end

  def build(x, y, kind_id)
    return false unless can_build?(x, y, kind_id)
    u = @board.add_unit(kind_id, x, y, @turn)
    u.done = true                 # a new unit waits for the next turn
    @made[@turn] += 1
    @funds[@turn] -= u.kind.cost
    true
  end

  def end_turn
    @turn = 3 - @turn
    @day += 1 if @turn == 1
    @funds[@turn] += @board.income_of(@turn)
    us = @board.units
    i = 0
    while i < us.size
      us[i].done = false
      i += 1
    end
    true
  end
end
