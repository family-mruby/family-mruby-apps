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
require_relative "lib/project"
require_relative "lib/new_game"
require_relative "lib/prestore"
require_relative "lib/web_try"
require_relative "lib/guide_html"

module RpgEditor
  PUBLIC = File.join(__dir__, "public")
  TYPES = { ".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8",
            ".css" => "text/css; charset=utf-8", ".png" => "image/png" }.freeze

  class App
    # A page's answer to the relay: the browser build does not send the
    # editor's header (see WebTry).
    DRIVE_RES = %r{\A/web/(\h+)/drive/res\z}

    # holder: {project:}, the game open now (POST /api/open changes it);
    # {web:}, the browser pages (WebTry).
    def initialize(holder, port)
      @holder = holder
      @project = holder[:project]
      @port = port
    end

    def call(req)
      host = req.headers["host"].to_s.sub(/:\d+\z/, "")
      return text(403, "this server answers localhost only") unless %w[localhost 127.0.0.1 [::1]].include?(host)
      if req.method != "GET" && req.headers["x-rpg-editor"] != "1" && !req.path.match?(DRIVE_RES)
        return text(403, "a change needs the X-Rpg-Editor: 1 header")
      end

      route(req)
    rescue Project::Refused => e
      json({ error: e.message }, e.status)
    rescue NewGame::Refused, WebTry::Refused => e
      json({ error: e.message }, 422)
    rescue JSON::ParserError, ArgumentError, TypeError => e
      json({ error: e.message }, 400)
    end

    private

    def route(req)
      p = @project
      case [req.method, req.path]
      in ["GET", "/"] then static("index.html")
      in ["GET", %r{\A/([\w.-]+\.(?:js|css|html|png))\z}] then static(Regexp.last_match(1))
      in ["GET", "/api/project"] then json(p.summary)
      in ["GET", %r{\A/api/tilesets/(\w+)\z}] then json(p.tileset(Regexp.last_match(1)))
      in ["GET", %r{\A/api/tilesets/(\w+)/art/([@\w]+)\.png\z}]
        [200, { "Content-Type" => "image/png" }, p.tiles(Regexp.last_match(1)).art_png(Regexp.last_match(2))]
      in ["GET", %r{\A/api/maps/(\w+)\z}] then json(p.read_map(Regexp.last_match(1)))
      in ["POST", %r{\A/api/maps/(\w+)/render\z}]
        d = body(req)
        json(p.render(Regexp.last_match(1), Array(d["rows"]).map(&:to_s), d["border"]))
      in ["PUT", %r{\A/api/maps/(\w+)\z}] then json(p.save_map(Regexp.last_match(1), body(req)))
      in ["POST", %r{\A/api/maps/(\w+)/quick\z}] then json(p.quick(Regexp.last_match(1), body(req)))
      in ["POST", "/api/maps"] then json(p.new_map(body(req)))
      in ["GET", "/api/music"] then json(p.music.read)
      in ["PUT", "/api/music/map"]
        d = body(req)
        json(p.music.set_map(d["map"].to_s, d["name"], d["version"]))
      in ["POST", "/api/music/copy"]
        d = body(req)
        json(p.music.copy(d["game"], d["tune"], d["to"], d["version"]))
      in ["POST", %r{\A/api/maps/(\w+)/(delete|rename|resize)(/plan)?\z}]
        name = Regexp.last_match(1)
        op = Regexp.last_match(2)
        plan = Regexp.last_match(3)
        d = body(req)
        ops = p.map_ops
        json(case op
             when "delete" then plan ? ops.delete_plan(name) : ops.delete(name, d["version"], events: d["events"] != false)
             when "rename" then plan ? ops.rename_plan(name, d["to"].to_s) : ops.rename(name, d["to"].to_s, d["version"])
             else plan ? ops.resize_plan(name, d["width"], d["height"], d["fill"]) : ops.resize(name, d["width"], d["height"], d["fill"], d["version"])
             end)
      in ["GET", "/api/places"] then json(p.places_read)
      in ["POST", "/api/bake"] then json(p.bake)
      in ["POST", "/api/try"] then json(p.try(body(req)))
      in ["GET", "/api/db"] then json(p.db.read)
      in ["GET", "/api/db/uses"] then json(p.db.uses(req.query["kind"].to_s, req.query["name"].to_s))
      in ["PUT", "/api/db"] then json(p.db.save(body(req)))
      in ["POST", "/api/db/rename/plan"]
        d = body(req)
        json(p.db.rename_plan(d["kind"].to_s, d["from"].to_s, d["to"].to_s))
      in ["POST", "/api/db/rename"]
        d = body(req)
        json(p.db.rename(d["kind"].to_s, d["from"].to_s, d["to"].to_s, d["version"].to_s))
      in ["GET", "/api/names"] then json(p.names_read)
      in ["POST", "/api/names/rename/plan"]
        d = body(req)
        json(p.renamer.plan(d["kind"].to_s, d["from"].to_s, d["to"].to_s))
      in ["POST", "/api/names/rename"]
        d = body(req)
        json(p.renamer.run(d["kind"].to_s, d["from"].to_s, d["to"].to_s, d["version"].to_s))
      in ["GET", %r{\A/api/art/monsters/(\w+)\.png\z}]
        [200, { "Content-Type" => "image/png" }, p.db.pic_png(Regexp.last_match(1))]
      in ["GET", "/guide"] then [200, { "Content-Type" => TYPES[".html"] }, GuideHtml.page(p.app)]
      in ["GET", %r{\A/api/events/(\w+)\z}] then json(p.events.read(Regexp.last_match(1)))
      in ["PUT", %r{\A/api/events/(\w+)\z}] then json(p.events.save(Regexp.last_match(1), body(req)))
      in ["GET", "/api/balance"] then json(p.balance.read)
      in ["PUT", "/api/balance"] then json(p.balance.save(body(req)))
      in ["POST", "/api/balance/run"] then json(p.balance.start(body(req)))
      in ["GET", "/api/balance/job"] then json(p.balance.status(req.query["from"].to_i))
      in ["POST", "/api/balance/stop"] then json(p.balance.stop)
      in ["GET", %r{\A/api/tiles/(\w+)\z}] then json(p.art.tiles_read(Regexp.last_match(1)))
      in ["POST", %r{\A/api/tiles/(\w+)/preview\z}] then json(p.art.tiles_preview(Regexp.last_match(1), body(req)))
      in ["PUT", %r{\A/api/tiles/(\w+)\z}] then json(p.art.tiles_save(Regexp.last_match(1), body(req)))
      in ["GET", %r{\A/api/artfile/([\w./-]+\.png)\z}] then png(p.art.art_file(Regexp.last_match(1)))
      in ["GET", "/api/art"] then json(p.art.art_read)
      in ["POST", "/api/art"] then json(p.art.art_add(body(req)))
      in ["GET", "/api/gfx"] then json(p.art.gfx_read)
      in ["GET", %r{\A/api/gfx/look/([\w-]+)\.png\z}] then png(p.art.look_png(Regexp.last_match(1)))
      in ["PUT", "/api/gfx/looks"] then json(p.art.looks_save(body(req)))
      in ["GET", "/api/settings"] then json(p.settings.read)
      in ["PUT", "/api/settings/game"] then json(p.settings.save_game(body(req)))
      in ["PUT", "/api/settings/toml"] then json(p.settings.save_toml(body(req)))
      in ["GET", %r{\A/api/appfile/([\w.-]+\.png)\z}] then png(p.settings.picture(Regexp.last_match(1)))
      in ["GET", "/api/prestore"] then json(Prestore.new(p).run)
      in ["POST", "/api/new_game"]
        d = body(req)
        dir = NewGame.create(d["id"].to_s, d["title"].to_s, name: d["name"], parent: File.dirname(p.app))
        json({ id: File.basename(dir), app: p.rel(dir) })
      in ["POST", "/api/open"] then json(open_game(body(req)["id"].to_s))
      in ["GET", "/api/web"] then json(web.state(req.query["token"]))
      in ["POST", "/api/web/session"] then json(web.new_session)
      in ["POST", "/api/web/run"]
        d = body(req)
        at = d["at"].is_a?(Hash) ? p.web_save(d["at"]) : nil
        r = web.run(d["token"].to_s, p.app, reload: d["reload"] == true, save: at && at[:text], keep: at && at[:keep])
        r[:previous_save] = r[:previous_save] ? p.rel(at[:keep]) : nil
        json(at ? r.merge(at: at[:save], level_asked: at[:level_asked]) : r)
      in ["GET", %r{\A/web/(\h+)/drive/cmd\z}]
        cmd = web.poll(Regexp.last_match(1))
        cmd ? json(cmd) : [204, {}, ""]
      in ["POST", DRIVE_RES]
        web.answer(Regexp.last_match(1), req.body) ? text(200, "ok") : text(404, "no such page")
      in ["GET", %r{\A/web/(\h+)/([\w.-]+)\z}]
        web.static(Regexp.last_match(1), Regexp.last_match(2)) || text(404, "not found")
      in [_, %r{\A/api/}] then json({ error: "no such API: #{req.method} #{req.path}" }, 404)
      else text(404, "not found")
      end
    end

    # Another game: a directory beside the open one or under apps/, with a
    # scenario/game.json. The page reloads after it.
    def open_game(id)
      raise Project::Refused, "no game #{id.inspect}" unless id.match?(NewGame::ID)

      cur = @project.app
      dir = [File.join(File.dirname(cur), id), File.join(@project.root, "apps", id)].find do |d|
        File.file?(File.join(d, "scenario", "game.json"))
      end
      raise Project::Refused.new("no game #{id} beside #{@project.rel(File.dirname(cur))} or in apps/", 404) unless dir

      @project.balance.stop
      @holder[:project] = Project.new(dir)
      { id: id, app: @project.rel(dir) }
    end

    def web = @holder[:web]

    def body(req)
      d = req.body.empty? ? {} : JSON.parse(req.body)
      raise ArgumentError, "the body must be a JSON object" unless d.is_a?(Hash)

      d
    end

    def static(name)
      path = File.join(PUBLIC, name)
      return text(404, "not found") unless File.file?(path)

      [200, { "Content-Type" => TYPES[File.extname(name)] || "application/octet-stream" }, File.binread(path)]
    end

    def json(obj, status = 200) = [status, { "Content-Type" => "application/json; charset=utf-8" }, JSON.generate(obj)]
    def png(bytes) = [200, { "Content-Type" => "image/png" }, bytes]
    def text(status, msg) = [status, { "Content-Type" => "text/plain; charset=utf-8" }, msg]
  end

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
