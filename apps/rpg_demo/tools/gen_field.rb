# Builds the rows of the field (48x40) with no straight edges: coasts, the
# range, rivers, lakes and forests shaped by smooth noise. Keeps the fixed
# places (castle, town, gates, bridges, cave, lair) where the events expect
# them. Ridges stand across the straight ways, so the way to each place
# winds, and leave a few dead ends. The ranges get big peaks and foothills,
# the grass patches of tufts, tall grass and flowers. Mends the forests to
# what make_maps can draw, routes the roads round what stands in their way,
# and checks that the gates cannot be walked round. Prints the rows (the
# part of scenario/src/maps/field.txt between its two --- lines) and, to
# stderr, how far the walks are:
#   ruby tools/gen_field.rb [SEED]     (the field was made with seed 7)
W, H = 48, 40
SEED = (ARGV[0] || 7).to_i
G = Array.new(H) { Array.new(W, ".") }
R = Random.new(SEED)
DIRS4 = [[1, 0], [-1, 0], [0, 1], [0, -1]].freeze

def inside?(x, y) = x.between?(0, W - 1) && y.between?(0, H - 1)
def put(x, y, c) = (G[y][x] = c if inside?(x, y))
def at(x, y) = inside?(x, y) ? G[y][x] : "~"
def each_cell = (0...H).each { |y| (0...W).each { |x| yield x, y } }

# smooth 1-D noise in 0..1: random knots every `step`, cosine between
def noise1(n, step, rnd = R)
  knots = Array.new(n / step + 2) { rnd.rand }
  (0...n).map do |i|
    k, f = i.divmod(step)
    t = (1 - Math.cos(Math::PI * f / step.to_f)) / 2
    knots[k] * (1 - t) + knots[k + 1] * t
  end
end

# smooth 2-D noise in 0..1, the same way on a grid of knots
def noise2(step, rnd)
  kw, kh = W / step + 2, H / step + 2
  knots = Array.new(kh) { Array.new(kw) { rnd.rand } }
  ease = ->(f) { (1 - Math.cos(Math::PI * f)) / 2 }
  Array.new(H) do |y|
    ky, fy = y.divmod(step)
    ty = ease[fy / step.to_f]
    Array.new(W) do |x|
      kx, fx = x.divmod(step)
      tx = ease[fx / step.to_f]
      a = knots[ky][kx] * (1 - tx) + knots[ky][kx + 1] * tx
      b = knots[ky + 1][kx] * (1 - tx) + knots[ky + 1][kx + 1] * tx
      a * (1 - ty) + b * ty
    end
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

# a ridge: peaks (and a few hills) along waypoints, bent by noise so it is
# not a straight line, now and then two squares thick. Squares joined only
# corner to corner still bar the way (the party walks in four directions).
def ridge(points, bend: 2.0, only: %w[. t T])
  rnd = Random.new(SEED * 1000 + points.flatten.sum)   # its own, so changing one ridge leaves the rest
  line = []
  points.each_cons(2) do |(ax, ay), (bx, by)|
    n = [(bx - ax).abs, (by - ay).abs].max
    wave = noise1(n + 2, 4, rnd)
    flat = (bx - ax).abs >= (by - ay).abs
    (0..n).each do |i|
      off = ((wave[i] - 0.5) * bend).round
      off = 0 if i.zero? || i == n
      x = ax + ((bx - ax) * i / n.to_f).round + (flat ? 0 : off)
      y = ay + ((by - ay) * i / n.to_f).round + (flat ? off : 0)
      # no holes: step from the last square until the two touch
      while (last = line.last) && ((x - last[0]).abs > 1 || (y - last[1]).abs > 1)
        line << [last[0] + (x <=> last[0]), last[1] + (y <=> last[1])]
      end
      line << [x, y]
      line << (flat ? [x, y + 1] : [x + 1, y]) if rnd.rand < 0.4
    end
  end
  line.each { |cx, cy| put(cx, cy, rnd.rand < 0.4 ? "a" : "A") if only.include?(at(cx, cy)) }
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

# --- ridges across the straight ways. A gap is cleared and kept clear of
# foothills: it is the way on.
KEEP = {}
def gap(x0, y0, x1, y1)
  (y0..y1).each { |y| (x0..x1).each { |x| KEEP[[x, y]] = true; put(x, y, ".") unless at(x, y) == "~" } }
