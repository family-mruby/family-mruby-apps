# frozen_string_literal: true

# Plays the game's battles over and over with the game's own engine
# (engine/battle.rb, as the board plays them), in its own process: the
# engine's classes stay out of the editor's server, and the server can stop
# a long run by ending this process.
#
#   ruby balance_sim.rb list APP_DIR
#       the places monsters are met: every map's encounters (read as the
#       engine reads them, RdMapDsl) and every battle an event starts
#       (battle :a, :b[, boss: true]), as one JSON object
#   ruby balance_sim.rb run APP_DIR < JOB.json
#       JOB: {"seed", "runs", "policy", "streak", "regions": [{"key", "groups": [...],
#       "expect": {"level", "party", "equip", "bag"}}]}; prints one JSON line
#       per group of monsters as it is done ({"row": ...}), then with
#       streak n (2 or more) one line per place of encounters ({"streak": ...}:
#       n battles in a row, no rest between, the groups met as often as they
#       are; the bag's herbs used as the policy uses them), then {"done": n}
#
# The player is a fake one with a fixed way of playing (POLICIES): it
# answers the engine's own questions (who acts how, at whom), so the battle
# runs as it does on the board, only with no screen and no waiting. The
# stage (pictures, sounds) is a fake that does nothing.
#
# Each group's runs start from srand(seed + crc32 of its region and
# monsters): the same seed gives the same table, whichever groups are run
# and in whatever order. Every run makes the party anew (its growth is
# rolled level by level, as in the game).
require "json"
require "zlib"
require "prism"
require_relative "engine_dir"

