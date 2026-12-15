# Builds the rows of the field (48x40) with no straight edges: coasts, the
# range, rivers, lakes and forests shaped by smooth noise. Keeps the fixed
# places (castle, town, gates, bridges, cave, lair) where the events expect
# them, mends the forests to what make_maps can draw, and checks that the
# gates cannot be walked round. Prints the rows (the part of
# scenario/src/maps/field.txt between its two --- lines):
#   ruby tools/gen_field.rb [SEED]     (the field was made with seed 7)
W, H = 48, 40
SEED = (ARGV[0] || 7).to_i
G = Array.new(H) { Array.new(W, ".") }
R = Random.new(SEED)

def inside?(x, y) = x.between?(0, W - 1) && y.between?(0, H - 1)
def put(x, y, c) = (G[y][x] = c if inside?(x, y))
def at(x, y) = inside?(x, y) ? G[y][x] : "~"

# smooth 1-D noise in 0..1: random knots every `step`, cosine between
def noise1(n, step, rnd = R)
  knots = Array.new(n / step + 2) { rnd.rand }
  (0...n).map do |i|
    k, f = i.divmod(step)
    t = (1 - Math.cos(Math::PI * f / step.to_f)) / 2
    knots[k] * (1 - t) + knots[k + 1] * t
  end
end

# a blob: squares within radius r(angle) of (cx, cy)
def blob(cx, cy, r, c, wobble: 0.35, only: (c == "T" ? %w[. : t a] : nil))
  ks = Array.new(9) { 1 - wobble + R.rand * wobble * 2 }
  (cy - r - 2..cy + r + 2).each do |y|
    (cx - r - 2..cx + r + 2).each do |x|
      dx, dy = x - cx, (y - cy) * 1.1
      a = (Math.atan2(dy, dx) + Math::PI) / (2 * Math::PI) * 8
      i, f = a.floor % 8, a - a.floor
      rr = r * (ks[i] * (1 - f) + ks[i + 1] * f)
      next unless Math.hypot(dx, dy) <= rr
      next if only && !only.include?(at(x, y))
      put(x, y, c)
    end
  end
end

# a road through waypoints: straight runs broken into short steps
def road(points, c = ",")
  points.each_cons(2) do |(ax, ay), (bx, by)|
    x, y = ax, ay
    put(x, y, c)
    until x == bx && y == by
      if x != bx && (y == by || (R.rand < 0.5))
        x += bx <=> x
      else
        y += by <=> y
      end
      put(x, y, c)
    end
  end
end

# --- the sea: ragged coasts
top = noise1(W, 6).map { |v| 1 + (v * 1.4).floor }
bot = noise1(W, 5).map { |v| 1 + (v * 2.6).floor }
lef = noise1(H, 5).map { |v| 1 + (v * 1.8).floor }
rig = noise1(H, 4).map { |v| 1 + (v * 3.4).floor }
(0...W).each { |x| (0...top[x]).each { |y| put(x, y, "~") }; (0...bot[x]).each { |y| put(x, H - 1 - y, "~") } }
(0...H).each { |y| (0...lef[y]).each { |x| put(x, y, "~") }; (0...rig[y]).each { |x| put(W - 1 - x, y, "~") } }
[[0, 0], [W - 1, 0], [0, H - 1], [W - 1, H - 1]].each { |cx, cy| blob(cx, cy, 3, "~") }

# --- the northern peaks, the lair at their foot
pk = noise1(W, 4)
(1...W - 1).each do |x|
  d = 2 + (pk[x] * 2.99).floor
  d = 2 if x.between?(6, 10)
  (1..d).each { |y| put(x, y, "A") unless at(x, y) == "~" }
  put(x, d + 1, "a") if pk[x] > 0.4 && R.rand < 0.7 && !x.between?(6, 10)
end

# --- the range from sea to sea, one pass at x 22..24
rc = noise1(W, 7)
rh = noise1(W, 5)
(1...W - 1).each do |x|
  t = 10 + (rc[x] * 2.99).floor            # top 10..12
  b = 14 + (rh[x] * 3.99).floor            # bottom 14..17
  (t..b).each { |y| put(x, y, "A") unless at(x, y) == "~" && (x < 2 || x > W - 3) }
  put(x, t - 1, "a") if rh[(x * 3) % W] > 0.4 && R.rand < 0.75
  put(x, b + 1, "a") if rc[(x * 5) % W] > 0.4 && R.rand < 0.75
end
(9..18).each { |y| (22..24).each { |x| put(x, y, ".") if at(x, y) == "A" || at(x, y) == "a" } }
(11..15).each { |y| put(21, y, "A"); put(25, y, "A") }
put(21, 10, "a"); put(25, 16, "a"); put(21, 16, "a")
put(22, 13, "-"); put(23, 13, "G"); put(24, 13, "-")

# --- the north: a stream from the peaks into a tarn, woods
sx = noise1(12, 3)
(3..8).each do |y|
  x = y.between?(4, 6) ? 17 : 16 + (sx[y] * 2.99).floor
  put(x, y, "~"); put(x + 1, y, "~")
