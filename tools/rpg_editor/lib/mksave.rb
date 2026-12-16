# frozen_string_literal: true

# Prints a save of the game that starts at a chosen place, made with the
# game's own engine (run in its own process: the engine's classes stay out
# of the editor's server).
#
#   ruby mksave.rb APP_DIR MAP X Y DIR LEVEL [FLAG,FLAG] [ITEM,ITEM]
#
# The party is the game's starting party (game.json "party") at LEVEL, its
# HP and MP full; nothing else is set unless FLAGS and ITEMS say so. A LEVEL
# above the top of the levels table (members.json) is made at the top, and
# a line "top N" on stderr says so.
require "json"
require_relative "engine_dir"

app, map, x, y, dir, level, flags, items = ARGV
abort "usage: mksave.rb APP_DIR MAP X Y DIR LEVEL [FLAGS] [ITEMS]" unless level
engine = File.join(RpgEditor::EngineDir.of!(app), "engine")
%w[json items spells party scenario game].each { |n| load File.join(engine, "#{n}.rb") }
sc = RdScenario.new(File.join(app, "scenario", ""))
g = RdGame.new(sc.members, sc.home)
lv = Integer(level)
top = 1
g.party.each do |m|
  while m.level < lv
    need = m.next_exp
    break unless need # the table ends here

    m.exp = need
    m.level_up
  end
  top = m.level if m.level > top
  m.restore
end
warn "top #{top}" if top < lv
flags.to_s.split(",").map(&:strip).reject(&:empty?).each { |f| g.set_flag(f, true) }
items.to_s.split(",").map(&:strip).reject(&:empty?).each { |i| g.give(i) }
where = { "map" => map, "x" => Integer(x), "y" => Integer(y), "dir" => dir }
puts JSON.generate(g.save(where))
