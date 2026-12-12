# PC test of the board, the camera and the rules.
#   ruby apps/nova_front/doc/tools/test_board.rb
require "json"
ROOT = File.expand_path("../..", __dir__) + "/"
load ROOT + "engine/json.rb"
load ROOT + "engine/board.rb"
load ROOT + "engine/rules.rb"
load ROOT + "engine/ai.rb"

def check(what, ok) = ok ? nil : abort("FAIL: #{what}")

texts = %w[data/terrain.json data/units.json maps/m01.json].map { |n| File.read(ROOT + n) }
texts.each { |t| check("NfJson reads like JSON.parse", NfJson.parse(t) == JSON.parse(t)) }
ter, uni, map = texts.map { |t| NfJson.parse(t) }
fresh = -> { NfBoard.new(ter, uni, map) }

b = fresh.()
check("size", b.w == 32 && b.h == 20)
check("HQ red at 4,1", b.terrain(4, 1).name == "司令部" && b.owner(4, 1) == 1 && b.tile(4, 1) == 10)
check("HQ blue at 28,1", b.owner(28, 1) == 2 && b.tile(28, 1) == 11)
check("neutral city", b.terrain(8, 1).ch == "c" && b.tile(8, 1) == 4)
check("road joins HQ and road", b.tile(5, 1) == 16 + 2 + 8)
check("lava joins the edge", b.tile(16, 0) == 32 + 1 + 4)
check("road across the lava", b.terrain(16, 7).ch == "=" && b.tile(16, 7) == 16 + 2 + 8)
check("inside?", b.inside?(0, 0) && b.inside?(31, 19) && !b.inside?(32, 0) && !b.inside?(0, -1))
check("hq_of", b.hq_of(1) == [4, 1] && b.hq_of(2) == [28, 1])
check("14 units", b.units.size == 14)
inf = b.unit_at(5, 2)
check("red infantry at 5,2", inf.kind.name == "歩兵" && inf.owner == 1 && inf.hp == 100)

bad = JSON.parse(texts[2])
bad["rows"][3] = bad["rows"][3] + "."
begin
  NfBoard.new(ter, uni, bad)
  abort "FAIL: a ragged map was taken"
rescue ArgumentError
end

# --- reach
r = NfRules.new(b)
w = b.w
at = ->(re, x, y) { re[y * w + x] }
re = r.reach(inf)
check("infantry: 3 steps on plain", at.(re, 8, 2) == 3 && at.(re, 9, 2) == -1)
check("infantry: own cell 0", at.(re, 5, 2) == 0)
# tread can't enter lava; hover can (cost 2)
rail = b.unit_at(4, 8)
check("tread stays off lava", r.reach(rail).each_with_index.none? { |c, i| c >= 0 && b.terrain(i % w, i / w).ch == "~" })
scout = b.unit_at(7, 4)
rs = r.reach(scout)
b3 = fresh.()
near = b3.add_unit("scout", 14, 11, 1)
check("hover crosses lava (cost 2)", at.(NfRules.new(b3).reach(near), 16, 11) == 3)
check("hover never on peaks", rs.each_with_index.none? { |c, i| c >= 0 && b.terrain(i % w, i / w).ch == "m" })
# friendly units can be passed, not stopped on
exo = b.unit_at(6, 3)
check("cannot stop on a friend", !r.can_stop?(scout, rs, 6, 3) && at.(rs, 6, 3) >= 0)
check("can stop on itself", r.can_stop?(scout, rs, 7, 4))

# an enemy blocks: put a blue unit next to the red infantry
b2 = fresh.()
r2 = NfRules.new(b2)
i2 = b2.unit_at(5, 2)
b2.add_unit("exo", 6, 2, 2)
check("enemy blocks", r2.reach(i2)[2 * w + 6] == -1 && r2.reach(i2)[2 * w + 7] != 2)

# --- commands
check("move ok", r.apply([:move, inf.id, 7, 2]) && b.unit_at(7, 2) == inf && b.unit_at(5, 2).nil? && inf.done)
check("no second move", !r.apply([:move, inf.id, 8, 2]))
check("not blue's units on red's turn", !r.apply([:move, b.unit_at(26, 2).id, 25, 2]))
check("too far refused", !r.apply([:move, exo.id, 6, 9]))
check("end turn", r.apply([:end_turn]) && r.turn == 2 && r.day == 1 && !inf.done)
check("blue moves", r.apply([:move, b.unit_at(26, 2).id, 25, 2]))
check("day 2 after blue", r.apply([:end_turn]) && r.turn == 1 && r.day == 2)
check("unknown command", !r.apply([:fly]))

