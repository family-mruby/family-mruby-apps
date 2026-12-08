# Check a scenario before it goes to a device.
#
#   ruby apps/dungeon_tale/tools/check_scenario.rb [ja|en]
#
# Loads the scenario and every floor as the device would, then walks every
# event down every branch (each answer, each choice, a won battle), once
# with no flags and once with every flag set, and reports:
#
#   - maps whose rows differ in length, or have a stray character
#   - letters in the map with no event, events with no letter
#   - monsters, items, floors and cells that do not exist
#   - text wider than the message box (or a label than its button)
#
# Runs on the PC only. Exits 1 when it found anything.
require "json"

APP = File.expand_path("..", __dir__)
%w[json layout floor party battle camp town shop save dsl event game scenario].each do |f|
  load File.join(APP, "engine", "#{f}.rb")
end

MSG_W = DtLayout::VIEW_W - 12       # the message box's text width
LABEL_W = 74                         # a menu button's text width

# The width the screen's 12px font gives text: half for ASCII.
def width(text)
  text.each_char.sum { |c| c.ord < 128 ? 6 : 12 }
end

# A game that answers the script's questions one way, and lets deeds pass.
class FakeGame
  attr_reader :scenario, :party

  def initialize(scenario, floor, yes)
    @scenario = scenario
    @floor = floor
    @yes = yes
    @party = scenario.new_party
    @party.gold = yes ? 99_999 : 0
    scenario.shop_items("tool").each { |id| @party.add_item(id) } if yes
  end

  def flag?(_name) = @yes
  def count(_name) = @yes ? 99 : 0
  def scene(name) = @floor.scene(name) || @scenario.scene(name)
end

class Checker
  def initialize(lang)
    @sc = DtScenario.new(File.join(APP, "scenario") + "/", lang)
    @lang = lang
    @problems = []
    @floors = []
  end

  def run
    n = 0
    while n < @sc.floor_count
      @floors << load_floor(n)
      n += 1
    end
    @floors.each_with_index { |f, i| check_floor(f, i) if f }
    @problems.each { |p| puts p }
    puts @problems.empty? ? "scenario ok (#{@lang}): #{@floors.length} floors" : "#{@problems.length} problem(s)"
    @problems.empty?
  end

  private

  def problem(where, what)
    line = "#{where}: #{what}"
    @problems << line unless @problems.include?(line)
  end

  def load_floor(n)
    @sc.load_floor(n)
  rescue StandardError, ScriptError => e
    problem("floor #{n}", "does not load: #{e.class}: #{e.message}")
    nil
  end

  def check_floor(floor, n)
    where = "floor #{n} (#{floor.name})"
    check_map(where, floor)
    text(where, floor.name)
    text(where, floor.intro) if floor.intro
    enc = floor.encounters
    (enc ? enc["parties"] : []).each { |party| party.each { |g| monster(where, g[0]) } }
    inside(where, floor, floor.start_x, floor.start_y, "start")
    floor.instance_variable_get(:@events).each do |id, ev|
      [false, true].each { |yes| walk("#{where} event :#{id}", floor, ev, yes) }
    end
  end

  # Rows of one length; corners, walls and cells each in their place.
  def check_map(where, floor)
    rows = @map_rows[floor]
    events = floor.instance_variable_get(:@events)
    used = {}
    rows.each_with_index do |row, y|
      if row.length != rows[0].length
        problem(where, "map row #{y} is #{row.length} long, not #{rows[0].length}")
      end
      row.each_char.with_index do |ch, x|
        if y.even?
          ok = x.even? ? ch == "+" : "-D# ".include?(ch)
        elsif x.even?
          ok = "|D# ".include?(ch)
        elsif ch == " "
          ok = true
        else
          ok = events.key?(ch)
          used[ch] = true
          problem(where, "#{ch.inspect} at cell (#{x / 2},#{y / 2}) has no event") unless ok
          next
        end
        problem(where, "#{ch.inspect} out of place at row #{y}, column #{x}") unless ok
      end
    end
    (events.keys - used.keys).each { |id| problem(where, "event :#{id} is not on the map") }
  end

  # Every branch of an event.
  def walk(where, floor, ev, yes)
    game = FakeGame.new(@sc, floor, yes)
    script = DtScript.new(game, @lang)
    steps = []
    script.into(steps)
    script.instance_eval(&ev.block)
    steps_of(where, floor, script, steps, 0)
  rescue StandardError => e
    problem(where, "raises #{e.class}: #{e.message}")
  end

  def steps_of(where, floor, script, steps, depth)
    return problem(where, "branches too deep") if depth > 20
    steps.each do |s|
      case s[0]
      when :say, :line then text(where, s[1])
      when :ask
        text(where, s[1])
        [true, false].each { |a| branch(where, floor, script, s[2], a, depth) }
      when :choose
        text(where, s[1])
        problem(where, "a choice of #{s[2].length} (six at most)") if s[2].length > 6
        s[2].each_with_index do |label, i|
          problem(where, "choice #{label.inspect} is wider than its button") if width(label) > LABEL_W
          branch(where, floor, script, s[3], i, depth)
        end
      when :fight
        s[1].each { |g| monster(where, g[0]) }
        branch(where, floor, script, s[3], nil, depth) if s[3]
      when :give, :take then problem(where, "no item #{s[1].inspect}") unless @sc.item(s[1])
      when :go
        target = @floors[s[1]]
        if s[1] >= @sc.floor_count
          problem(where, "no floor #{s[1]}")
        elsif target
          inside(where, target, s[2], s[3], "go")
        end
      when :warp then inside(where, floor, s[1], s[2], "warp")
      when :open then inside(where, floor, s[1], s[2], "open_side")
      end
    end
  end

  def branch(where, floor, script, block, value, depth)
    return unless block
    steps = []
    script.into(steps)
    block.call(value)
    steps_of(where, floor, script, steps, depth + 1)
  end

  def text(where, t)
    problem(where, "too wide for the messages (#{width(t)}px): #{t}") if width(t) > MSG_W
  end

  def monster(where, id)
    problem(where, "no monster #{id.inspect}") unless @sc.monster(id)
  end

  def inside(where, floor, x, y, what)
    problem(where, "#{what} (#{x},#{y}) is off the map") unless floor.inside?(x, y)
  end

  public

  # Keep each floor's map rows as it loads (the floor itself drops them).
  def keep_rows
    rows = @map_rows = {}
    DtFloor.prepend(Module.new do
      define_method(:initialize) do |spec|
        super(spec)
        rows[self] = spec["map"]
      end
    end)
  end
end

checker = Checker.new(ARGV[0] || "ja")
checker.keep_rows
exit(checker.run ? 0 : 1)
