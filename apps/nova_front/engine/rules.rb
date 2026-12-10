# nova_front engine: the rules. Every change to the board is a command:
#
#   [:move, unit_id, x, y]   the unit goes to x, y and waits (its turn is spent)
#   [:end_turn]              the other army's turn begins
#
# The screen, the CPU and (later) a player over the network only make
# commands; apply checks one and carries it out. Draws nothing.
class NfRules
  DX = [0, 1, 0, -1]
  DY = [-1, 0, 1, 0]

  attr_reader :board, :turn, :day

  def initialize(board)
    @board = board
    @turn = 1      # 1 red, 2 blue
    @day = 1
  end

  # How far unit u can go this turn: an Array, one entry per cell (y * w + x),
  # the cost of the cheapest way there, or -1 where it cannot go. It passes
  # its own army's units but not the other army's.
  def reach(u)
    b = @board
    w = b.w
    cost = Array.new(w * b.h, -1)
    start = u.y * w + u.x
    cost[start] = 0
    way = u.kind.way
    limit = u.kind.move
    queue = [start]
    qi = 0
    while qi < queue.size
      c = queue[qi]
      qi += 1
      cx = c % w
      cy = c / w
      d = 0
      while d < 4
        nx = cx + DX[d]
        ny = cy + DY[d]
        if b.inside?(nx, ny)
          step = b.terrain(nx, ny).move[way]
          other = b.unit_at(nx, ny)
          if step && (other.nil? || other.owner == u.owner)
            n = ny * w + nx
            nc = cost[c] + step
            if nc <= limit && (cost[n] < 0 || nc < cost[n])
              cost[n] = nc
              queue << n
            end
          end
        end
        d += 1
      end
    end
    cost
  end

  # Can u end its move at x, y? reach: what reach(u) gave.
  def can_stop?(u, reach, x, y)
    return false unless @board.inside?(x, y)
    return false if reach[y * @board.w + x] < 0
    other = @board.unit_at(x, y)
    other.nil? || other.id == u.id
  end

  # Carries out a command. True if it was allowed and done.
  def apply(cmd)
    case cmd[0]
    when :move then move(cmd[1], cmd[2], cmd[3])
    when :end_turn then end_turn
    else false
    end
  end

  private

  def move(id, x, y)
    u = @board.unit(id)
    return false if u.nil? || u.owner != @turn || u.done
    return false unless can_stop?(u, reach(u), x, y)
    @board.move_unit(u, x, y)
    u.done = true
    true
  end

  def end_turn
    @turn = 3 - @turn
    @day += 1 if @turn == 1
    us = @board.units
    i = 0
    while i < us.size
      us[i].done = false
      i += 1
    end
    true
  end
end
