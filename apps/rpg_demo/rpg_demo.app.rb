# rpg_demo: a small top-down RPG.
#
# The engine is the app rd_engine (installed with this one, app_requires);
# this game is its story, maps and pictures, in scenario/ (game.json says
# what is where).
begin
  # where rd_engine is (FmrbApp.app_dir_of; firmware before it has none: /app/usr)
  require ((FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("rd_engine")) || "/app/usr/rd_engine") + "/rd_engine"
rescue LoadError
  raise "Needs the RPG engine (rd_engine). Install it from App Store."
end

class RpgDemoApp < RdGameApp
end
