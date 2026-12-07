# dungeon_tale engine: the scenario -- its title, floors, words, party,
# spells (scenario.json), monsters (monsters.json) and items
# (items.json), all in one directory with its floors (floors/*.rb, in the
# scenario language of dsl.rb) and pictures (gfx/).
#
# Every text in these files is {"ja": ..., "en": ...}; only the machine's
# language is kept after loading.
class DtScenario
  attr_reader :title, :look, :town_name, :inn_cost, :temple_cost, :lang

  # dir: the scenario's directory, ending in "/".
  def initialize(dir, lang)
    @dir = dir
    @lang = lang
    data = read_json("scenario.json")
    @title = pick(data["title"])
    @levels = data["levels"]              # exp to reach level 2, 3, ...
    town = data["town"]
    @town_name = pick(town["name"])
    @inn_cost = town["inn"]               # gold a night, for the party
    @temple_cost = town["temple"]         # gold to raise one, per level
    @shop = town["shop"] || []            # item ids the shop sells
    @look = data["look"] || "stone"       # floors may name their own
    @floors = data["floors"]
    @words = pick_all(data["text"])
    @dirs = pick(data["directions"])
    @jobs = data["jobs"]
    @party = data["party"]
    @spells = named(data["spells"])
    @monsters = named(read_json("monsters.json"))
    @items = named(read_json("items.json"))
    @compiled = {}                        # floor number -> its file's proc
    @scenes = {}
    common = data["common"]               # scenes any floor may play
    if common
      book = DtSceneBook.new
      book.instance_eval(&compile(common))
      @scenes = book.scenes
    end
  end

  # A scene of scenario/common.rb, or nil.
  def scene(name) = @scenes[name]

  # The path of a picture in gfx/.
  def gfx(name)
    @dir + "gfx/" + name
  end

  def spell(id) = @spells[id]
  def monster(id) = @monsters[id]
  def item(id) = @items[id]

  # The ids the shop sells of one sort: "weapon", "armor", or "tool"
  # (anything not worn).
  def shop_items(sort)
    @shop.select do |id|
      kind = @items[id]["kind"]
      sort == "tool" ? (kind != "weapon" && kind != "armor") : kind == sort
    end
  end

  # The exp a member of this level needs for the next, or nil at the top.
  def exp_to_grow(level)
    @levels[level - 1]
  end

  # How many pictures the monsters' strip holds.
  def sprite_count
    n = 0
    @monsters.each_value { |m| n = m["sprite"] + 1 if m["sprite"] >= n }
    n
  end

  # The party a new game starts with.
  def new_party
    members = @party.map do |m|
      job = @jobs[m["job"]]
      DtMember.new(m, pick(m["name"]), pick(job["name"]), job)
    end
    DtParty.new(members)
  end

  # The text for key, or the key itself when the scenario lacks it.
  def text(key)
    @words[key] || key
  end

  def direction(dir)
    @dirs[dir]
  end

  def floor_count
    @floors.length
  end

  # Load floor n (0 = the first): its file, in the scenario language, is
  # run with a DtFloorDsl. The previous floor is the caller's to drop.
  #
  # Each file is compiled once and its proc kept: the device's eval does not
  # give back what it compiled (some 11KB for B2's file, each time), so
  # compiling on every visit would eat the pool. Kept, a floor costs that
  # once; running the kept proc again makes a fresh floor.
  def load_floor(n)
    code = (@compiled[n] ||= compile(@floors[n]))
    dsl = DtFloorDsl.new(@lang)
    dsl.instance_eval(&code)
    DtFloor.new(dsl.spec)
  end

  private

  # A file of the scenario language, as a proc to instance_eval.
  def compile(name)
    text = ::File.open(@dir + name, "r") { |f| f.read }
    eval("proc do\n" + text + "\nend")
  end

  def read_json(name)
    ::JSON.parse(::File.open(@dir + name, "r") { |f| f.read })
  end

  def pick(val)
    val.is_a?(Hash) ? (val[@lang] || val["en"]) : val
  end

  # {id => {"name": {"ja": .., "en": ..}, ...}}: each name in our language.
  def named(table)
    table.each_value { |entry| entry["name"] = pick(entry["name"]) }
    table
  end

  # A text table {key => {"ja": .., "en": ..}} -> {key => text}.
  def pick_all(table)
    words = {}
    table.each { |key, val| words[key] = pick(val) } if table
    words
  end
end