# --- combat. A small arena: a fresh board with the map's units taken off.
arena = lambda do
  bd = fresh.()
  bd.units.dup.each { |u| bd.remove_unit(u) }
  [bd, NfRules.new(bd)]
end

bd, ru = arena.()
check("arena is empty", bd.units.empty? && bd.unit_at(5, 2).nil?)
# row 11 is bare ground (defence 1) from x = 9 to 15
check("row 11 is bare", (9..15).all? { |x| bd.terrain(x, 11).ch == "." })
tank = bd.add_unit("tank", 10, 11, 1)
foe = bd.add_unit("infantry", 12, 11, 2)
check("target only when adjacent", ru.targets(tank, 10, 11).empty? && ru.targets(tank, 11, 11) == [foe])
f = ru.forecast(tank, 11, 11, foe)
# 75 * 100 * (10 - 1) / 1000 = 67, +0..4 -> 67..71; back: infantry vs tank from 33..29 health, 5 * hp * 9 / 1000
check("forecast hit 67-71", f[0] == 67 && f[1] == 71)
check("forecast back", f[2] == 5 * 29 * 9 / 1000 && f[3] == 5 * 33 * 9 / 1000 + 4)
check("attack ok", ru.apply([:attack, tank.id, 11, 11, foe.id]))
hit, back = ru.last[1], ru.last[2]
check("hit in the forecast", hit.between?(f[0], f[1]) && foe.hp == 100 - hit)
check("back in the forecast", back.between?(f[2], f[3]) && tank.hp == 100 - back)
check("attacker moved and is done", bd.unit_at(11, 11) == tank && tank.done)
check("no second attack", !ru.apply([:attack, tank.id, 11, 11, foe.id]))

# the same commands give the same battle
bd2, ru2 = arena.()
t2 = bd2.add_unit("tank", 10, 11, 1)
f2 = bd2.add_unit("infantry", 12, 11, 2)
ru2.apply([:attack, t2.id, 11, 11, f2.id])
check("same seed, same result", f2.hp == foe.hp && t2.hp == tank.hp)

# terrain shields: a foe on a peak (defence 4) at 2,12, shot from 1,12
bd, ru = arena.()
check("1,12 bare, 2,12 a peak", bd.terrain(1, 12).ch == "." && bd.terrain(2, 12).ch == "m")
s = bd.add_unit("tank", 1, 12, 1)
peak_foe = bd.add_unit("infantry", 2, 12, 2)
check("peak shields", ru.forecast(s, 1, 12, peak_foe)[0] == 75 * 10 * 6 / 100)

# a kill: no answer, the target leaves the board
bd, ru = arena.()
k = bd.add_unit("tank", 10, 11, 1)
weak = bd.add_unit("scout", 11, 11, 2)
weak.hp = 20
check("kill", ru.apply([:attack, k.id, 10, 11, weak.id]) && bd.unit_at(11, 11).nil? &&
      bd.units.none? { |u| u.id == weak.id } && ru.last[2].nil? && k.hp == 100)

# the railgun: 2-3 cells, not after moving, never answered, never answers
bd, ru = arena.()
rg = bd.add_unit("railgun", 10, 11, 1)
near = bd.add_unit("infantry", 11, 11, 2)
mid = bd.add_unit("infantry", 12, 11, 2)
far = bd.add_unit("tank", 10, 8, 2)
tg = ru.targets(rg, 10, 11)
check("railgun reaches 2-3, not 1", tg.include?(mid) && tg.include?(far) && !tg.include?(near))
check("railgun can't shoot after moving", ru.targets(rg, 10, 10).empty?)
check("railgun is not answered", ru.forecast(rg, 10, 11, far)[2].nil?)
check("railgun shoots", ru.apply([:attack, rg.id, 10, 11, mid.id]) && rg.hp == 100)
ru.apply([:end_turn])
check("the railgun does not answer", ru.forecast(near, 11, 11, rg)[2].nil?)

# the carrier can't shoot at all
bd, ru = arena.()
cr = bd.add_unit("carrier", 10, 11, 1)
bd.add_unit("infantry", 11, 11, 2)
check("carrier has no targets", ru.targets(cr, 10, 11).empty?)

