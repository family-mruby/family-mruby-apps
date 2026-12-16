#!/usr/bin/env ruby
# frozen_string_literal: true

# Make a new game on the RPG engine (rd_engine), as the editor's
# "new game" does:
#
#   ruby tools/rpg_editor/new_game.rb ID "TITLE" [--name "English name"] [--dir PARENT]
#
# makes PARENT/ID (default apps/ID): the manifest, an .app.rb that starts the
# engine, and a small scenario (one map, one member, a person who talks),
# baked. Without --name the English name (app_screen_name) is made from the
# id (my_game -> My Game). Then open it in the editor:
#
#   ruby tools/rpg_editor/server.rb apps/ID
Encoding.default_external = Encoding::UTF_8
require "optparse"
require_relative "lib/new_game"

parent = nil
name = nil
OptionParser.new do |o|
  o.banner = "usage: ruby tools/rpg_editor/new_game.rb ID \"TITLE\" [--name NAME] [--dir PARENT]"
  o.on("--dir PARENT") { |d| parent = d }
  o.on("--name NAME") { |n| name = n }
end.parse!
id, title = ARGV
abort "usage: ruby tools/rpg_editor/new_game.rb ID \"TITLE\" [--name NAME] [--dir PARENT]" unless id && title

begin
  kw = parent ? { parent: parent } : {}
  kw[:name] = name if name
  dir = RpgEditor::NewGame.create(id, title, **kw)
rescue RpgEditor::NewGame::Refused => e
  abort "new_game: #{e.message}"
end
rel = dir.delete_prefix("#{RpgEditor::NewGame::ROOT}/")
puts "new_game: made #{rel}"
puts "  open it:   ruby tools/rpg_editor/server.rb #{rel}"
puts "  try it:    ruby tools/fmrb_dev.rb run #{rel}"
