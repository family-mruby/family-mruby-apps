# Solitair, a Klondike solitaire from AREA512 (https://github.com/engneer-hamachan/area512),
# run as it is on the AREA512 compatibility layer of area512_runner.
# The game's own files (const.rb ... main.rb, in the order of main.manifest)
# are the original ones; see LICENSE for their copyright.
begin
  require "/app/usr/area512_runner/area512"
rescue LoadError
  raise "Needs AREA512 Launcher (area512_runner). Install it from App Store."
end

class Area512Solitair < Area512App
end
