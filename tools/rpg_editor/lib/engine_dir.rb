# frozen_string_literal: true

# Where a game's engine is: the app its .app.toml's app_requires names that
# holds an engine/ and the baking tools (apps/rd_engine), looked for beside
# the game, then under apps/ of this checkout. The editor's server and the
# scripts it runs in processes of their own (balance_sim.rb, mksave.rb,
# check_engine.rb's callers) all ask here.
require_relative "../../manifest"

module RpgEditor
  module EngineDir
    APPS = File.expand_path("../../../apps", __dir__)

    module_function

    # The engine app's directory, or nil.
    def of(app)
      app = File.expand_path(app)
      ids = begin
        Array(Manifest.load(app)["app_requires"])
      rescue Manifest::Error
        []
      end
      ids.each do |id|
        [File.join(File.dirname(app), id), File.join(APPS, id)].each do |d|
          return d if engine?(d)
        end
      end
      nil
    end

    def engine?(dir) = File.directory?(File.join(dir, "engine")) && File.file?(File.join(dir, "tools", "make_maps.rb"))

    # The same, or abort (the scripts run on their own).
    def of!(app) = of(app) || abort("#{app}: app_requires names no engine (an app with engine/ and tools/make_maps.rb)")
  end
end
