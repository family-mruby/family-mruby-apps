# rpg_demo engine: RdScenario, the scenario directory's tables and paths.
#
# scenario/game.json names the tile sets, the maps (in the order the made
# map files number them), the looks (rows of gfx/chars.png), where the game
# starts, who is in the party and the item that opens locked doors.
# scenario/events/<map>.rb holds a map's people and events (engine/event.rb).
# Replacing scenario/ makes another story.
class RdScenario
  attr_reader :title, :start, :party, :key_item

  # dir: the scenario's directory, ending in "/".
  def initialize(dir)
    @dir = dir
    g = RdJson.parse(File.read(dir + "game.json"))
    @title = g["title"]
    @tilesets = g["tilesets"]
    @maps = g["maps"]
    @looks = g["looks"]
    @start = g["start"]
    @party = g["party"]
    @key_item = g["key_item"]
  end

  def map_index(name) = @maps.index(name) || raise("no map #{name}")
  def map_name(index) = @maps[index]
  def map_path(index) = @dir + "maps/" + @maps[index] + ".rdb"
  def tiles_path(tileset) = @dir + "gfx/tiles_" + @tilesets[tileset] + ".png"
  def tileset_count = @tilesets.size
  def look_row(name) = @looks.index(name) || raise("no look #{name}")
  def gfx(name) = @dir + "gfx/" + name

  # Map index's events, read from its file (an RdMapDsl), or nil if it has
  # none. Compiled each time the map is entered: the code goes with the map
  # at the next GC, so only the map in use is held.
  def events(index)
    path = @dir + "events/" + @maps[index] + ".rb"
    return nil unless File.exist?(path)
    dsl = RdMapDsl.new
    dsl.instance_eval(&eval("proc do\n" + File.read(path) + "\nend"))
    dsl
  end
end
