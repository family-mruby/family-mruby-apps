# frozen_string_literal: true

# The editor in the browser: the same App as server.rb's, called by
# fmruby-web's VM in a Web Worker (FmrbWeb.app) instead of the HTTP server.
# The page (web/index.html) copies a folder of the PC into the VM and calls
# RpgEditor::Web.open with where it is; site.json says which files of this
# checkout go into the VM (this directory's root is /rpg there).
#
# What needs the PC (the runtime in docker) answers that this version does
# not have it; the page shows that as it shows any refusal. The browser
# build of Family mruby beside this site (studio_try.rb), the battle balance
# (balance_web.rb) and the store's list (prestore_web.rb) have versions of
# their own here.
Encoding.default_external = Encoding::UTF_8
require_relative "../lib/app"
require_relative "studio_try"
require_relative "balance_web"
require_relative "prestore_web"

module RpgEditor
  module Web
    NOT_HERE = %r{\A/(api/try(/|\z)|web/)}
    MSG = "ブラウザ版のエディタでは使えません (手元のサーバ server.rb で使えます)"

    module_function

    # dir: the folder in the VM. The game is the folder itself when it has
    # scenario/game.json, else the first folder in it that has one.
    def open(dir)
      game = game_in(dir) or raise Project::Refused, "#{File.basename(dir)}: no scenario/game.json in it or in a folder in it"
      project = Project.new(game)
      @holder = { project: project, web: StudioTry.new(project.root, FmrbWeb.config["studio"]) }
      FmrbWeb.app = self
      game
    end

    def game_in(dir)
      return dir if File.file?(File.join(dir, "scenario", "game.json"))

      Dir.children(dir).sort.map { |d| File.join(dir, d) }.find { |d| File.file?(File.join(d, "scenario", "game.json")) }
    end

    def call(req)
      return [422, { "Content-Type" => "application/json; charset=utf-8" }, JSON.generate({ error: MSG })] if req.path.match?(NOT_HERE)

      # the VM answers this page only: the host check of the HTTP server
      # (other hosts refused) has nothing to guard here
      req.headers["host"] = "localhost"
      App.new(@holder, 0).call(req)
    end
  end
end
