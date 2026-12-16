# frozen_string_literal: true

# The editor's answers to the page's requests (the API listed in server.rb):
# App#call takes a request (method, path, query, headers, body) and returns
# [status, headers, body]. server.rb puts it behind the small HTTP server;
# the browser build (web/) calls it in a Worker's VM.
require "json"
require_relative "project"
require_relative "new_game"
require_relative "prestore"
require_relative "web_try"
require_relative "guide_html"

module RpgEditor
  PUBLIC = File.expand_path("../public", __dir__)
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
end
