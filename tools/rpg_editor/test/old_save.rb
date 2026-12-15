# frozen_string_literal: true

# A save from before a rename, read by the game's engine as "Continue" reads
# it (RdWorld#title_screen). Run by run.rb in its own process, so the
# engine's classes stay out of the editor's.
#
#   ruby old_save.rb APP_DIR
#
# Prints one line per check, "ok ..." or "FAIL ...".
require "json"

app = ARGV[0] or abort "usage: old_save.rb APP_DIR"
%w[json items spells party scenario game].each { |n| load File.join(app, "engine", "#{n}.rb") }
sc = RdScenario.new(File.join(app, "scenario", ""))
check = ->(what, ok) { puts "#{ok ? 'ok  ' : 'FAIL'} #{what}" }

# What RdWorld#title_screen does with a save on Continue.
continue = lambda do |d|
  g = RdGame.new(sc.members, sc.home)
  g.load(JSON.parse(JSON.generate(d)), sc.items, proc { sc.members }) { |id| sc.find_member(id) }
  g
end

# A save of the party of two, with things in the bag and worn.
members = JSON.parse(File.read(File.join(app, "scenario", "members.json")))["members"]
ids = members.map { |m| m["id"] }
g = RdGame.new([sc.member(ids[0]), sc.member(ids[1])], sc.home)
known = JSON.parse(File.read(File.join(app, "scenario", "items.json")))["items"].map { |i| i["name"] }
tool = known.find { |n| sc.items.tool?(n) }
g.give(tool)
g.give(known.last)
save = g.save({ "map" => "castle", "x" => 1, "y" => 1, "dir" => "down" })

# The same save after a rename: a thing in the bag, a worn weapon and the
# second member have names the scenario no longer has.
old = JSON.parse(JSON.generate(save))
old["bag"][0][0] = "#{tool}(old)"
old["members"][0]["equip"][0] = "old blade"
old["members"][1]["id"] = "#{ids[1]}_old"
r = begin
  continue.call(old)
rescue StandardError => e
  e
end
if r.is_a?(Exception)
  check.call("an old save with renamed names loads (#{r.message})", false)
else
  p0 = r.party[0]
  check.call("an old save with renamed names loads", true)
  check.call("... the renamed thing is gone from the bag, the rest stays",
             r.bag.map(&:first) == [known.last] && r.bag.all? { |n, _| sc.items.known?(n) })
  check.call("... the renamed weapon is taken off (the rest worn), and the blow is counted",
             p0.equip[0].nil? && p0.equip[1] == save["members"][0]["equip"][1] && p0.power == p0.base_power)
  check.call("... the renamed member is not in the party", r.party.map(&:id) == [ids[0]])
  check.call("... what the others had is kept (level, HP)",
             p0.level == save["members"][0]["level"] && p0.hp == save["members"][0]["hp"])
end

# Every member renamed: the party a new game starts with.
old2 = JSON.parse(JSON.generate(save))
old2["members"].each { |m| m["id"] = "#{m['id']}_old" }
r2 = continue.call(old2)
check.call("a save whose every member was renamed continues with the starting party (#{r2.party.map(&:id).join(', ')})",
           r2.party.map(&:id) == JSON.parse(File.read(File.join(app, "scenario", "game.json")))["party"] &&
           r2.gold == save["gold"] && r2.bag.size == save["bag"].size)

# A save with the names as they are loads as it was.
r3 = continue.call(save)
check.call("a save with today's names loads unchanged", JSON.generate(r3.save(save["where"])) == JSON.generate(save))

# The scenario's own mistakes still stop the engine.
raised = lambda do |&b|
  b.call
  false
rescue StandardError
  true
end
check.call("a member the scenario names that does not exist still raises", raised.call { sc.member("nobody") })
check.call("an item the scenario names that does not exist still raises", raised.call { sc.items["no such thing"] })