end
# keep the stream joined (a shift of one square a row at most)
blob(17, 9, 3, "~", wobble: 0.3)
blob(4, 7, 3, "T"); blob(11, 8, 3, "T"); blob(28, 6, 3, "T"); blob(38, 6, 3, "T")
blob(43, 8, 3, "T"); blob(32, 9, 3, "T")

# --- the western river, x 13..14 at the bridge (row 25)
rx = noise1(H, 6)
prev = nil
(14..H - 1).each do |y|
  next if at(12, y) == "A" && at(16, y) == "A" && y < 17 && at(13, y + 1) == "A"
  x = 12 + (rx[y] * 3.99).floor             # 12..15
  x = 13 if y.between?(23, 27)
  x = prev + (x <=> prev) if prev && (x - prev).abs > 1
  prev = x
  put(x, y, "~"); put(x + 1, y, "~")
end

# --- the south-west: peaks round a winding valley down to the cave
sw = noise1(W, 3)
(1..15).each do |x|
  edge = 30 + (sw[x] * 3.99).floor       # 30..33
  (26..edge).each do |y|
    next if at(x, y) == "~"
    break if (x > 8 && (at(x, y) == "~" || at(x - 1, y) == "~"))
    put(x, y, "A")
  end
end
(1..3).each { |x| put(x, 25, "a") if R.rand < 0.6 && at(x, 25) == "." }
(1..2).each { |x| put(x, 24, "a") if R.rand < 0.4 && at(x, 24) == "." }
vx = noise1(H, 4)
v = 6
VALLEY = {}
(27..34).each do |y|
  w = 5 + (vx[y] * 2.99).floor            # 5..7
  w = 6 if y == 27
  v += w <=> v
  [v, v + 1].each { |x| put(x, y, ".") }
  VALLEY[y] = v
  put(v - 1, y, "a") if at(v - 1, y) == "A" && vx[y + 3] > 0.4
  put(v + 2, y, "a") if at(v + 2, y) == "A" && vx[y + 5] > 0.4
end
(1..4).each { |x| put(x, 26, "a") unless at(x, 26) == "~" }
(8..12).each { |x| put(x, 26, "a") unless at(x, 26) == "~" }
put(5, 26, "-"); put(6, 26, "G"); put(7, 26, "-")
blob(5, 36, 2, ".", only: %w[A a])

# --- the south-east: a highland (a plateau ringed by cliffs) with the
# watchtower on top; the lake keeps the party off its western side, the
# stairs are up its eastern face, so the way goes round it
blob(37, 30, 7, "p", wobble: 0.22, only: %w[. : t])
blob(27, 24, 3, "~", wobble: 0.3); blob(30, 21, 2, "~")

# --- the middle: woods
blob(18, 18, 3, "T"); blob(31, 19, 3, "T"); blob(42, 19, 3, "T")
blob(18, 33, 3, "T"); blob(27, 34, 3, "T")
blob(23, 28, 3, "T"); blob(4, 19, 3, "T"); blob(9, 21, 3, "T"); blob(10, 36, 3, "T")

# --- the roads
road([[23, 11], [22, 9], [21, 6], [19, 5]])
put(17, 5, "["); put(18, 5, "]")
road([[16, 5], [13, 4], [9, 4], [8, 4]])
road([[23, 14], [23, 16], [22, 18], [23, 21]])
road([[24, 21], [25, 21]])
road([[23, 22], [21, 23], [19, 24]])
road([[18, 25], [17, 24], [16, 25], [15, 25]])
road([[12, 25], [10, 24], [7, 25], [6, 25]])
last = VALLEY.keys.select { |y| at(VALLEY[y] - 1, y) != "." }.max
(27..last).each { |y| put(VALLEY[y], y, ",") }
road([[VALLEY[last], last], [6, 35]])

# --- the fixed places
(24..25).each { |x| (19..20).each { |y| put(x, y, "C") } }
put(19, 25, "H"); put(5, 35, "P"); put(8, 3, "O"); put(23, 13, "G"); put(6, 26, "G")
put(13, 25, "["); put(14, 25, "]")
(24..26).each { |y| put(12, y, y == 25 ? "," : at(12, y) == "~" ? "." : at(12, y)) }

# --- no puddles: water with fewer than two water neighbours dries up
2.times do
  (1...H - 1).each do |y|
    (1...W - 1).each do |x|
      next unless at(x, y) == "~"
      n = [[1, 0], [-1, 0], [0, 1], [0, -1]].count { |dx, dy| %w[~ \[ \]].include?(at(x + dx, y + dy)) }
      put(x, y, ".") if n < 2
    end
  end
end

# --- a few hills among the peaks, so the ranges are not one pattern
(0...H).each { |y| (0...W).each { |x| put(x, y, "a") if at(x, y) == "A" && R.rand < 0.12 } }

