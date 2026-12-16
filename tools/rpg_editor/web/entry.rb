# frozen_string_literal: true

# The editor in the browser: the same App as server.rb's, called by
# fmruby-web's VM in a Web Worker (FmrbWeb.app) instead of the HTTP server.
# The page (web/index.html) copies a folder of the PC into the VM and calls
# RpgEditor::Web.open with where it is; site.json says which files of this
# checkout go into the VM (this directory's root is /rpg there).
#
# What needs the PC (the runtime in docker, git, .work/ outside the folder)
# is done by the PC's helper when the page has one (fmruby-web's rake serve
# on this PC: helper_ops.rb, helper_try.rb); without one (the site on the
# internet) "try in the runtime" answers that this version does not have it
# and the rest has a version of its own here: the browser build of Family
# mruby beside this site (studio_try.rb), the battle balance
# (balance_web.rb), the store's list (prestore_web.rb).
Encoding.default_external = Encoding::UTF_8
require_relative "../lib/app"
require_relative "studio_try"
require_relative "balance_web"
require_relative "prestore_web"
require_relative "helper_try"
require_relative "png_cache"

module RpgEditor
  module Web
    NOT_HERE = %r{\A/(api/try(/|\z)|web/)}
    NOT_HERE_WITH_HELPER = %r{\A/web/}
    MSG = "ブラウザ版のエディタでは使えません (手元のサーバ server.rb で使えます)"
    NEW_GAME = "ゲームのフォルダを直に開いているので、隣に新しいゲームを作れません (作っても PC のフォルダに残らない)。" \
               "ゲームを含むフォルダ (apps など) を選んで開き直すと、その中に作れます"

    module_function

    NO_GAME = "選んだフォルダ「%s」の中にゲームが見つかりません。scenario/game.json のあるゲームのフォルダか、" \
              "それを含むフォルダ (apps など、2 段下まで探します) を選んでください"

    # dir: the folder in the VM. The game is the folder itself when it has
    # scenario/game.json, else the first folder one or two levels down that
    # has one (a game, apps/ with games, or a checkout with apps/ in it).
    #
    # A folder with no game opens too, with no project: the page asks
    # GET /api/here, and POST /api/new_here makes a game in the folder.
    def open(dir)
      @folder = dir
      FmrbWeb.app = self
      game = game_in(dir)
      unless game
        @holder = nil
        return nil
      end
      project = Project.new(game)
      @holder = { project: project, web: StudioTry.new(project.root, FmrbWeb.config["studio"]) }
      # the copies kept before a file is overwritten go to the PC's
      # .work/rpg_editor/ (server.rb keeps them there)
      FmrbWeb.outbox(project.work, "keep") if FmrbWeb.helper?
      game
    end

    def game_in(dir, depth = 2)
      return dir if File.file?(File.join(dir, "scenario", "game.json"))
      return nil if depth.zero?

      subs = Dir.children(dir).sort.reject { |d| d.start_with?(".") }.map { |d| File.join(dir, d) }.select { |d| File.directory?(d) }
      subs.each { |d| return d if File.file?(File.join(d, "scenario", "game.json")) }
      subs.each { |d| g = game_in(d, depth - 1) and return g }
      nil
    end

    # What the page asks before the editor is shown, and the game it makes
    # in an empty folder (the same NewGame as the editor's "new game").
    def here(req)
      case [req.method, req.path]
      in ["GET", "/api/here"]
        json(200, { folder: File.basename(@folder), game: @holder && File.basename(@holder[:project].app),
                    empty: Dir.children(@folder).reject { |f| f.start_with?(".") }.empty? })
      in ["POST", "/api/new_here"]
        return json(409, { error: "このフォルダにはもうゲームがあります" }) if @holder

        d = JSON.parse(req.body.to_s)
        dir = NewGame.create(d["id"].to_s, d["title"].to_s, name: d["name"], parent: @folder, source: DEMO)
        open(@folder)
        json(200, { game: File.basename(dir) })
      else
        json(405, { error: "#{req.method} #{req.path}" })
      end
    rescue NewGame::Refused, Project::Refused, JSON::ParserError => e
      json(422, { error: e.message })
    end

    DEMO = File.expand_path("../../../apps/rpg_demo", __dir__)

    def json(status, h) = [status, { "Content-Type" => "application/json; charset=utf-8" }, JSON.generate(h)]

    def call(req)
      return here(req) if req.path == "/api/here" || req.path == "/api/new_here"
      return json(409, { error: format(NO_GAME, File.basename(@folder)) }) unless @holder
      return refuse(MSG) if req.path.match?(FmrbWeb.helper? ? NOT_HERE_WITH_HELPER : NOT_HERE)
      # a new game goes beside the open one: outside the folder when the
      # folder is the game, where nothing is written back
      return refuse(NEW_GAME) if req.path == "/api/new_game" && @holder[:project].app == @folder

      # the VM answers this page only: the host check of the HTTP server
      # (other hosts refused) has nothing to guard here
      req.headers["host"] = "localhost"
      App.new(@holder, 0).call(req)
    end

    def refuse(msg) = [422, { "Content-Type" => "application/json; charset=utf-8" }, JSON.generate({ error: msg })]
  end
end
