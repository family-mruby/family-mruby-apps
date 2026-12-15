# frozen_string_literal: true

# Reads a scenario with the game's own engine (run in its own process, as
# mksave.rb is): what the editor is about to write must load the way the
# board loads it.
#
#   ruby check_engine.rb ENGINE_DIR SCENARIO_DIR [MAP]
#
# The tables: every member is made and taken to the top level (its
# equipment, spells and growth looked up on the way), every item and every
# monster's skill is looked up (the engine's own JSON reader, RdJson).
# With MAP, its events file as well: read as RdScenario#events reads it
# (RdMapDsl), every person's look, the encounters' monsters and the way
# outside looked up. scenario/events/common.rb, when there is one, is read
# into RdScript as the board reads it. game.json's voice is looked up (an
# engine that has voices). Prints "ok" or the first error (exit 1).
engine, dir, map = ARGV
abort "usage: check_engine.rb ENGINE_DIR SCENARIO_DIR [MAP]" unless dir
dir = File.join(dir, "")
%w[json items spells party scenario game walk script_view event sound].each { |n| load File.join(engine, "#{n}.rb") }
begin
  sc = RdScenario.new(dir)
  sc.members
  RdJson.parse(File.read(dir + "members.json"))["members"].each do |e|
    m = sc.member(e["id"])
    loop do
      m.power
      m.armor
      m.spells
      need = m.next_exp or break
      m.exp = need
      m.level_up
    end
  end
  RdJson.parse(File.read(dir + "items.json"))["items"].each do |e|
    n = e["name"]
    sc.items.slot(n)
    sc.items.price(n)
    sc.items.bonus(n)
  end
  RdJson.parse(File.read(dir + "monsters.json"))["monsters"].each do |e|
    sc.monster(e["id"])
    Array(e["skills"]).each { |s, _| sc.spells[s] }
  end
  sc.items[sc.key_item] if sc.key_item
  RdSound.voice(sc.voice) if RdSound.respond_to?(:voice)
  RdScript.class_eval(&eval("proc do\n" + sc.common + "\nend")) if sc.common
  if map
    dsl = sc.events(sc.map_index(map)) or raise "no events file for #{map}"
    dsl.people.each { |pe| sc.look_row(pe[1]) }
    Array(dsl.foes).each { |f| f[1].each { |id| sc.monster(id) } }
    sc.map_index(dsl.way_out[0]) if dsl.way_out
    dsl.chests.each { |c| sc.items[c[2]] if c[2] }
  end
rescue StandardError, ScriptError => e
  puts "the engine cannot read it: #{e.message}"
  exit 1
end
puts "ok"