end
# north of the pass: the way to the bridge goes east round a ridge first,
# then back west along the foot of the peaks
ridge([[20, 8], [25, 7], [30, 7]], bend: 1.0)
gap(31, 5, 33, 9)
(21..33).each { |x| put(x, 5, ".") if at(x, 5) == "a" }
(4..6).each { |y| (19..34).each { |x| KEEP[[x, y]] = true } }
# west of the bridge: the lair is reached round the south of a spur
ridge([[12, 3], [11, 5], [11, 7]], bend: 1.0)
gap(9, 8, 12, 9)
# below the pass: the castle's way up goes east round a line of hills
ridge([[19, 20], [22, 19], [28, 19]], bend: 1.0)
(17..18).each { |y| (21..31).each { |x| KEEP[[x, y]] = true; put(x, y, ".") if %w[A a].include?(at(x, y)) } }
gap(29, 17, 31, 20)
# from the lake down to the sea: the south of the middle is a dead end
ridge([[27, 28], [28, 32], [27, 37]])
# the east: from the highland's rim up towards the range, open at the top
ridge([[39, 24], [38, 21], [36, 19]])
gap(34, 17, 36, 18)
# over the western bridge: the way to the gate goes north round a ridge
ridge([[9, 26], [9, 22], [8, 19]], bend: 1.0)
gap(7, 17, 9, 18)
# a spur into the north-east woods: a hidden dead end behind it
ridge([[44, 3], [41, 6], [42, 9]])

# --- the fixed places
(24..25).each { |x| (19..20).each { |y| put(x, y, "C") } }
put(19, 25, "H"); put(5, 35, "P"); put(8, 3, "O"); put(23, 13, "G"); put(6, 26, "G")
put(13, 25, "["); put(14, 25, "]")
put(17, 5, "["); put(18, 5, "]")
(24..26).each { |y| put(12, y, y == 25 ? "," : at(12, y) == "~" ? "." : at(12, y)) }
# room round them: nothing stands in front of a door, a bridge or a gate
[[24, 21], [25, 21], [19, 24], [19, 26], [18, 25], [12, 25], [15, 25], [6, 25], [6, 27],
 [23, 12], [23, 14], [16, 5], [19, 5], [8, 4], [5, 34], [5, 36]].each do |x, y|
  put(x, y, ".") if %w[A a T t].include?(at(x, y))
end

# --- no puddles: water with fewer than two water neighbours dries up
2.times do
  (1...H - 1).each do |y|
    (1...W - 1).each do |x|
      next unless at(x, y) == "~"
      n = DIRS4.count { |dx, dy| %w[~ \[ \]].include?(at(x + dx, y + dy)) }
      put(x, y, ".") if n < 2
    end
  end
end

# --- the ranges: big peaks (2x2, B) inside them, some hills among the
# rest, foothills (hills that bar, mounds that are walked over) along their
# feet. Nothing is put on the pass, the valley or the room by the places.
(9..19).each { |y| (21..25).each { |x| KEEP[[x, y]] = true } }
VALLEY.each { |y, x| (x - 1..x + 2).each { |xx| KEEP[[xx, y]] = true } }
[[24, 21], [19, 24], [12, 25], [15, 25], [6, 25], [16, 5], [19, 5], [8, 4], [5, 34]].each do |px, py|
  (-1..1).each { |dy| (-1..1).each { |dx| KEEP[[px + dx, py + dy]] = true } }
end
cand = []
each_cell { |x, y| cand << [x, y] if [[0, 0], [1, 0], [0, 1], [1, 1]].all? { |dx, dy| at(x + dx, y + dy) == "A" } }
D = Random.new(SEED + 1)   # the ranges dressed, apart from what comes before
cand.shuffle(random: D).each do |x, y|
  next unless [[0, 0], [1, 0], [0, 1], [1, 1]].all? { |dx, dy| at(x + dx, y + dy) == "A" }
  next if (-1..2).any? { |dy| (-1..2).any? { |dx| at(x + dx, y + dy) == "B" } }
  next if D.rand < 0.5
  [[0, 0], [1, 0], [0, 1], [1, 1]].each { |dx, dy| put(x + dx, y + dy, "B") }
