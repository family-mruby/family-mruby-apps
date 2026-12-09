# Check a scenario before it goes to a device.
#
#   ruby apps/dungeon_tale/tools/check_scenario.rb [ja|en]
#
# Loads the scenario and every floor as the device would, then runs every
# event down every branch (each answer, each choice; a battle is won),
# once with no flags and once with every flag set, and reports:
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

# A game that answers the script's questions one way, and checks its deeds
# instead of doing them.
class FakeGame
  attr_reader :scenario, :party

  def initialize(checker, where, floor, yes)
    @checker = checker
    @where = where
    @scenario = checker.scenario
    @floor = floor
    @yes = yes
    @party = @scenario.new_party
    @party.gold = yes ? 99_999 : 0
    @scenario.shop_items("tool").each { |id| @party.add_item(id) } if yes
  end

  def flag?(_name) = @yes
  def count(_name) = @yes ? 99 : 0
  def scene(name) = @floor.scene(name) || @scenario.scene(name)

  def receive(id) = item(id)
  def lose_item(id) = item(id)
  def warp(x, y, _dir) = @checker.inside(@where, @floor, x, y, "warp")
  def open_side(x, y, _dir) = @checker.inside(@where, @floor, x, y, "open_side")
  def go_floor(n, x, y, _dir) = @checker.go(@where, n, x, y)

  def set_flag(*) = nil
  def add_count(*) = nil
  def add_gold(*) = nil
  def recover = nil
  def spin = nil
  def step_back = nil
  def go_town = nil

  private

  def item(id)
    @checker.problem(@where, "no item #{id.inspect}") unless @scenario.item(id)
  end
end

# The runner's stand-in: checks what is said and asked, and answers each
# wait from a list (0 = yes / the first option), noting how many answers
# each had, so that Checker can run the event again down the next branch.
class PathRunner
  MAX_WAITS = 40

  attr_reader :taken      # [[answer, how many there were], ...]

  def initialize(checker, where, answers)
    @checker = checker
    @where = where
    @answers = answers
    @taken = []
  end

  def say(text) = @checker.text(@where, text)

  def line(text)
    say(text)
    pick(1)
  end

  def ask(text)
    say(text)
    pick(2) == 0
  end

  def choose(text, labels)
    say(text)
    @checker.problem(@where, "a choice of #{labels.length} (six at most)") if labels.length > 6
    labels.each do |label|
      @checker.problem(@where, "choice #{label.inspect} is wider than its button") if width(label) > LABEL_W
    end
    pick(labels.length)
  end

  def fight(spec, _can_run)
    spec.each { |g| @checker.monster(@where, g[0]) }
    pick(1)               # won; losing or fleeing just ends the event
  end

  private

  def pick(n)
    raise "branches too deep (#{MAX_WAITS} waits)" if @taken.length >= MAX_WAITS
    a = @answers[@taken.length] || 0
    @taken << [a, n]
    a
  end
end

class Checker
  attr_reader :scenario

  def initialize(lang)
    @sc = @scenario = DtScenario.new(File.join(APP, "scenario") + "/", lang)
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

  # ---- for FakeGame and PathRunner ----

  def problem(where, what)
    line = "#{where}: #{what}"
    @problems << line unless @problems.include?(line)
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

  def go(where, n, x, y)
    return problem(where, "no floor #{n}") if n >= @sc.floor_count
    inside(where, @floors[n], x, y, "go") if @floors[n]
  end

  private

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

  # Every branch of an event: run it again and again, each time taking the
  # next answer at the last wait that has one left (like an odometer).
  def walk(where, floor, ev, yes)
    answers = []
    loop do
      runner = PathRunner.new(self, where, answers)
      DtScript.new(FakeGame.new(self, where, floor, yes), runner, @lang).instance_eval(&ev.block)
      taken = runner.taken
      i = taken.length - 1
      i -= 1 while i >= 0 && taken[i][0] + 1 >= taken[i][1]
      break if i < 0
      answers = taken[0...i].map { |t| t[0] } + [taken[i][0] + 1]
    end
  rescue StandardError => e
    problem(where, "raises #{e.class}: #{e.message}")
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
