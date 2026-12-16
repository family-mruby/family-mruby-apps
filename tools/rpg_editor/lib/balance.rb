# frozen_string_literal: true

# The battle balance tab: the game's battles played over and over by the
# game's own engine (balance_sim.rb, in a process of its own), against the
# party each place is expected to see.
#
# The expectations ("the party comes to the cave at level 4, these three,
# wearing this, with these in the bag") are the editor's own data: they
# live in scenario/src/balance.json, which app_files leaves out (the store
# and device push install only app_files), so they stay on the PC and in
# git. Each place is a key: "MAP:N" for the map's N-th encounter, and
# "MAP:battle:ID,ID" for a battle an event starts. An expectation either
# says level, party, equip ({member: [4 names or null]}, else members.json's
# first equipment) and bag ({item: count}), or same_as: another key.
#
# A run is one job at a time: started with the expectations on screen
# (saved or not), read line by line as the process prints, stopped by
# ending the process.
require "json"
require "open3"
require "rbconfig"
require "digest"

module RpgEditor
  class Balance
    FILE = File.join("scenario", "src", "balance.json")
    SIM = File.join(__dir__, "balance_sim.rb")
    ABOUT = "The RPG editor's battle balance (tools/rpg_editor): how the party is expected to come to each place. " \
            "The editor's own data; not installed on the device (not in app_files)."
    SLOTS = %w[weapon armor shield helmet].freeze   # RdItems::SLOTS, a member's four places
    DEFAULTS = { "seed" => 1, "runs" => 200, "policy" => "basic" }.freeze
    MAX_RUNS = 5000
    MAX_STREAK = 50                 # battles in a row (0: not run)
    # What the summary calls too hard or too easy (percent of battles won,
    # percent of HP left after a win). Met on the way: a party meets many
    # in a row, so one lost in ten is already hard. A boss is met once.
    JUDGE = {
      "encounter" => { hard_win: 90, easy_win: 99.5, easy_hp: 90 },
      "battle" => { hard_win: 50, easy_win: 98, easy_hp: 60 }
    }.freeze

    def initialize(project)
      @p = project
      @job = nil
      @jlock = Mutex.new
    end

    def app = @p.app
    def path = File.join(app, FILE)

    # The places, the expectations, and what the screen needs to edit them
    # and draw the chart.
    def read
      text = File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : nil
      data = text ? JSON.parse(text) : {}
      list = places
      db = @p.db.read
      t = db[:tables]
      {
        file: FILE, version: version(text), regions: story_order(list["regions"], data["expect"] || {}),
        policies: list["policies"],
        seed: data["seed"] || DEFAULTS["seed"], runs: data["runs"] || DEFAULTS["runs"],
        policy: data["policy"] || DEFAULTS["policy"], expect: data["expect"] || {},
        problems: problems(data["expect"] || {}, db),
        levels: db[:levels], members: t["members"][:rows],
        monsters: t["monsters"][:rows].map { |m| m.slice("id", "name", "hp", "power", "armor", "speed", "exp", "acts") },
        items: t["items"][:rows].map { |i| i.slice("name", "kind", "who", "heal", "cure", "power", "armor") },
        judge: JUDGE
      }
    rescue JSON::ParserError => e
      raise Project::Refused, "#{FILE}: #{e.message}"
    end

    # body: {version, seed, runs, policy, expect}. Written whole, one place
    # a line (see #render); the version is the file's.
    def save(body)
      @p.lock.synchronize do
        text = File.exist?(path) ? File.read(path, encoding: Encoding::UTF_8) : nil
        if body["version"] && body["version"] != version(text)
          raise Project::Refused.new("#{FILE} was changed on disk since it was opened; open it again", 409)
        end

        old = text ? JSON.parse(text) : {}
        data = {
          "about" => old["about"] || ABOUT,
          "seed" => Integer(body.fetch("seed", old["seed"] || DEFAULTS["seed"])),
          "runs" => runs(body.fetch("runs", old["runs"] || DEFAULTS["runs"])),
          "policy" => policy(body.fetch("policy", old["policy"] || DEFAULTS["policy"])),
          "expect" => body.fetch("expect", old["expect"] || {})
        }
        raise Project::Refused, "expect must be an object" unless data["expect"].is_a?(Hash)

        bad = problems(data["expect"], @p.db.read)
        raise Project::Refused, "not written:\n#{bad.join("\n")}" unless bad.empty?

        new_text = render(data)
        written = new_text != text || body["force"] ? @p.write_files({ path => new_text }) : nil
        { written: written ? [FILE] : [], backup: written && @p.rel(written), version: version(new_text) }
      end
    rescue ArgumentError, TypeError => e
      raise Project::Refused, e.message
    end

    # One place a line, the keys in the order given: a hand edit and the
    # editor's write look the same.
    def render(data)
      lines = data.map do |k, v|
        next "  #{k.to_json}: #{inline(v)}" unless k == "expect"

        inner = v.map { |rk, rv| "    #{rk.to_json}: #{inline(rv)}" }
        inner.empty? ? %(  "expect": {}) : "  \"expect\": {\n#{inner.join(",\n")}\n  }"
      end
      "{\n#{lines.join(",\n")}\n}\n"
    end

    def inline(v)
      case v
      when Hash then "{#{v.map { |k, x| "#{k.to_json}: #{inline(x)}" }.join(', ')}}"
      when Array then "[#{v.map { |x| inline(x) }.join(', ')}]"
      else JSON.generate(v)
      end
    end

    # --- runs -----------------------------------------------------------------

    # body: {seed, runs, policy, expect, keys (default: every place),
    # streak (2 or more: each place of encounters also fought that many
    # times in a row, BalanceSim.play_streak)}.
    def start(body)
      @jlock.synchronize do
        raise Project::Refused.new("a run is going on; stop it first", 409) if @job && @job[:state] == "running"

        expect = body["expect"] || read[:expect]
        list = places["regions"]
        keys = body["keys"]
        list = list.select { |r| keys.include?(r["key"]) } if keys.is_a?(Array) && !keys.empty?
        bad = problems(expect, @p.db.read)
        raise Project::Refused, bad.join("\n") unless bad.empty?

        regions = list.filter_map do |r|
          ex = resolve(expect, r["key"])
          ex && r.merge("expect" => ex)
        end
        raise Project::Refused, "no place to run has an expectation" if regions.empty?

        streak = Integer(body["streak"] || 0)
        raise ArgumentError, "streak must be 0..#{MAX_STREAK}" unless streak.between?(0, MAX_STREAK)

        job = { "seed" => Integer(body["seed"] || 1), "runs" => runs(body["runs"] || DEFAULTS["runs"]),
                "policy" => policy(body["policy"] || DEFAULTS["policy"]), "streak" => streak, "regions" => regions }
        @job = spawn(job)
        status
      end
    rescue ArgumentError, TypeError => e
      raise Project::Refused, e.message
    end

    # The run's state and its rows (from: the first row wanted).
    def status(from = 0)
      j = @job
      return { state: "none" } unless j

      j[:lock].synchronize do
        { id: j[:id], state: j[:state], done: j[:rows].size + j[:streaks].size, total: j[:total], error: j[:error],
          seed: j[:seed], runs: j[:runs], policy: j[:policy], streak: j[:streak], seconds: ((j[:ended] || now) - j[:started]).round(1),
          rows: j[:rows][from..] || [], streaks: j[:streaks], summary: summary(j[:rows], j[:regions]) }
      end
    end

    def stop
      j = @job
      return status unless j

      j[:lock].synchronize do
        if j[:state] == "running"
          j[:state] = "stopped"
          j[:ended] = now
          begin
            Process.kill("TERM", j[:pid])
          rescue Errno::ESRCH
            nil
          end
        end
      end
      status
    end

    # Each place's rows together: the chance to win, weighted by how often
    # each group is met, and the judge's word.
    def summary(rows, regions)
      rows.group_by { |r| r["key"] }.map do |key, rs|
        reg = regions.find { |r| r["key"] == key } || {}
        ok = rs.reject { |r| r["error"] }
        p = ok.sum { |r| r["p"] }
        next { key: key, error: rs.find { |r| r["error"] }&.dig("error") } if p.zero?

        avg = ->(f) { ok.sum { |r| r["p"] * f.call(r) } / p }
        won = ok.select { |r| r["won"].positive? }
        wp = won.sum { |r| r["p"] }
        win = avg.call(->(r) { 100.0 * r["won"] / r["runs"] })
        hp = wp.zero? ? nil : 100 * won.sum { |r| r["p"] * r["hp"] } / wp
        mps = won.select { |r| r["mp"] }
        mp = mps.empty? ? nil : 100 * mps.sum { |r| r["p"] * r["mp"] } / mps.sum { |r| r["p"] }
        worst = ok.min_by { |r| [r["won"].to_f / r["runs"], r["hp"] || 0] }
        complete = reg["groups"] ? ok.size == reg["groups"].size : true
        { key: key, groups: ok.size, complete: complete, win: win.round(1), rounds: avg.call(->(r) { r["rounds"] }).round(1),
          hp: hp&.round, mp: mp&.round, worst: worst && { ids: worst["ids"], win: (100.0 * worst["won"] / worst["runs"]).round(1) },
          judge: complete ? judge(reg["kind"] || "encounter", win, hp) : nil }
      end
    end

    def judge(kind, win, hp)
      j = JUDGE[kind] || JUDGE["encounter"]
      return "hard" if win < j[:hard_win]
      return "easy" if win >= j[:easy_win] && hp && hp >= j[:easy_hp]

      "ok"
    end

    # --- helpers --------------------------------------------------------------

    # The places, as the engine reads them (balance_sim.rb list).
    def places
      out, err, st = Open3.capture3(RbConfig.ruby, SIM, "list", app)
      d = begin
        JSON.parse(out)
      rescue JSON::ParserError
        nil
      end
      raise Project::Refused, "the engine cannot list the battles: #{d && d['error'] || err}" unless st.success? && d

      d
    end

    # The places in the order the story reaches them: by the level the
    # party is expected to have there, then as the expectations are
    # written, then as the maps list them; a place with no expectation last.
    def story_order(regions, expect)
      keys = expect.keys
      regions.each_with_index.sort_by do |r, i|
        lv = resolve(expect, r["key"])&.fetch("level", nil)
        [lv.is_a?(Integer) ? lv : Float::INFINITY, keys.index(r["key"]) || keys.size, i]
      end.map(&:first)
    end

    def resolve(expect, key, seen = [])
      e = expect[key]
      return nil unless e.is_a?(Hash)
      return e unless e["same_as"]
      return nil if seen.include?(key)

      resolve(expect, e["same_as"], seen + [key])
    end

    # What in the expectations points at nothing, or does not fit.
    def problems(expect, db)
      members = db[:tables]["members"][:rows].map { |m| m["id"] }
      items = db[:tables]["items"][:rows].to_h { |i| [i["name"], i] }
      max = db[:levels].size
      out = []
      expect.each do |key, e|
        next out << "#{key}: not an object" unless e.is_a?(Hash)

        if e["same_as"]
          out << "#{key}: same_as #{e['same_as']} has no expectation of its own" unless resolve(expect, key)
          next
        end
        lv = e["level"]
        out << "#{key}: level must be 1..#{max}" unless lv.is_a?(Integer) && lv.between?(1, max)
        party = e["party"]
        out << "#{key}: party must name 1 to 4 members" unless party.is_a?(Array) && party.size.between?(1, 4)
        Array(party).each { |id| out << "#{key}: no member #{id}" unless members.include?(id) }
        (e["equip"] || {}).each do |id, eq|
          out << "#{key}: equip for #{id}, who is not in the party" unless Array(party).include?(id)
          next out << "#{key}: equip for #{id} must be 4 places" unless eq.is_a?(Array) && eq.size == 4

          eq.each_with_index do |n, i|
            next if n.nil? || n == ""

            it = items[n]
            if it.nil? then out << "#{key}: no item #{n}"
            elsif it["kind"] != SLOTS[i] then out << "#{key}: #{n} is not worn as #{SLOTS[i]}"
            end
          end
        end
        (e["bag"] || {}).each do |n, c|
          out << "#{key}: no item #{n}" unless items[n]
          out << "#{key}: #{n} count must be 0..99" unless c.is_a?(Integer) && c.between?(0, 99)
        end
      end
      out
    end

    def runs(v)
      n = Integer(v)
      raise ArgumentError, "runs must be 1..#{MAX_RUNS}" unless n.between?(1, MAX_RUNS)

      n
    end

    def policy(v)
      raise ArgumentError, "no policy #{v}" unless %w[attack basic thrifty].include?(v)

      v
    end

    def version(text) = text ? Digest::SHA256.hexdigest(text)[0, 16] : "none"
    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def spawn(job)
      stdin, stdout, wait = Open3.popen2(RbConfig.ruby, SIM, "run", app, err: File::NULL)
      j = { id: Time.now.strftime("%H%M%S%L"), pid: wait.pid, state: "running", rows: [], total: nil, error: nil,
            seed: job["seed"], runs: job["runs"], policy: job["policy"], streak: job["streak"], streaks: [], regions: job["regions"],
            started: now, ended: nil, lock: Mutex.new }
      stdin.write(JSON.generate(job))
      stdin.close
      Thread.new do
        stdout.each_line do |line|
          d = JSON.parse(line)
          j[:lock].synchronize do
            if d["row"] then j[:rows] << d["row"]
            elsif d["streak"] then j[:streaks] << d["streak"]
            elsif d["total"] then j[:total] = d["total"]
            elsif d["error"] then j[:error] = d["error"]
            end
          end
        end
        wait.value
        j[:lock].synchronize do
          if j[:state] == "running"
            j[:state] = j[:error] ? "error" : "done"
            j[:ended] = now
          end
        end
      rescue JSON::ParserError, IOError => e
        j[:lock].synchronize { j[:error] ||= e.message }
      ensure
        stdout.close unless stdout.closed?
      end
      j
    end
  end
end