end
each_cell { |x, y| put(x, y, "a") if at(x, y) == "A" && D.rand < 0.2 }
foot = noise2(4, D)
near = ->(x, y, set) { DIRS4.any? { |dx, dy| set.include?(at(x + dx, y + dy)) } }
each_cell do |x, y|
  next unless at(x, y) == "." && !KEEP[[x, y]] && near[x, y, %w[A B]]
  f = foot[y][x]
  put(x, y, f > 0.6 && D.rand < 0.35 ? "a" : (D.rand < 0.35 ? "u" : "."))
end
each_cell do |x, y|
  next unless at(x, y) == "." && !KEEP[[x, y]] && near[x, y, %w[a u]]
  put(x, y, "u") if foot[y][x] > 0.45 && D.rand < 0.15
end

# --- mend the forests and the plateau: drop squares make_maps cannot draw
# (forest_tile's rules), until none
N_, E_, S_, W_ = 1, 2, 4, 8
def mend(own, to)
 loop do
  bad = []
  each_cell do |x, y|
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
  break if bad.empty?
  bad.each { |x, y| put(x, y, to) }
 end
end
mend("T", ".")
mend("p", ".")

# --- walking: what is walked on, the shortest walks
WALK = %w[. : ; * u , T G \[ \] H C O P ' ) Y F & ( _]
EXITS = %w[H C P O Y]   # the exits lead off the map
def reach(from, shut)
  seen = { from => true }
  todo = [from]
  until todo.empty?
    x, y = todo.pop
    DIRS4.each do |dx, dy|
      n = [x + dx, y + dy]
      next if seen[n] || !WALK.include?(at(*n)) || shut.include?(n)
      seen[n] = true
      todo << n unless EXITS.include?(at(*n))
    end
  end
  seen
end

# steps from `from` to every square (breadth first; exits are not walked through)
def steps(from)
  dist = { from => 0 }
  todo = [from]
  until todo.empty?
    x, y = todo.shift
    DIRS4.each do |dx, dy|
      n = [x + dx, y + dy]
      next if dist[n] || !WALK.include?(at(*n))
      dist[n] = dist[[x, y]] + 1
      todo << n unless EXITS.include?(at(*n))
    end
  end
  dist
end


# the plateau: its top (every neighbour plateau) is walked on, the rest is
# cliff; the stairs up the eastern face, nearest the middle row
cells = []
each_cell { |x, y| cells << [x, y] if at(x, y) == "p" }
around = [-1, 0, 1].product([-1, 0, 1])
top = cells.select { |x, y| around.all? { |dx, dy| at(x + dx, y + dy) == "p" } }
cells.each { |x, y| put(x, y, "^") }
top.each { |x, y| put(x, y, "'") }
face = cells.select do |x, y|
  %w[. u].include?(at(x + 1, y)) && at(x - 1, y) == "'" && at(x, y - 1) == "^" && at(x, y + 1) == "^" &&
    at(x - 1, y - 1) != "." && at(x - 1, y + 1) != "."
end
abort "no eastern face for the stairs" if face.empty?
sx, sy = face.min_by { |x, y| (y - 31).abs }
put(sx, sy, ")")
put(sx + 1, sy, ".")

# the upper step: a smaller plateau on the top, a square of the lower top
# left all round it. Its rim is cliff (%), its top (&) is walked on, and
# the tower stands there
inner = top.select { |x, y| around.all? { |dx, dy| at(x + dx, y + dy) == "'" } }
blob(36, 29, 3, "q", wobble: 0.2, only: ["'"])
each_cell { |x, y| put(x, y, "'") if at(x, y) == "q" && !inner.include?([x, y]) }
# no notches one square wide: they would cut into its top
2.times do
  each_cell do |x, y|
    next unless at(x, y) == "'" && inner.include?([x, y])
    put(x, y, "q") if (at(x - 1, y) == "q" && at(x + 1, y) == "q") || (at(x, y - 1) == "q" && at(x, y + 1) == "q")
  end
end
mend("q", "'")
up = []
each_cell { |x, y| up << [x, y] if at(x, y) == "q" }
utop = up.select { |x, y| around.all? { |dx, dy| at(x + dx, y + dy) == "q" } }
abort "the upper step has too small a top (#{utop.size})" if utop.size < 4
up.each { |x, y| put(x, y, "%") }
utop.each { |x, y| put(x, y, "&") }
ucx = utop.sum(&:first) / utop.size.to_f
TOWER = utop.select { |x, y| utop.include?([x, y + 1]) }.min_by { |x, y| [y, (x - ucx).abs] }
put(TOWER[0], TOWER[1], "Y"); put(TOWER[0], TOWER[1] + 1, "Y")

# a line of hills from the upper step down to the rim bars the short way
# round its south; woods on the lower top
hx = 37
hy = (0...H).select { |y| %w[% &].include?(at(hx, y)) }.max + 1
bend = [0, 1, 1, 0, -1, 0]   # bent a little, not a straight file of hills
k = 0
while at(hx + bend[k % 6], hy) == "'"
  put(hx + bend[k % 6], hy, "b")
  hy += 1
  k += 1
end
blob(40, 34, 2, "F", only: ["'"]); blob(41, 27, 2, "F", only: ["'"]); blob(33, 33, 2, "F", only: ["'"])
mend("F", "'")

# the upper stairs: on its west face (() or its south face (_), where the
# walk from the lower stairs is longest
ways = up.filter_map do |x, y|
  if at(x - 1, y) == "'" && at(x + 1, y) == "&" && at(x, y - 1) == "%" && at(x, y + 1) == "%"
    [x, y, "(", [x - 1, y]]
  elsif at(x, y + 1) == "'" && at(x, y - 1) == "&" && at(x - 1, y) == "%" && at(x + 1, y) == "%"
    [x, y, "_", [x, y + 1]]
  end
end
low = steps([sx, sy])
ux, uy, uc, = ways.select { |*, foot| low[foot] }.max_by { |*, foot| low[foot] } || abort("no upper stairs")
put(ux, uy, uc)

# --- the roads, routed round what stands in the way: grass is cheap, a
# mound dearer, a wood dearest (cheapest walk by Dijkstra, small enough to
# do with a sorted list)
def route(a, b)
  cost = { "," => 1, "." => 2, "u" => 4, "T" => 7, "[" => 1, "]" => 1, "G" => 1 }
  best = { a => 0 }
  back = {}
  todo = [[0, a]]
  until todo.empty?
    d, c = todo.shift
    break if c == b
    next if d > best[c]
    DIRS4.each do |dx, dy|
      n = [c[0] + dx, c[1] + dy]
      step = cost[at(*n)]
      next unless step
      nd = d + step
      next if best[n] && best[n] <= nd
      best[n] = nd
      back[n] = c
      i = todo.bsearch_index { |e| e[0] > nd } || todo.size
      todo.insert(i, [nd, n])
    end
  end
  (warn G.map(&:join); abort "no road from #{a} to #{b}") unless back[b] || a == b
  way = [b]
  way << back[way.last] while way.last != a
  way.reverse
end
def road(a, b)
  route(a, b).each { |x, y| put(x, y, ",") if %w[. u T].include?(at(x, y)) }
end
road([24, 21], [19, 24])                  # the castle to the town
road([18, 25], [15, 25])                  # the town to the western bridge
road([12, 25], [6, 25])                   # over the bridge to the gate, round the ridge
last = VALLEY.keys.select { |y| at(VALLEY[y] - 1, y) != "." }.max
(27..last).each { |y| put(VALLEY[y], y, ",") }
road([VALLEY[last], last], [6, 34])       # down the valley to the cave
road([16, 5], [8, 4])                     # the northern bridge to the lair
road([23, 14], [23, 16]); road([23, 9], [23, 12])   # the pass
mend("T", ".")

# --- single trees on open grass, away from the roads
E = Random.new(SEED + 2)   # the trees and the grass
45.times do
  x, y = E.rand(W), E.rand(H)
  next unless at(x, y) == "."
  next if DIRS4.any? { |dx, dy| %w[, G C H P O \[ \]].include?(at(x + dx, y + dy)) }
  put(x, y, "t")
end

# --- the grass: patches of tufts (:), tall grass (;) and flowers (*)
tuft, tall, flower = noise2(5, E), noise2(6, E), noise2(4, E)
each_cell do |x, y|
  next unless at(x, y) == "."
  c = if flower[y][x] > 0.74 && E.rand < 0.7 then "*"
      elsif tall[y][x] > 0.66 && E.rand < 0.8 then ";"
      elsif tuft[y][x] > 0.5 && E.rand < 0.75 then ":"
      end
  put(x, y, c) if c
end

# --- what the dead ends hold: chests ($, { on the highland), signs (!) and
# old stones (@), and the hidden places the stones speak of (nothing is put
# there; scenario/events/field.rb has them all). Each must stand on open
# ground the party can reach.
THINGS = [[20, 38, "$"], [3, 37, "$"], [39, 34, "{"], [17, 28, "!"], [45, 37, "!"],
          [29, 28, "@"], [45, 6, "@"], [3, 3, "@"], [2, 11, "@"]]
HIDDEN = [[45, 11], [1, 3], [43, 38]]
OPEN = %w[. : ; * u ']
(THINGS.map { |x, y, _| [x, y] } + HIDDEN).each do |x, y|
  abort "(#{x}, #{y}) is #{at(x, y).inspect}, not open ground" unless OPEN.include?(at(x, y))
end
THINGS.each { |x, y, c| put(x, y, c) }

# --- checks: the gates cannot be walked round, everything is reached
BAD = []
west, north = [6, 26], [23, 13]
s = reach([24, 21], [west, north])
BAD << "the cave is reachable past the gate" if s[[5, 35]]
BAD << "the lair is reachable past the gate" if s[[8, 3]]
BAD << "the town is not reachable" unless s[[19, 25]]
BAD << "the castle is not reachable" unless s[[24, 20]]
BAD << "the tower is not reachable" unless s[[TOWER[0], TOWER[1] + 1]]
warn "the tower (#{TOWER[0]}, #{TOWER[1]}), the stairs (#{sx}, #{sy})"
s = reach([24, 21], [north])
BAD << "the cave is not reachable" unless s[[5, 35]]
BAD << "the lair is reachable without the north gate" if s[[8, 3]]
s = reach([24, 21], [])
BAD << "the lair is not reachable" unless s[[8, 3]]
THINGS.each do |x, y, c|
  BAD << "the #{c} at (#{x}, #{y}) cannot be reached" unless DIRS4.any? { |dx, dy| s[[x + dx, y + dy]] }
end
HIDDEN.each { |x, y| BAD << "the hidden place (#{x}, #{y}) cannot be reached" unless s[[x, y]] }
%w[[17,5] [18,5] [13,25] [14,25]].each do |b|
  x, y = b.delete("[]").split(",").map(&:to_i)
  BAD << "bridge #{b} not over water" unless at(x, y - 1) == "~" && at(x, y + 1) == "~"
end
# how far each walk is, against the squares between (as the crow flies)
{
  "castle -> town" => [[24, 21], [19, 24]],
  "castle -> western gate" => [[24, 21], [6, 25]],
  "castle -> pass" => [[24, 21], [23, 14]],
  "castle -> highland stairs" => [[24, 21], [sx + 1, sy]],
  "stairs -> tower" => [[sx, sy], [TOWER[0], TOWER[1] + 1]],
  "pass -> lair" => [[23, 12], [8, 3]],
  "gate -> cave" => [[6, 27], [5, 35]]
}.each do |name, (a, b)|
  d = steps(a)[b]
  crow = (a[0] - b[0]).abs + (a[1] - b[1]).abs
  warn format("%-26s %3s steps (%2d straight, x%.1f)", name, d || "--", crow, d ? d.to_f / crow : 0)
end
# dead ends: walked squares with one way on, off the roads
ends = []
each_cell do |x, y|
  next unless %w[. : ; * u T t].include?(at(x, y)) && WALK.include?(at(x, y))
  ends << [x, y] if DIRS4.count { |dx, dy| WALK.include?(at(x + dx, y + dy)) } == 1
end
warn "dead-end squares: #{ends.size}"

abort BAD.join("\n") unless BAD.empty?
puts G.map(&:join)
