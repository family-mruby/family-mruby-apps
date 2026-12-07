# dungeon_tale engine: the scenario language -- floors and their events
# written in Ruby (scenario/floors/*.rb).
#
#   floor "地下１階", en: "B1F" do
#     look :stone
#     start 0, 0, :south
#     intro "冷たい風が吹き抜けている……", en: "A cold wind blows..."
#     encounters 10, [[:rat, 2, 4]], [[:cap, 1, 2], [:rat, 1, 2]]
#     map <<~MAP
#       +-+-+
#       |u  |
#       +-+-+
#     MAP
#     event :u, mark: :up do ... end      # the letter in the map's cell
#   end
#
# An event (DtEvent) is a block run with a DtScript as self. Text is a
# String (with en: for English) or a Symbol, a key of scenario.json's
# "text".
#
# The block runs at once, and what it says and does is queued, then played
# in order. Whatever waits for the player -- ask, choose, a talk's lines,
# fight -- takes what follows its answer as a block, run when the answer
# comes. So `if flag?(...)` reads the state as the block starts.

# Text in the machine's language.
module DtText
  def self.pick(lang, ja, en)
    lang == "en" && en ? en : ja
  end
end

# One event of a floor: its block, and how it is met.
class DtEvent
  attr_reader :block, :mark, :once, :bump, :search

  # mark: "up" / "down" (stairs, drawn) or nil; once: run to its end only
  # once; bump: the side (0..3) walking into runs it; search: true when
  # searching the cell runs it, or the side (0..3) the party must face.
  # With neither, entering the cell runs it.
  def initialize(block, mark, once, bump, search)
    @block = block
    @mark = mark
    @once = once
    @bump = bump
    @search = search
  end

  # Is it run by entering its cell?
  def on_enter? = @bump.nil? && @search.nil?
end

# Scenes any event may play (play :name): scenario/common.rb, made of
#
#   scene :fountain do ... end
#
# and a floor's own (scene in its file), looked for first.
class DtSceneBook
  attr_reader :scenes

  def initialize
    @scenes = {}
  end

  def scene(name, &block)
    @scenes[name.to_s] = block
  end
end

# What a floor file is evaluated with: it fills spec, the floor as plain
# data (see DtFloor).
class DtFloorDsl < DtSceneBook
  attr_reader :spec

  def initialize(lang)
    super()
    @lang = lang
    @spec = { "events" => {}, "zones" => [], "scenes" => @scenes }
  end

  def floor(name, en: nil, &block)
    @spec["name"] = DtText.pick(@lang, name, en)
    instance_eval(&block)
  end

  def look(name)
    @spec["look"] = name.to_s
  end

  def intro(text, en: nil)
    @spec["intro"] = DtText.pick(@lang, text, en)
  end

  def start(x, y, dir)
    @spec["start"] = [x, y, DtFloor.dir(dir)]
  end

  # rate: % a step; parties: each a battle, [[monster, fewest, most], ...].
  def encounters(rate, *parties)
    list = parties.map { |p| p.map { |g| [g[0].to_s, g[1], g[2]] } }
    @spec["encounters"] = { "rate" => rate, "parties" => list }
  end

  def map(text)
    @spec["map"] = text.split("\n")
  end

  # Cells x, y (w by h) are kind: :dark (nothing seen, nothing mapped) or
  # :quiet (no spells).
  def zone(kind, x, y, w = 1, h = 1)
    @spec["zones"] << [DtFloor.zone(kind), x, y, w, h]
  end

  def event(id, mark: nil, once: false, bump: nil, search: nil, &block)
    search = DtFloor.dir(search) if search.is_a?(Symbol)
    @spec["events"][id.to_s] =
      DtEvent.new(block, mark ? mark.to_s : nil, once, bump ? DtFloor.dir(bump) : nil, search)
  end
end

# What an event's block runs with. Words and deeds are queued as steps
# (small Arrays) for DtEventRunner; questions about the game are answered
# at once.
class DtScript
  attr_accessor :speaker

  def initialize(game, lang)
    @game = game
    @lang = lang
    @steps = nil
    @speaker = nil
  end

  # Where the steps go from now on.
  def into(steps)
    @steps = steps
  end

  # ---- words ----

  def say(text, en: nil)
    step(:say, words(text, en))
  end

  # Lines said by someone, one at a time, each waiting for the player.
  def talk(name, en: nil)
    outer = @speaker
    @speaker = DtText.pick(@lang, name, en)
    step(:say, "【#{@speaker}】")
    yield
    @speaker = outer
  end

  def line(text, en: nil)
    step(:line, "「#{words(text, en)}」")
  end

  # A yes / no question; the block gets true or false.
  def ask(text, en: nil, &block)
    step(:ask, words(text, en), block, @speaker)
  end

  # A choice of up to six; each option a String or [ja, en]. The block
  # gets the index chosen.
  def choose(text, *options, en: nil, &block)
    labels = options.map { |o| o.is_a?(Array) ? DtText.pick(@lang, o[0], o[1]) : o }
    step(:choose, words(text, en), labels, block, @speaker)
  end

  # ---- the state, read now ----

  def flag?(name) = @game.flag?(name.to_s)
  def count(name) = @game.count(name.to_s)
  def has?(item) = @game.party.count(item.to_s) > 0
  def gold?(amount) = @game.party.gold >= amount

  # Is any living member at least this level?
  def level?(level)
    @game.party.members.any? { |m| m.alive? && m.level >= level }
  end

  # ---- deeds, queued ----

  def set(name) = step(:set, name.to_s)
  def clear(name) = step(:clear, name.to_s)     # a flag, or a count back to 0
  def add(name, by = 1) = step(:add, name.to_s, by)
  def give(item) = step(:give, item.to_s)
  def take(item) = step(:take, item.to_s)
  def gold(amount) = step(:gold, amount)
  def go(floor, x, y, dir) = step(:go, floor, x, y, DtFloor.dir(dir))
  def warp(x, y, dir = nil) = step(:warp, x, y, dir ? DtFloor.dir(dir) : nil)
  def recover = step(:recover)                 # the living: full HP, MP, well
  def spin = step(:spin)
  def back = step(:back)
  def town = step(:town)
  def open_side(x, y, dir) = step(:open, x, y, DtFloor.dir(dir))

  # A battle: groups [monster, fewest, most]. The block, if any, runs only
  # when it is won; fleeing ends the event. run: false forbids fleeing.
  def fight(*groups, run: true, &block)
    spec = groups.map { |g| [g[0].to_s, g[1], g[2]] }
    step(:fight, spec, run, block, @speaker)
  end

  # A scene (the floor's, or scenario/common.rb's), run here as if its
  # words were written in this block.
  def play(name)
    block = @game.scene(name.to_s)
    raise ArgumentError, "dungeon_tale: no scene :#{name}" unless block
    instance_eval(&block)
    nil
  end

  private

  def step(*s)
    @steps << s
    nil
  end

  def words(text, en)
    text.is_a?(Symbol) ? @game.scenario.text(text.to_s) : DtText.pick(@lang, text, en)
  end
end
