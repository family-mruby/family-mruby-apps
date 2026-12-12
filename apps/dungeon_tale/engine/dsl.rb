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
# The block runs from the top down and does each thing as it comes to it.
# What needs the player waits for them (DtEventRunner runs the block in a
# Fiber): `if ask "..."`, `i = choose ...`, a talk's `line`, and `fight`,
# after which the block goes on only if the battle was won.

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

# What an event's block runs with. Words and the waits go to the runner
# (DtEventRunner, or the scenario checker's stand-in); deeds and questions
# go to the game.
class DtScript
  def initialize(game, runner, lang)
    @game = game
    @runner = runner
    @lang = lang
  end

  # ---- words ----

  def say(text, en: nil)
    @runner.say(words(text, en))
  end

  # Someone speaks: their name, then the block's lines, each waiting for
  # the player.
  def talk(name, en: nil)
    @runner.say("【#{DtText.pick(@lang, name, en)}】")
    yield
  end

  def line(text, en: nil)
    @runner.line("「#{words(text, en)}」")
  end

  # A yes / no question: true or false.
  def ask(text, en: nil)
    @runner.ask(words(text, en))
  end

  # A choice of up to six, each option a String or [ja, en]: the index
  # chosen.
  def choose(text, *options, en: nil)
    labels = options.map { |o| o.is_a?(Array) ? DtText.pick(@lang, o[0], o[1]) : o }
    @runner.choose(words(text, en), labels)
  end

  # ---- the state ----

  def flag?(name) = @game.flag?(name.to_s)
  def count(name) = @game.count(name.to_s)
  def has?(item) = @game.party.count(item.to_s) > 0
  def gold?(amount) = @game.party.gold >= amount

  # Is any living member at least this level?
  def level?(level)
    @game.party.members.any? { |m| m.alive? && m.level >= level }
  end

  # ---- deeds ----

  def set(name) = @game.set_flag(name.to_s, true)
  def clear(name) = @game.set_flag(name.to_s, false)   # a flag, or a count back to 0
  def add(name, by = 1) = @game.add_count(name.to_s, by)
  def give(item) = @game.receive(item.to_s)
  def take(item) = @game.lose_item(item.to_s)
  def gold(amount) = @game.add_gold(amount)
  def go(floor, x, y, dir) = @game.go_floor(floor, x, y, DtFloor.dir(dir))
  def warp(x, y, dir = nil) = @game.warp(x, y, dir ? DtFloor.dir(dir) : nil)
  def recover = @game.recover                    # the living: full HP, MP, well
  def spin = @game.spin
  def back = @game.step_back
  def town = @game.go_town
  def open_side(x, y, dir) = @game.open_side(x, y, DtFloor.dir(dir))

  # A battle: groups [monster, fewest, most]. Returns when it is won;
  # losing or fleeing ends the event. run: false forbids fleeing.
  def fight(*groups, run: true)
    @runner.fight(groups.map { |g| [g[0].to_s, g[1], g[2]] }, run)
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

  def words(text, en)
    text.is_a?(Symbol) ? @game.scenario.text(text.to_s) : DtText.pick(@lang, text, en)
  end
end
