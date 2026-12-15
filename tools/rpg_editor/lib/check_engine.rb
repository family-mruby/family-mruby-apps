# frozen_string_literal: true

# Reads a scenario's tables with the game's own engine (run in its own
# process, as mksave.rb is): what the editor is about to write must load the
# way the board loads it (the engine's own JSON reader, RdJson).
#
#   ruby check_engine.rb ENGINE_DIR SCENARIO_DIR
#
# Every member is made and taken to the top level (its equipment, spells and
# growth looked up on the way), every item and every monster's skill is
# looked up. Prints "ok" or the first error (exit 1).
engine, dir = ARGV
abort "usage: check_engine.rb ENGINE_DIR SCENARIO_DIR" unless dir
dir = File.join(dir, "")
%w[json items spells party scenario game].each { |n| load File.join(engine, "#{n}.rb") }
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
rescue StandardError => e
  puts "the engine cannot read it: #{e.message}"
  exit 1
end
puts "ok"