# --- wobble: no seed gets stuck (65536 was a fixed point of the generator)
[1, 65535, 65536, 131072].each do |sd|
  rl = NfRules.new(fresh.(), sd)
  seen = Array.new(5, false)
  40.times { seen[rl.send(:wobble)] = true }
  check("seed #{sd}: wobble takes every value", seen.all?)
end

# --- air: flies over lava and peaks, no ground cover, only some can hit it
bd, ru = arena.()
dr = bd.add_unit("drone", 1, 12, 1)
check("drone crosses a peak", ru.reach(dr)[12 * bd.w + 2] >= 0)
tk = bd.add_unit("tank", 3, 12, 1)
check("tank can't hit the drone", !ru.send(:can_hit?, tk, dr, 1))
ic = bd.add_unit("interceptor", 2, 12, 2)
check("a drone in the air has no cover",
      ru.forecast(ic, 2, 12, dr)[0] == 95 * 100 * 10 / 1000)
check("ground target keeps its cover", ru.forecast(dr, 1, 12, ic)[0] == 25 * 100 * 6 / 1000)

# --- fog: a side sees only near its units and bases
fog_arena = lambda do |&put|
  bd = fresh.()
  bd.units.dup.each { |u| bd.remove_unit(u) }
  put.(bd)
  [bd, NfRules.new(bd, 1, true)]
end
spot = nil
hidden = nil
bd, ru = fog_arena.() do |b|
  spot = b.add_unit("tank", 10, 11, 1)        # vision 2 (units.json)
  hidden = b.add_unit("infantry", 14, 11, 2)
end
check("fog: sees near its unit", ru.sees?(1, 11, 11) && ru.sees?(1, 10, 13))
check("fog: not far away", !ru.sees?(1, 14, 11))
check("fog: no fog, sees all", NfRules.new(fresh.()).sees?(1, 30, 18))
check("fog: an unseen enemy does not block", ru.reach(spot)[11 * bd.w + 15] >= 0)
check("fog: but it can't stop on it", !ru.can_stop?(spot, ru.reach(spot), 14, 11))
rg = bd.add_unit("railgun", 10, 9, 1)
far = bd.add_unit("tank", 10, 6, 2)
check("fog: railgun can't hit an unseen tank 3 away", !ru.targets(rg, 10, 9).include?(far))
check("fog: move", ru.apply([:move, spot.id, 11, 7]))   # now the tank sees 10,6
check("fog: sight follows the move", ru.sees?(1, 10, 6) && ru.targets(rg, 10, 9).include?(far))

# --- bases, funds, building, capture, victory
bd = fresh.()
ru = NfRules.new(bd)
check("red starts with HQ 2000 + factory 1000", ru.funds(1) == 3000 && ru.funds(2) == 0)
check("income_of", bd.income_of(1) == 3000 && bd.income_of(2) == 3000 && bd.income_of(0) > 0)
check("can build infantry at own factory", ru.can_build?(3, 3, "infantry"))
check("not at blue's factory", !ru.can_build?(29, 3, "infantry"))
check("not on a city", !ru.can_build?(8, 1, "infantry"))
check("not too dear", !ru.can_build?(3, 3, "tank"))
check("build", ru.apply([:build, 3, 3, "infantry"]) && ru.funds(1) == 2000)
newbie = bd.unit_at(3, 3)
check("new unit waits", newbie.kind.id == "infantry" && newbie.done && newbie.owner == 1)
check("factory taken", !ru.can_build?(3, 3, "infantry"))
ru.apply([:end_turn])
check("blue gets income", ru.funds(2) == 3000 && ru.funds(1) == 2000)
ru.apply([:end_turn])
check("red gets income again", ru.funds(1) == 5000)

# capture: an infantry on the neutral city at 8,1 (red's turn)
bd, ru = arena.()
cap = bd.add_unit("infantry", 8, 2, 1)
check("can capture a neutral city", ru.can_capture?(cap, 8, 1))
check("a tank can't", !ru.can_capture?(bd.add_unit("tank", 10, 2, 1), 8, 1))
check("not own base", !ru.can_capture?(cap, 4, 1))
cap.hp = 60
check("capture step", ru.apply([:capture, cap.id, 8, 1]) && bd.hold(8, 1) == 40 && bd.owner(8, 1) == 0)
ru.apply([:end_turn]); ru.apply([:end_turn])
check("capture again from the same cell", ru.apply([:capture, cap.id, 8, 1]) && bd.owner(8, 1) == 1 &&
      bd.hold(8, 1) == 100 && bd.tile(8, 1) == 5)