# --- single trees and flowers on open grass, away from the roads
60.times do
  x, y = R.rand(W), R.rand(H)
  next unless at(x, y) == "."
  next if [[1, 0], [-1, 0], [0, 1], [0, -1]].any? { |dx, dy| %w[, G C H P O].include?(at(x + dx, y + dy)) }
  put(x, y, R.rand < 0.5 ? "t" : ":")
end

# --- mend the forests and the plateau: drop squares make_maps cannot draw
# (forest_tile's rules), until none
N_, E_, S_, W_ = 1, 2, 4, 8
def mend(own, to)
 loop do
  bad = []
  (0...H).each do |y|
    (0...W).each do |x|
      next unless at(x, y) == own
      t = ->(dx, dy) { at(x + dx, y + dy) == own }
      m = (t[0, -1] ? N_ : 0) | (t[1, 0] ? E_ : 0) | (t[0, 1] ? S_ : 0) | (t[-1, 0] ? W_ : 0)
      ok = (m & (N_ | S_)) != 0 && (m & (E_ | W_)) != 0
      if ok
        miss = []
        miss << :ne if t[0, -1] && t[1, 0] && !t[1, -1]
        miss << :se if t[0, 1] && t[1, 0] && !t[1, 1]
        miss << :sw if t[0, 1] && t[-1, 0] && !t[-1, 1]
        miss << :nw if t[0, -1] && t[-1, 0] && !t[-1, -1]
        ok = m == 15 ? (miss.size <= 1 || miss.sort == %i[nw se] || miss.sort == %i[ne sw]) : miss.empty?
      end
      bad << [x, y] unless ok
    end
  end
  break if bad.empty?
  bad.each { |x, y| put(x, y, to) }
 end
end
mend("T", ".")
mend("p", ".")

# the plateau: its top (every neighbour plateau) is walked on, the rest is
# cliff; the stairs up the eastern face, nearest the middle row; the tower
# on the top, as far west as it goes
cells = (0...H).flat_map { |y| (0...W).map { |x| [x, y] } }.select { |x, y| at(x, y) == "p" }
top = cells.select { |x, y| [-1, 0, 1].product([-1, 0, 1]).all? { |dx, dy| at(x + dx, y + dy) == "p" } }
cells.each { |x, y| put(x, y, "^") }
top.each { |x, y| put(x, y, "'") }
face = cells.select do |x, y|
  at(x + 1, y) == "." && at(x - 1, y) == "'" && at(x, y - 1) == "^" && at(x, y + 1) == "^" &&
    at(x - 1, y - 1) != "." && at(x - 1, y + 1) != "."
end
abort "no eastern face for the stairs" if face.empty?
sx, sy = face.min_by { |x, y| (y - 31).abs }
put(sx, sy, ")")
TOWER = top.select { |x, y| top.include?([x, y + 1]) }.min_by { |x, y| [x, y] }
put(TOWER[0], TOWER[1], "Y"); put(TOWER[0], TOWER[1] + 1, "Y")
# woods and a ridge of hills up there: the way to the tower winds
blob(39, 33, 3, "F", only: ["'"]); blob(35, 26, 3, "F", only: ["'"])
mend("F", "'")
[[37, 29], [38, 29], [39, 29], [39, 30], [36, 31], [35, 31], [40, 34], [41, 33]].each do |x, y|
  put(x, y, "b") if at(x, y) == "'"
end

# --- the gates cannot be walked round
WALK = %w[. : , T G \[ \] H C O P ' ) Y F]
def reach(from, shut)
  seen = { from => true }
  todo = [from]
  until todo.empty?
    x, y = todo.pop
    [[1, 0], [-1, 0], [0, 1], [0, -1]].each do |dx, dy|
      n = [x + dx, y + dy]
      next if seen[n] || !WALK.include?(at(*n)) || shut.include?(n)
      seen[n] = true
      todo << n unless %w[H C P O Y].include?(at(*n))   # the exits lead off the map
    end
  end
  seen
end
west, north = [6, 26], [23, 13]
s = reach([23, 22], [west, north])
warn "the cave is reachable past the gate" if s[[5, 35]]
warn "the lair is reachable past the gate" if s[[8, 3]]
warn "the town is not reachable" unless s[[19, 25]]
warn "the castle is not reachable" unless s[[24, 20]]
warn "the tower is not reachable" unless s[[TOWER[0], TOWER[1] + 1]]
warn "the tower (#{TOWER[0]}, #{TOWER[1]}), the stairs (#{sx}, #{sy})"
s = reach([23, 22], [north])
warn "the cave is not reachable" unless s[[5, 35]]
warn "the lair is reachable without the north gate" if s[[8, 3]]
s = reach([23, 22], [])
warn "the lair is not reachable" unless s[[8, 3]]
%w[[17,5] [18,5] [13,25] [14,25]].each do |b|
  x, y = b.delete("[]").split(",").map(&:to_i)
  warn "bridge #{b} not over water" unless at(x, y - 1) == "~" && at(x, y + 1) == "~"
end

puts G.map(&:join)
