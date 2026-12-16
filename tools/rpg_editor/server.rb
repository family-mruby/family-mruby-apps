#!/usr/bin/env ruby
# frozen_string_literal: true

# The RPG editor: a page in the browser over this small server, which reads
# and writes the game's own source files.
#
#   ruby tools/rpg_editor/server.rb apps/<id> [--port N] [--web DIR]
#
# then open http://localhost:N/ (default 8750). Any game on rd_engine opens
# (apps/rpg_demo, or one made with new_game.rb or the page's "new game"). It listens on 127.0.0.1 only.
# --web DIR (or RPG_EDITOR_WEB): the browser build for "try in the browser",
# a `rake wasm:dist` output or the fmruby-core checkout that made it (default:
# ~/fmrb/family-mruby/fmruby-core, see lib/web_try.rb).
# Needs Ruby 3.3 or later (Prism) and chunky_png, as the game's tools do.
#
# API (JSON; a request that changes something must carry X-Rpg-Editor: 1):
#   GET  /api/project                     the game: maps, tile sets, start
#   GET  /api/tilesets/SET                palette (each character, its picture), art sheets
#   GET  /api/tilesets/SET/art/NAME.png   one art sheet (a prefab drawn from the sheets)
#   GET  /api/maps/MAP                    rows, exits, edge, the events' placed things
#   POST /api/maps/MAP/render             {rows} -> each square's pictures and flags
#   PUT  /api/maps/MAP                    {rows, regions, exits, edge, places, moves, version} -> written
#   POST /api/maps/MAP/quick              {kind: door|chest|move|inn, x, y, ..., version} -> written
#   POST /api/maps                        {name, tiles, width, height, fill, border} -> a new map (game.json too)
#   POST /api/maps/MAP/delete/plan        -> what names it (refused while anything does), the files to go (MapOps)
#   POST /api/maps/MAP/delete             {version, events} -> removed, baked
#   POST /api/maps/MAP/rename/plan        {to} -> the lines it would change, the files it would move
#   POST /api/maps/MAP/rename             {to, version} -> written, baked
#   POST /api/maps/MAP/resize/plan        {width, height, fill} -> what is on the squares cut off
#   POST /api/maps/MAP/resize             {width, height, fill, version} -> written, baked
#   GET  /api/music                       the tunes, each map's, the scenes', the other games' (Music)
#   PUT  /api/music/map                   {map, name, version} -> the map's `music` line written
#   POST /api/music/copy                  {game, tune, to, version} -> the tune (and its .mml) copied in
#   GET  /api/places                      every map's size and named places, every way between maps
#   POST /api/bake                        tools/make_maps.rb, then tools/bake_gfx.rb
#   POST /api/try                         {map, x, y, dir, level} -> a save there, the app run
#   GET  /api/db                          the tables (items, monsters, spells, members), their fields
#   GET  /api/db/uses?kind=K&name=N       where a thing is named
#   PUT  /api/db                          {version, TABLE: [{orig, row}], levels} -> written
#   POST /api/db/rename/plan              {kind, from, to} -> the lines a rename would change
#   POST /api/db/rename                   {kind, from, to, version} -> written
#   GET  /api/names                       the flags, vars, records (me.self) and named places
#   POST /api/names/rename/plan           {kind: flag|var|self|place, from, to} -> the lines it would change
#   POST /api/names/rename                {kind, from, to, version} -> written (Rename)
#   GET  /api/art/monsters/NAME.png       a monster's picture
#   GET  /api/events/MAP                  the map's events as objects and blocks, names to pick, the window
#   PUT  /api/events/MAP                  {version, changes: [{index, model}]} -> written
#   GET  /guide                           the guide to writing events (the engine's doc/events.md) as a page
#   GET  /api/balance                     the places monsters are met, the expectations, the tables
#   PUT  /api/balance                     {version, seed, runs, policy, expect} -> written
#   POST /api/balance/run                 {seed, runs, policy, expect, keys} -> a run started
#   GET  /api/balance/job?from=N          the run's state, its rows from N, each place's summary
#   POST /api/balance/stop                the run stopped
#   GET  /api/tiles/SET                   the tile set's lines as a table, each character's picture
#   POST /api/tiles/SET/preview           {changes, adds} -> the draft's pictures (make_maps.rb)
#   PUT  /api/tiles/SET                   {version, changes, adds} -> written
#   GET  /api/artfile/PATH.png            a picture under art/, as it is
#   GET  /api/art                         every picture under art/, credited or not, what uses it
#   POST /api/art                         {path, data, asset, author, source, license} -> file and credit
#   GET  /api/gfx                         the looks (people), the sheets and pictures to pick
#   GET  /api/gfx/look/NAME.png           a look cut as bake_gfx.rb cuts it (8 cells)
#   PUT  /api/gfx/looks                   {version, looks} -> game.json written
#   GET  /api/settings                    game.json, the store's keys of the .app.toml, warnings
#   PUT  /api/settings/game               {version, game} -> written
#   PUT  /api/settings/toml               {version, toml} -> written
#   GET  /api/appfile/NAME.png            a picture of the app's directory
#   GET  /api/prestore                    before the store: what the game still lacks (Prestore)
#   POST /api/new_game                    {id, title, name} -> a new game beside this one (NewGame)
#   POST /api/open                        {id} -> the editor opens that game (beside this one or in apps/)
#   GET  /api/web?token=T                 the browser build: where it is, how to make it, that page open?
#   POST /api/web/session                 -> a new browser page {token, url} (WebTry)
#   POST /api/web/run                     {token, reload, at} -> the game and what it requires written there (only
#                                         the files changed since), started; at {map, x, y, dir, level, flags,
#                                         items}: from a save made there (as /api/try), put in the page's /home
#   GET  /web/T/NAME                      the browser build's files (index.html?drive=1, core_web.*)
#   GET  /web/T/drive/cmd, POST .../res   that page's commands and answers (the ?drive=1 relay)
Encoding.default_external = Encoding::UTF_8
$stdout.sync = true
require "json"
require "optparse"
require_relative "lib/http"
require_relative "lib/app"

module RpgEditor
  def self.start(app_dir, port: 8750, quiet: false, web: ENV["RPG_EDITOR_WEB"])
    holder = { project: Project.new(app_dir), web: WebTry.new(File.expand_path("../..", __dir__), web) }
    server = Http.new("127.0.0.1", port) { |req| App.new(holder, port).call(req) }
    project = holder[:project]
    puts "rpg_editor: #{project.rel(project.app)} at http://localhost:#{server.port}/ (Ctrl-C to stop)" unless quiet
    server
  end
end

if $PROGRAM_NAME == __FILE__
  port = 8750
  web = ENV["RPG_EDITOR_WEB"]
  OptionParser.new do |o|
    o.banner = "usage: ruby tools/rpg_editor/server.rb APP_DIR [--port N] [--web DIR]"
    o.on("--port N", Integer) { |n| port = n }
    o.on("--web DIR", "the browser build (rake wasm:dist output, or the fmruby-core checkout)") { |d| web = d }
  end.parse!
  app = ARGV.shift or abort "usage: ruby tools/rpg_editor/server.rb APP_DIR [--port N]"
  begin
    server = RpgEditor.start(app, port: port, web: web)
  rescue RpgEditor::Project::Refused, Errno::EADDRINUSE => e
    abort "rpg_editor: #{e.message}"
  end
  trap("INT") { server.stop }
  server.run
end