# leaving resets the hold
bd, ru = arena.()
c2 = bd.add_unit("infantry", 8, 2, 1)
ru.apply([:capture, c2.id, 8, 1])
check("hold went down", bd.hold(8, 1) == 0 || bd.owner(8, 1) == 1)
bd, ru = arena.()
c3 = bd.add_unit("infantry", 8, 2, 1)
c3.hp = 50
ru.apply([:capture, c3.id, 8, 1])
ru.apply([:end_turn]); ru.apply([:end_turn])
ru.apply([:move, c3.id, 8, 2])
check("leaving resets the hold", bd.hold(8, 1) == 100)

# taking the HQ wins
bd, ru = arena.()
bd.add_unit("tank", 20, 10, 2)               # blue keeps a unit
raider = bd.add_unit("infantry", 28, 2, 1)
check("capture blue HQ wins", ru.apply([:capture, raider.id, 28, 1]) && ru.winner == 1 && bd.owner(28, 1) == 1)
check("no commands after the end", !ru.apply([:end_turn]))

# no units left loses
bd, ru = arena.()
k = bd.add_unit("tank", 10, 11, 1)
last = bd.add_unit("scout", 11, 11, 2)
last.hp = 10
ru.apply([:attack, k.id, 10, 11, last.id])
check("last unit gone: red wins", ru.winner == 1)

# --- camera
c = NfCamera.new(26, 13, 32, 20)
check("camera starts at 0,0", c.x == 0 && c.y == 0)
check("no move near the top-left", !c.follow(5, 5, 2))
check("moves right", c.follow(24, 5, 2) && c.x == 1)
c.follow(31, 19, 2)
check("clamped at max", c.x == 6 && c.y == 7)
check("back to the left", c.follow(0, 0, 2) && c.x == 0 && c.y == 0)
check("shows?", c.shows?(25, 12) && !c.shows?(26, 0))
small = NfCamera.new(26, 13, 10, 8)
small.follow(9, 7, 2)
check("small board does not scroll", small.x == 0 && small.y == 0)

# --- CPU: both sides played by the CPU; every command it makes is allowed
games = []
[1, 7, 42].each do |seed|
  bd = fresh.()
  ru = NfRules.new(bd, seed)
  ai = NfAi.new(ru)
  n = 0
  t0 = Time.now
  while ru.winner.nil? && ru.day <= 40
    cmd = ai.next_command
    check("CPU command allowed: #{cmd.inspect} day #{ru.day}", ru.apply(cmd))
    n += 1
  end
  games << [seed, ru.winner, ru.day, n, ((Time.now - t0) * 1000 / n).round(2)]
end
games.each { |g| puts "cpu vs cpu seed #{g[0]}: winner #{g[1].inspect} day #{g[2]}, #{g[3]} commands, #{g[4]} ms each" }

# Every map: it reads, its units stand where they can, and the CPU plays
# ten days of it with every command allowed.
%w[m01 m02 m03 m04].product([false, true]).each do |name, fog|
  doc = NfJson.parse(File.read(ROOT + "maps/#{name}.json"))
  bd = NfBoard.new(ter, uni, doc)
  check("#{name}: rows all #{bd.w} wide", doc["rows"].all? { |r| r.size == bd.w })
  check("#{name}: both HQs", bd.hq_of(1) && bd.hq_of(2))
  bd.units.each do |u|
    check("#{name}: #{u.kind.id} at #{u.x},#{u.y} can stand there", bd.terrain(u.x, u.y).move[u.kind.way])
  end
  ru = NfRules.new(bd, 3, fog)
  ai = NfAi.new(ru)
  while ru.winner.nil? && ru.day <= 10
    cmd = ai.next_command
    check("#{name} fog #{fog}: CPU command allowed: #{cmd.inspect}", ru.apply(cmd))
  end
end

