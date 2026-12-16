# frozen_string_literal: true

# The editor in the browser: the same App as server.rb's, called by
# fmruby-web's VM in a Web Worker (FmrbWeb.app) instead of the HTTP server.
# The page (web/index.html) copies a folder of the PC into the VM and calls
# RpgEditor::Web.open with where it is; site.json says which files of this
# checkout go into the VM (this directory's root is /rpg there).
#
# What needs a process of its own or the PC (the runtime in docker, the
# browser build of Family mruby, the balance run beside the server) answers
# that this version does not have it; the page shows that as it shows any
# refusal.
Encoding.default_external = Encoding::UTF_8
require_relative "../lib/app"

module RpgEditor
  module Web
    NOT_HERE = %r{\A/(api/(try|web|balance/(run|job|stop))(/|\z)|web/)}
    MSG = "ブラウザ版のエディタでは使えません (手元のサーバ server.rb で使えます)"

    module_function

    # dir: the folder in the VM. The game is the folder itself when it has
    # scenario/game.json, else the first folder in it that has one.
    def open(dir)
      game = game_in(dir) or raise Project::Refused, "#{File.basename(dir)}: no scenario/game.json in it or in a folder in it"
      @holder = { project: Project.new(game), web: nil }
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