module BalanceSim
  POLICIES = {
    "attack" => { label: "戦うだけ", heal: nil, cure: false, spells: :none },
    "basic" => { label: "ふつう (弱れば回復、呪文も使う)", heal: 35, cure: true, spells: :when_better },
    "thrifty" => { label: "呪文を惜しむ (回復だけ使う)", heal: 30, cure: true, spells: :none }
  }.freeze
  ROUND_CAP = 150                 # a battle not over by then counts as drawn out

  module_function

  def load_engine(app)
    engine = File.join(RpgEditor::EngineDir.of!(app), "engine")
    %w[json items spells party scenario game walk script_view event battle sound].each do |n|
      load File.join(engine, "#{n}.rb")
    end
    sim_classes
  end

  # --- the places ---------------------------------------------------------

  def list(app)
    sc = RdScenario.new(File.join(app, "scenario", ""))
    game = JSON.parse(File.read(File.join(app, "scenario", "game.json")))
    regions = []
    game["maps"].each_with_index do |map, idx|
      dsl = sc.events(idx)
      Array(dsl&.foes).each_with_index do |(every, ids, most, area, region), i|
        regions << { key: "#{map}:#{i}", map: map, kind: "encounter", every: every, foes: ids, most: most,
                     area: area, region: region, line: encounter_lines(app, map)[i], groups: groups(ids, most) }
      end
      battles(app, map).each do |b|
        regions << { key: "#{map}:battle:#{b[:ids].join(',')}", map: map, kind: "battle", boss: b[:boss],
                     foes: b[:ids], line: b[:line], groups: [{ ids: b[:ids], p: 1.0 }] }
      end
    end
    { regions: regions, policies: POLICIES.transform_values { |v| v[:label] } }
  end

  # Every group `encounter` can meet and how likely it is: 1 to most
  # monsters (each count as likely), each drawn from the list (each entry
  # as likely), as RdWorld#foes draws them. A group is its ids in the
  # list's order.
  def groups(ids, most)
    k = ids.size
    out = Hash.new(0.0)
    (1..most).each do |n|
      (0...k).to_a.repeated_combination(n).each do |idx|
        counts = idx.tally
        ways = fact(n) / counts.values.map { |c| fact(c) }.inject(1, :*)
        key = idx.map { |i| ids[i] }
        out[key] += ways.to_f / (k**n) / most
      end
    end
    out.map { |g, p| { ids: g, p: p } }
  end

  def fact(n) = (1..n).inject(1, :*)

  def events_text(app, map)
    path = File.join(app, "scenario", "events", "#{map}.rb")
    File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : nil
  end

  def calls(app, map, name)
    text = events_text(app, map) or return []
    found = []
    walk = lambda do |node|
      return unless node

      found << node if node.is_a?(Prism::CallNode) && node.receiver.nil? && node.name == name
      node.compact_child_nodes.each { |c| walk.call(c) }
    end
    walk.call(Prism.parse(text).value)
    found
  end

  def encounter_lines(app, map) = calls(app, map, :encounter).map { |c| c.location.start_line }

  # The battles an event starts: [{ids, boss, line}] (only plain symbols).
  def battles(app, map)
    calls(app, map, :battle).filter_map do |c|
      args = c.arguments&.arguments || []
      ids = args.grep(Prism::SymbolNode).map(&:unescaped)
      next if ids.empty?

      kw = args.grep(Prism::KeywordHashNode).flat_map(&:elements)
      boss = kw.any? { |e| e.key.is_a?(Prism::SymbolNode) && e.key.unescaped == "boss" && e.value.is_a?(Prism::TrueNode) }
      { ids: ids, boss: boss, line: c.location.start_line }
    end
  end

  # --- running ------------------------------------------------------------

  def run(app, job, out)
    total, work = steps(app, job)
    out.puts JSON.generate({ total: total })
    work.each { |w| out.puts JSON.generate(w.call) }
    out.puts JSON.generate({ done: work.size })
  end

  # The run cut in pieces: [total, [a lambda per group (and per place of a
  # streak) returning its line ({row:} or {streak:})]]. Each piece seeds the
  # random numbers itself, so the pieces give the same lines in any order
  # and with anything else run between them (the browser version runs a few
  # at a time, between the page's requests).
  def steps(app, job)
    sc = RdScenario.new(File.join(app, "scenario", ""))
    policy = POLICIES.fetch(job["policy"] || "basic") { raise ArgumentError, "no policy #{job['policy']}" }
    runs = Integer(job["runs"] || 100)
    seed = Integer(job["seed"] || 1)
    streak = Integer(job["streak"] || 0)
    chained = streak >= 2 ? job["regions"].select { |r| r["kind"] == "encounter" } : []
    work = []
    job["regions"].each do |r|
      r["groups"].each do |g|
        work << lambda do
          row = begin
            play_group(sc, r, g, policy, runs, seed)
          rescue StandardError => e
            { error: e.message }
          end
          { row: row.merge(key: r["key"], ids: g["ids"], p: g["p"]) }
        end
      end
    end
    chained.each do |r|
      work << lambda do
        st = begin
          play_streak(sc, r, policy, runs, seed, streak)
        rescue StandardError => e
          { error: e.message }
        end
        { streak: st.merge(key: r["key"], n: streak) }
      end
    end
    [work.size, work]
  end

  # runs times: one party (made as the expectation says) fights n battles
  # of the place in a row, each group drawn as often as it is met, with no
  # rest between (the levels its winnings bring stay). How many get
  # through all n, how many battles they win on average, the HP left
  # after the last (of those through).
  def play_streak(sc, region, policy, runs, seed, n)
    srand(seed + Zlib.crc32("#{region['key']}|streak|#{n}"))
    ex = region["expect"] || raise("no expectation for #{region['key']}")
    groups = region["groups"]
    total_p = groups.sum { |g| g["p"] }
    kinds = groups.to_h { |g| [g["ids"], g["ids"].map { |id| sc.monster(id) }] }
    through = 0
    wins = 0
    hp = 0.0
    used = Hash.new(0)
    runs.times do
      game = make_party(sc, ex)
      before = game.bag.to_h { |name, c| [name, c] }
      won = 0
      n.times do
        x = rand * total_p
        g = groups.find { |q| (x -= q["p"]) <= 0 } || groups.last
        io = FakePlayer.new(game, sc, policy)
        b = SimBattle.new(game, io, FakeStage.new, kinds[g["ids"]], false, sc.items, sc.spells)
        io.battle = b
        result = begin
          b.run
        rescue DrawnOut
          :drawn
        end
        break unless result == RdBattle::WON

        won += 1
      end
      wins += won
      if won == n
        through += 1
        ms = game.party
        hp += ms.sum(&:hp).to_f / ms.sum(&:max_hp)
      end
      before.each { |name, c| used[name] += c - game.count(name) }
    end
    { runs: runs, through: through, wins: (wins.to_f / runs).round(2), hp: through.zero? ? nil : (hp / through).round(3),
      used: used.select { |_, v| v.positive? }.transform_values { |v| (v.to_f / runs).round(2) } }
  end

  def play_group(sc, region, group, policy, runs, seed)
    srand(seed + Zlib.crc32("#{region['key']}|#{group['ids'].join(',')}"))
    ex = region["expect"] || raise("no expectation for #{region['key']}")
    kinds = group["ids"].map { |id| sc.monster(id) }
    boss = region["boss"] == true
    t = { won: 0, lost: 0, drawn: 0, rounds: 0, hp: 0.0, mp: 0.0, mp_n: 0, fallen: 0, used: Hash.new(0) }
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    runs.times do
      game = make_party(sc, ex)
      before = game.bag.to_h { |name, c| [name, c] }
      io = FakePlayer.new(game, sc, policy)
      b = SimBattle.new(game, io, FakeStage.new, kinds, boss, sc.items, sc.spells)
      io.battle = b
      result = begin
        b.run
      rescue DrawnOut
        :drawn
      end
      t[:rounds] += b.rounds
      case result
      when RdBattle::WON
        t[:won] += 1
        s = b.left
        t[:hp] += s[:hp]
        t[:fallen] += s[:fallen]
        if s[:mp]
          t[:mp] += s[:mp]
          t[:mp_n] += 1
        end
      when :drawn then t[:drawn] += 1
      else t[:lost] += 1
      end
      before.each { |name, c| t[:used][name] += c - game.count(name) }
    end
    secs = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    w = t[:won]
    { runs: runs, won: w, lost: t[:lost], drawn: t[:drawn], rounds: (t[:rounds].to_f / runs).round(2),
      hp: w.zero? ? nil : (t[:hp] / w).round(3), mp: t[:mp_n].zero? ? nil : (t[:mp] / t[:mp_n]).round(3),
      fallen: w.zero? ? nil : (t[:fallen].to_f / w).round(2),
      used: t[:used].select { |_, v| v.positive? }.transform_values { |v| (v.to_f / runs).round(2) },
      ms: (secs * 1000).round }
  end

  # The party an expectation describes: its members at the level, wearing
  # what it says (members.json's first equipment otherwise), full; the bag.
  def make_party(sc, ex)
    lv = Integer(ex["level"] || 1)
    party = Array(ex["party"]).map do |id|
      m = sc.member(id)
      while m.level < lv && m.next_exp
        m.exp = m.next_exp
        m.level_up
      end
      eq = ex.dig("equip", id)
      if eq
        4.times { |i| m.take_off(i) }
        eq.each { |name| m.wear(name) if name && !name.empty? }
      end
      m.restore
      m
    end
    raise "no one in the party" if party.empty?

    game = RdGame.new(party, nil)
    (ex["bag"] || {}).each { |name, c| Integer(c).times { game.give(name) } }
    game
  end

  class DrawnOut < StandardError; end

  # The stage draws and sounds; here nothing is shown.
  class FakeStage
    # Kernel#open is private: CRuby sends a call of it with a receiver to
    # method_missing, mruby raises NoMethodError, so it is named here
    def open(*) = nil
    def method_missing(*) = nil
    def respond_to_missing?(*) = true
  end

  # These classes need the engine loaded first.
  def sim_classes
    return if const_defined?(:SimBattle, false)

    # RdBattle as it is; only counted: the rounds, and the party as the
    # last blow fell (before the winnings raise the levels).
    battle = Class.new(RdBattle) do
      attr_reader :rounds, :left

      def initialize(*)
        super
        @rounds = 0
      end

      private

      def play(orders)
        @rounds += 1
        raise BalanceSim::DrawnOut if @rounds > BalanceSim::ROUND_CAP

        super
      end

      def finish(result)
        hp = mhp = mp = mmp = fallen = 0
        @members.each do |m|
          hp += m.hp
          mhp += m.max_hp
          mp += m.mp
          mmp += m.max_mp
          fallen += 1 unless m.alive?
        end
        @left = { hp: hp.to_f / mhp, mp: mmp.zero? ? nil : mp.to_f / mmp, fallen: fallen }
        super
      end
    end
    const_set(:SimBattle, battle)
  end

  # Answers the engine's questions (RdBattle#ask_orders and the choices
  # under it) the way a plain player would. When a member is asked what to
  # do, the whole order is decided and its later answers (which monster,
  # which spell, on whom) are queued by name; each is found again in the
  # labels the engine offers.
  class FakePlayer
    attr_accessor :char_ms, :battle

    def initialize(game, sc, policy)
      @game = game
      @sc = sc
      @policy = policy
      @queue = []
      @planned = []                # who is being seen to this round
      @last = nil
    end

    def clear; end
    def say(_t); end
    def pause(_t); end
    def sleep(_ms); end

    def choose(text, labels, back)
      if text.end_with?("はどうする？")
        name = text.delete_suffix("はどうする？")
        i = @game.party.index { |m| m.name == name }
        if @last.nil? || i.nil? || i <= @last
          @planned = []
          @tries = Hash.new(0)
        end
        @last = i
        @queue = []
        # Asked again in the same round: the engine turned the order down
        # (it should not happen); a plain blow then, so it cannot go round.
        return RdBattle::FIGHT if i.nil? || (@tries[i] += 1) > 2

        return order(@game.party[i])
      end
      want = @queue.shift
      j = want && labels.index(want)
      j || 0
    end

    private

    def foes = @battle.foes.select(&:alive?)
    def party = @game.party

    # The command for m; its later answers go on the queue.
    def order(m)
      p = @policy
      if p[:heal]
        hurt = party.select { |x| x.alive? && x.hp * 100 < x.max_hp * p[:heal] && !@planned.include?(x) }
        unless hurt.empty?
          t = hurt.min_by { |x| x.hp.to_f / x.max_hp }
          all = spells(m).find { |s| s["kind"] == "heal" && s["all"] && m.mp >= s["mp"] }
          one = spells(m).find { |s| s["kind"] == "heal" && !s["all"] && m.mp >= s["mp"] }
          if all && hurt.size >= 2
            @planned.concat(hurt)
            return spell(all, nil)
          end
          if one
            @planned << t
            return spell(one, t.name)
          end
          tool = heal_tool(t)
          if tool
            @planned << t
            return use(tool, t.name)
          end
        end
      end
      if p[:cure]
        sick = party.find { |x| x.alive? && x.poisoned? && !@planned.include?(x) }
        if sick
          s = spells(m).find { |x| x["kind"] == "cure" && m.mp >= x["mp"] }
          tool = tools.find { |n| @sc.items[n]["cure"] }
          if s || tool
            @planned << sick
            return s ? spell(s, sick.name) : use(tool, sick.name)
          end
        end
      end
      target = foes.min_by(&:hp)
      if p[:spells] == :when_better && target
        hurt = spells(m).select { |s| s["kind"] == "hurt" && m.mp >= s["mp"] }
        blow = blow(m, target)
        all = hurt.select { |s| s["all"] }.max_by { |s| avg(s) }
        if all && foes.size >= 2 && avg(all) * foes.size > blow * 1.5
          return spell(all, nil)
        end
        one = hurt.reject { |s| s["all"] }.max_by { |s| avg(s) }
        return spell(one, target.label) if one && avg(one) > blow * 1.5
      end
      @queue << target.label if target
      RdBattle::FIGHT
    end

    def spell(s, on)
      @queue << s["name"]
      @queue << on if on
      RdBattle::SPELL
    end

    def use(tool, on)
      @queue << tool << on
      RdBattle::TOOL
    end

    # The battle spells the engine offers m (RdBattle#ask_spell's list).
    def spells(m) = m.spells.select { |s| RdSpells.battle?(s) }.first(RdBattle::SHOWN)

    # The tools the engine offers (RdBattle#ask_tool's list).
    def tools
      @game.bag.map(&:first).select { |n| @sc.items.tool?(n) }.first(RdBattle::SHOWN)
    end

    # The least healing tool that makes up what t lacks, else the most.
    def heal_tool(t)
      list = tools.select { |n| @sc.items[n]["heal"] }.sort_by { |n| @sc.items[n]["heal"] }
      need = t.max_hp - t.hp
      list.find { |n| @sc.items[n]["heal"] >= need } || list.last
    end

    def avg(s) = (s["range"][0] + s["range"][1]) / 2.0

    # About what a blow of m does to foe (RdBattle#damage on average).
    def blow(m, foe)
      base = m.power - foe.armor / 2
      base < 2 ? 0.5 : base / 2 + base / 8.0
    end
  end
end

if $PROGRAM_NAME == __FILE__
  Encoding.default_external = Encoding::UTF_8
  $stdout.sync = true
  mode, app = ARGV
  abort "usage: balance_sim.rb list|run APP_DIR" unless app && %w[list run].include?(mode)
  app = File.expand_path(app)
  begin
    BalanceSim.load_engine(app)
    if mode == "list"
      puts JSON.generate(BalanceSim.list(app))
    else
      BalanceSim.run(app, JSON.parse($stdin.read), $stdout)
    end
  rescue StandardError, ScriptError => e
    puts JSON.generate({ error: "#{e.class}: #{e.message}" })
    exit 1
  end
end