# Two boards over the network: B follows A's commands; B is spoiled midway
# (a unit's health, a base's owner, the seed); at A's end of turn B takes
# A's state (through JSON, as over the network) and they go on alike.
m4 = NfJson.parse(File.read(ROOT + "maps/m04.json"))
ba = NfBoard.new(ter, uni, m4)
bb = NfBoard.new(ter, uni, m4)
ra = NfRules.new(ba, 4242, true)
rb = NfRules.new(bb, 4242, true)
start_n = [0, ba.count_units(1), ba.count_units(2)]
check("state: alike at the start", ra.state == rb.state)
ai = NfAi.new(ra)
spoiled = false
mended = 0
n = 0
while ra.winner.nil? && ra.day <= 30
  cmd = ai.next_command
  check("state: A's command #{cmd.inspect}", ra.apply(cmd))
  rb.apply(cmd)                          # may be refused once B is spoiled
  n += 1
  if n == 40 && !spoiled
    u = bb.units.find { |x| x.owner == ra.turn && !x.done }
    u.hp = 7
    i = (0...bb.w * bb.h).find { |c| bb.base?(c % bb.w, c / bb.w) && bb.owner(c % bb.w, c / bb.w) == 0 }
    bb.set_owner(i % bb.w, i / bb.w, 2)
    rb.instance_variable_set(:@seed, 1)
    spoiled = true
  end
  if cmd[0] == :end_turn
    theirs = JSON.parse(JSON.dump(ra.state))
    if rb.state != theirs
      rb.load_state(theirs)
      mended += 1
    end
    check("state: alike after A's end of turn (day #{ra.day})", rb.state == ra.state)
    check("state: sight alike", rb.sees?(1, 10, 10) == ra.sees?(1, 10, 10) && rb.sees?(2, 40, 20) == ra.sees?(2, 40, 20))
  end
end
check("state: B was mended once (#{mended})", spoiled && mended == 1)
check("state: unit_at follows the loaded units", bb.units.all? { |x| bb.unit_at(x.x, x.y).equal?(x) })
check("state: the game ended alike", rb.state == ra.state)
[1, 2].each do |sd|
  made, lost, taken = ra.tally(sd)
  check("tally #{sd}: units = start + built - lost", ba.count_units(sd) == start_n[sd] + made - lost)
  check("tally #{sd}: something happened (#{ra.tally(sd).inspect})", made > 0 && taken > 0)
end
puts "state sync: #{n} commands, #{ra.state.flatten.size} values, #{JSON.dump(ra.state).size} bytes as JSON"

# path: from the unit, a cell at a time, at exactly reach's cost.
bd = NfBoard.new(ter, uni, m4)
ru = NfRules.new(bd, 1, true)
paths = 0
bd.units.each do |u|
  rc = ru.reach(u)
  rc.each_with_index do |cost, c|
    next if cost < 0
    x, y = c % bd.w, c / bd.w
    pa = ru.path(u, rc, x, y)
    check("path starts at the unit", pa[0] == u.x && pa[1] == u.y)
    check("path ends at #{x},#{y}", pa[-2] == x && pa[-1] == y)
    sum = 0
    (2...pa.size).step(2) do |i|
      check("path steps one cell", (pa[i] - pa[i - 2]).abs + (pa[i + 1] - pa[i - 1]).abs == 1)
      check("path stays in reach", rc[pa[i + 1] * bd.w + pa[i]] >= 0)
      sum += bd.terrain(pa[i], pa[i + 1]).move[u.kind.way]
    end
    check("path costs what reach says (#{u.kind.id} to #{x},#{y})", sum == cost)
    paths += 1
  end
end
puts "path: #{paths} paths checked"

# The CPU takes a neutral city next to its infantry, and kills a weak enemy.
bd = fresh.()
ru = NfRules.new(bd)
ai = NfAi.new(ru)
bd.units.dup.each { |u| bd.remove_unit(u) unless u.owner == 1 && u.kind.id == "infantry" && u.x == 5 }
bd.add_unit("tank", 30, 18, 2)
bd.move_unit(bd.unit_at(5, 2), 7, 2)
cmd = ai.next_command
check("CPU captures the city at 8,1: #{cmd.inspect}", cmd[0] == :capture && bd.terrain(cmd[2], cmd[3]).base)
bd.set_owner(8, 1, 1)
weak = bd.add_unit("scout", 7, 3, 2)
weak.hp = 5
cmd = ai.next_command
check("CPU kills the weak scout: #{cmd.inspect}", cmd[0] == :attack && cmd[4] == weak.id)
puts "ok"
