# PC test of the board and the camera.
#   ruby apps/nova_front/doc/tools/test_board.rb
require "json"
ROOT = File.expand_path("../..", __dir__) + "/"
load ROOT + "engine/json.rb"
load ROOT + "engine/board.rb"

def check(what, ok) = ok ? nil : abort("FAIL: #{what}")

ter_text = File.read(ROOT + "data/terrain.json")
map_text = File.read(ROOT + "maps/m01.json")
check("NfJson reads terrain.json like JSON.parse", NfJson.parse(ter_text) == JSON.parse(ter_text))
check("NfJson reads m01.json like JSON.parse", NfJson.parse(map_text) == JSON.parse(map_text))

b = NfBoard.new(NfJson.parse(ter_text), NfJson.parse(map_text))
check("size", b.w == 32 && b.h == 20)
check("HQ red at 4,1", b.terrain(4, 1).name == "司令部" && b.owner(4, 1) == 1 && b.tile(4, 1) == 10)
check("HQ blue at 28,1", b.owner(28, 1) == 2 && b.tile(28, 1) == 11)
check("neutral city", b.terrain(8, 1).ch == "c" && b.tile(8, 1) == 4)
# road at 5,1: left HQ, right road -> 2 | 8
check("road joins HQ and road", b.tile(5, 1) == 16 + 2 + 8)
# river at 16,0: map edge above, river below -> 1 | 4
check("river joins edge", b.tile(16, 0) == 32 + 1 + 4)
# the bridge: road over the river line at 16,7
check("road across the river", b.terrain(16, 7).ch == "=" && b.tile(16, 7) == 16 + 2 + 8)
check("inside?", b.inside?(0, 0) && b.inside?(31, 19) && !b.inside?(32, 0) && !b.inside?(0, -1))

bad = JSON.parse(map_text)
bad["rows"][3] = bad["rows"][3] + "."
begin
  NfBoard.new(NfJson.parse(ter_text), bad)
  abort "FAIL: a ragged map was taken"
rescue ArgumentError
end

c = NfCamera.new(26, 13, 32, 20)
check("camera starts at 0,0", c.x == 0 && c.y == 0)
check("no move near the top-left", !c.follow(5, 5, 2))
check("moves right", c.follow(24, 5, 2) && c.x == 1)
check("clamped right", c.follow(31, 19, 2) || true)
check("clamped at max", c.x == 6 && c.y == 7)
check("back to the left", c.follow(0, 0, 2) && c.x == 0 && c.y == 0)
check("shows?", c.shows?(25, 12) && !c.shows?(26, 0))
small = NfCamera.new(26, 13, 10, 8)
small.follow(9, 7, 2)
check("small board does not scroll", small.x == 0 && small.y == 0)
puts "ok"
