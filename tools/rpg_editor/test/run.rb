# frozen_string_literal: true

# The RPG editor's checks, against a game's real files.
#
#   ruby tools/rpg_editor/test/run.rb [APP_DIR]     (default apps/rpg_demo; rake rpg_editor)
#
# 1. Every map and events file read and written back in memory is the same bytes.
# 2. Over HTTP, every map opened and saved unchanged (written, not skipped)
#    leaves `git status` of the game's scenario/ empty.
# 3. A save that make_maps.rb refuses writes nothing.
# 4. Exits and placed things changed and changed back give the same text.
# 5. The server refuses other hosts and changes without its header.
# 6. Every JSON file of scenario/ read and written back is the same bytes; the
#    tables saved unchanged over HTTP leave git status empty.
# 7. A rename of each kind reaches every place that names it, and renaming
#    back gives the files as they were; a row still used is not dropped; a
#    row added and dropped again leaves no trace; a malformed row and an old
#    version are refused.
# 8. Every name in the game points at something (Refs), none is made at run time.
# 9. Every events file reads as objects and blocks with nothing left as Ruby
#    (every condition form of the event words and the value blocks too),
#    and written back from them is the same bytes; saved unchanged over HTTP,
#    git status stays empty. A block added and taken away again, an object
#    added and dropped, leave no trace; a "Ruby" box comes back as it was;
#    text too wide or too long for the window is found; a name that points
#    at nothing, a map that is not there, broken Ruby and an old version are
#    refused.
# 10. A save from before a rename continues (old_save.rb, the game's engine).
# 11. Battle balance: the expectations file is not installed on the device
#    (app_files), reads and writes back the same bytes (also saved over
#    HTTP); the engine's battles with one seed give the same table twice;
#    Lv 1 beats one monster of the first land and loses to the last boss;
#    a run over HTTP can be followed and stopped. A rename reaches the
#    expectations (a name that is a key keeps its place), a thing they use
#    is not dropped, and the places come in the story's order.
# 12. Tiles and pictures, settings: every .tiles reads and writes back the
#    same (also saved over HTTP); a tile added and dropped gives the file
#    back; a character on the maps is not dropped; the looks reordered and
#    back, a used look not dropped; only CC0 credits; game.json and the
#    .app.toml saved unchanged, changed and changed back leave no diff, and
#    wrong values are refused; text too wide is found; make_maps.rb and
#    bake_gfx.rb bake the same bytes as committed.
Encoding.default_external = Encoding::UTF_8
require "json"
require "net/http"
require_relative "../server"

app = File.expand_path(ARGV[0] || File.join(__dir__, "..", "..", "..", "apps", "rpg_demo"))
project = RpgEditor::Project.new(app)
failures = []
check = lambda do |what, ok|
  puts "#{ok ? 'ok  ' : 'FAIL'} #{what}"
  failures << what unless ok
end
git_dirty = -> { `git -C #{project.root.inspect} status --porcelain -- #{File.join(app, 'scenario').inspect}`.strip }

abort "#{project.rel(app)}/scenario has changes already; commit or stash them first:\n#{git_dirty.call}" unless git_dirty.call.empty?

maps = project.game["maps"]

# 1. in memory
maps.each do |m|
  path = project.map_path(m)
  check.call("#{m}.txt reads and writes back the same", RdMapText.read(path).to_s == File.read(path))
  ev = project.events_path(m)
  next unless File.exist?(ev)

  check.call("events/#{m}.rb reads and writes back the same", RpgEditor::EventsText.read(ev).to_s == File.read(ev))
end

# 6. JSON in memory
Dir[File.join(app, "scenario", "*.json")].sort.each do |f|
  text = File.read(f)
  jt = RpgEditor::JsonText.new(text)
  check.call("#{File.basename(f)} reads and writes back the same",
             jt.data == JSON.parse(text) && jt.write(jt.data) == text)
end

# 8. names
refs = RpgEditor::Refs.new(app)
check.call("every name points at something (#{refs.uses.count { |u| u.how == :ref }} followed)", refs.dangling.empty?)
check.call("no name is made at run time where one is expected", refs.dynamic.empty?)

# 9. events in memory
maps.each do |m|
  ev = project.events_path(m)
  next unless File.exist?(ev)

  text = File.read(ev)
  es = RpgEditor::EventScript.new(text)
  rubies = 0
  count = lambda do |list|
    Array(list).each do |b|
      rubies += 1 if b["t"] == "ruby"
      count.call(b["then"])
      count.call(b["else"])
      Array(b["elifs"]).each { |e| count.call(e["body"]) }
      Array(b["whens"]).each { |w| count.call(w["body"]) }
    end
  end
  es.objects.each { |o| rubies += 1 if o[:kind] == "ruby"; count.call(o[:model]["body"]) }
  back = es.write(es.objects.map { |o| { "index" => o[:index], "model" => JSON.parse(JSON.generate(o[:model])) } })
  check.call("events/#{m}.rb: #{es.objects.size} objects as blocks (#{rubies} left as Ruby), written back the same",
             rubies.zero? && back == text)
end
ruby_text = <<~RUBY
  # a file the editor reads only in part
  music :town
  helper = 3

  person :p, look: "Mage-Red", at: [1, 2] do
    say "one"   # a note at the end of a line
    3.times { |i| say "n" }
    if flags[:a] || flags[:b] && flags[:c]
      say "either"
    end
    # a comment of its own
    if bag.has?("薬草")
      x = <<~T
        a heredoc
      T
      say x
    end
  end
RUBY
es = RpgEditor::EventScript.new(ruby_text)
person = es.objects.find { |o| o[:kind] == "person" }
boxes = []
walk = lambda do |list|
  Array(list).each do |b|
    boxes << b["code"] if b["t"] == "ruby"
    walk.call(b["then"])
  end
end
walk.call(person[:model]["body"])
m2 = JSON.parse(JSON.generate(person[:model]))
m2["body"][0] = { "t" => "say", "text" => "changed" }
out = es.write([{ "index" => person[:index], "model" => m2 }])
check.call("Ruby boxes (#{boxes.size}: a line with a note, a block, || and && mixed, a heredoc, a say of a variable) and the lines the editor " \
           "does not know come back as they were when a block beside them changes",
           boxes.size == 5 && out == ruby_text.sub('say "one"   # a note at the end of a line', 'say "changed"') &&
           es.write(es.objects.map { |o| { "index" => o[:index], "model" => o[:model] } }) == ruby_text)
# The event words (E6): every condition form and the blocks that write a
# value become blocks, and come back the same; mixed forms stay Ruby.
words_text = <<~RUBY
  person :p, look: "Mage-Red", at: [1, 2] do
    if flags[:a] || me.self[:b] || me.first_time?
      vars[:talks] += 1
      vars[:talks] -= 2
      vars[:n] = -3
      flags[:q] = true
      me.self[:done] = false
    elsif vars[:talks] >= 3 && party[:mina].level < 5 && party.leader.hp != 0 && party[:yuu].mp <= 2
      say "a"
    elsif !party[:mina].poisoned? && party.leader.alive? && party[:yuu].equipped?("棍棒") && party.size > 1 && !party.include?(:rita)
      say "b"
    elsif bag["薬草"] == 2 && !bag.has?("毒消し草") && money >= 10 && player.facing == :up && player.in?(:town)
      say "c"
    elsif stats.wins > 3 && stats.play_time >= 60 && party.leader.knows?("ヒバナ") && !battle(:jelly)
      say "d"
    end
  end
RUBY
wes = RpgEditor::EventScript.new(words_text)
wm = wes.objects[0][:model]
terms = [wm["body"][0]["cond"]] + wm["body"][0]["elifs"].map { |e| e["cond"] }
kinds = terms.flatten.map { |t| t["c"] }.uniq.sort
sets = wm["body"][0]["then"].map { |b| b["t"] }
check.call("every condition form (#{kinds.size}: #{kinds.join(' ')}) and the value blocks (#{sets.uniq.join(' ')}) " \
           "are blocks, || is one, and written back the same",
           kinds.size == 17 && sets == %w[var var var flagset selfset] && wm["body"][0]["or"] == true &&
           RpgEditor::EventScript.gen(JSON.parse(JSON.generate(wm))) == words_text.chomp)
boxed = ["if !(money > 3)\nend", "if money > 3 || flags[:a] && flags[:b]\nend", "if flags[:a] == true\nend",
         "if flag?(:a)\nend", "vars[:a] = \"x\"", "vars[:a] *= 2"]
check.call("the old words, mixed ||/&&, a negated comparison and a value other than a number or true/false stay Ruby",
           boxed.all? do |c|
             RpgEditor::EventScript.new("arrive do\n#{c.gsub(/^/, '  ')}\nend\n").objects[0][:model]["body"][0]["t"] == "ruby"
           end)
recs = RpgEditor::Refs.new(app, events: { "x" => words_text + "set :q\n" })
check.call("the records: a flag, var or me.self name only ever read is told (#{recs.unwritten.map(&:name).join(', ')})",
           recs.unwritten.map(&:name).sort == %w[a x:1:b] && RpgEditor::Refs.new(app).unwritten.empty?)
check.call("the names read through the views are followed (party[:mina], equipped?, knows?, bag[...])",
           %w[member item spell].all? { |k| recs.uses.any? { |u| u.kind == k && u.how == :ref && u.where.include?(".") } })
# The verbs (E7): every one is a block and comes back the same.
verbs_text = <<~RUBY
  person :p, look: "Mage-Red", at: [1, 2], gone: :a, appear: :b do
    wait 500
    shake
    shake 800
    se :chest
    bgm :boss
    bgm
    balloon :p, :surprise
    balloon me, :heart
    balloon :player, :question
    move :p, :up, :up, :left
    move me, :down
    turn :p, :left
    face_player
    fade_out
    fade_in
    flash
    heal :all, 10
    hurt :yuu, 5
    exp :all, 100
    level_up :yuu
    learn :yuu, "ヒバナ"
    equip :yuu, "棍棒"
    vars[:n] = number "いくつ？", max: 99
    if pick_item("どれを？") == "薬草"
      game_over
    end
    save_menu
  end
RUBY
vm = RpgEditor::EventScript.new(verbs_text).objects[0][:model]
vts = vm["body"].map { |b| b["t"] }.uniq
check.call("the verbs (#{vts.size - 1} kinds, person appear:, pick_item) are blocks and written back the same",
           vts.size == 20 && !vts.include?("ruby") && vm["appear"] == "b" &&
           vm["body"].find { |b| b["t"] == "if" }["cond"][0]["c"] == "pick" &&
           RpgEditor::EventScript.gen(JSON.parse(JSON.generate(vm))) == verbs_text.chomp)
vrefs = RpgEditor::Refs.new(app, events: { "x" => verbs_text })
check.call("the verbs' names are followed (members but not :all, the spell learnt, the item worn) and nothing dangles",
           vrefs.uses.any? { |u| u.kind == "spell" && u.where == "learn" } &&
           vrefs.uses.any? { |u| u.kind == "item" && u.where == "equip" } &&
           vrefs.uses.none? { |u| u.name == "all" } && vrefs.dangling.empty? &&
           vrefs.records.any? { |r| r.name == "b" && r.reads.size == 1 })
win = project.events.window
check.call("the window is read from the engine (#{win[:text_w]} px, #{win[:lines]} lines, #{win[:font]})",
           win[:text_w] == 382 && win[:lines] == 3 && win[:full] == 12)
check.call("a line wider than the window and a fourth line are found, a line that fits is not",
           project.events.overflow("あ" * 32, win).to_s.include?("384 px") &&
           project.events.overflow("a\nb\nc\nd", win).to_s.include?("4 lines") &&
           project.events.overflow("あ" * 31 + "\nb\nc", win).nil?)
found = maps.sum { |m| File.exist?(project.events_path(m)) ? project.events.warnings(RpgEditor::EventScript.new(File.read(project.events_path(m)))).size : 0 }
check.call("the game's own text: #{found} say that does not fit (castle's arrive, four lines)", found == 1)

# 10. an old save
out = `#{RbConfig.ruby.inspect} #{File.join(__dir__, 'old_save.rb').inspect} #{app.inspect} 2>&1`
out.each_line { |l| check.call("engine: #{l.sub(/\A(ok|FAIL)\s+/, '').strip}", l.start_with?("ok")) }
check.call("engine: the old-save checks ran", out.lines.size >= 8)

# 4. edits undone
maps.each do |m|
  path = project.map_path(m)
  text = File.read(path)
  t = RdMapText.new(text, path)
  exits = t.exits.map(&:to_h)
  edge = t.edge&.to_h
  t.set_commands(exits + [{ x: 0, y: 0, map: m, tx: 1, ty: 1 }], nil)
  t2 = RdMapText.new(t.to_s, path)
  added = t2.exits.size == exits.size + 1 && t2.edge.nil?
  t2.set_commands(t2.exits.map(&:to_h).first(exits.size), edge)
  check.call("#{m}: an exit added and the edge dropped, then put back, gives the same text", added && t2.to_s == text)
  ev = project.events_path(m)
  next unless File.exist?(ev)

  e = RpgEditor::EventsText.read(ev)
  objs = e.objects
  next if objs.empty?

  e.move(objs.map { |o| { line: o[:line], x: o[:x], y: o[:y], to_x: o[:x] + 1, to_y: o[:y] + 2 } })
  moved = e.objects.zip(objs).all? { |a, b| a[:x] == b[:x] + 1 && a[:y] == b[:y] + 2 }
  e.move(objs.map { |o| { line: o[:line], x: o[:x] + 1, y: o[:y] + 2, to_x: o[:x], to_y: o[:y] } })
  check.call("#{m}: #{objs.size} placed things moved and moved back give the same text",
             moved && e.to_s == File.read(ev))
end

# 2, 3, 5 over HTTP
server = RpgEditor.start(app, port: 0, quiet: true)
th = Thread.new { server.run }
http = Net::HTTP.new("127.0.0.1", server.port)
req = lambda do |klass, path, body = nil, headers = { "X-Rpg-Editor" => "1" }|
  r = klass.new(path, { "Content-Type" => "application/json", "Host" => "localhost:#{server.port}" }.merge(headers))
  r.body = JSON.generate(body) if body
  res = http.request(r)
  [res.code.to_i, (JSON.parse(res.body) rescue res.body)]
end
begin
  maps.each do |m|
    code, d = req.call(Net::HTTP::Get, "/api/maps/#{m}")
    next check.call("GET #{m}", false) unless code == 200

    code, r = req.call(Net::HTTP::Put, "/api/maps/#{m}",
                       { rows: d["rows"], exits: d["exits"], edge: d["edge"], moves: [], version: d["version"],
                         force: true })
    check.call("PUT #{m} unchanged (written: #{code == 200 ? r['written'].size : r})", code == 200 && r["written"].size >= 1)
  end
  check.call("after saving every map unchanged, git status of scenario/ is empty", git_dirty.call.empty?)

  m = maps.first
  _, d = req.call(Net::HTTP::Get, "/api/maps/#{m}")
  before = File.read(project.map_path(m))
  rows = d["rows"].dup
  rows[0] = "\u0001" + rows[0][1..]
  code, = req.call(Net::HTTP::Put, "/api/maps/#{m}", { rows: rows, version: d["version"] })
  check.call("a control character in a row is refused (#{code})", code == 422)
  ex = d["exits"].first || { "x" => 0, "y" => 0 }
  code, r = req.call(Net::HTTP::Put, "/api/maps/#{m}",
                     { rows: d["rows"], exits: d["exits"] + [{ x: ex["x"], y: ex["y"], map: m, tx: -5, ty: -5 }],
                       edge: d["edge"], version: d["version"] })
  check.call("an exit to a square one cannot stand on is refused by make_maps.rb (#{code})",
             code == 422 && r["error"].to_s.include?("cannot be stood on"))
  check.call("... and nothing was written", File.read(project.map_path(m)) == before && git_dirty.call.empty?)
  code, = req.call(Net::HTTP::Put, "/api/maps/#{m}", { rows: d["rows"], version: "0" })
  check.call("a save over a file changed since it was opened is refused (#{code})", code == 409)

  # 9. events over HTTP
  maps.each do |m|
    next unless File.exist?(project.events_path(m))

    code, ed = req.call(Net::HTTP::Get, "/api/events/#{m}")
    next check.call("GET events #{m}", false) unless code == 200

    changes = ed["objects"].map { |o| { index: o["index"], model: o["model"] } }
    code, r = req.call(Net::HTTP::Put, "/api/events/#{m}", { version: ed["version"], changes: changes, force: true })
    check.call("PUT events #{m}: every object sent back as it was (#{code})", code == 200 && r["written"].size == 1)
  end
  check.call("after saving every events file unchanged, git status of scenario/ is empty", git_dirty.call.empty?)

  ev_put = lambda do |map, &edit|
    _, ed = req.call(Net::HTTP::Get, "/api/events/#{map}")
    changes = edit.call(ed["objects"])
    req.call(Net::HTTP::Put, "/api/events/#{map}", { version: ed["version"], changes: changes })
  end
  path = project.events_path("castle")
  before = File.read(path)
  soldier = nil
  code, = ev_put.call("castle") do |objs|
    soldier = objs.find { |o| o["model"]["id"] == "soldier" }
    sm = JSON.parse(JSON.generate(soldier["model"]))
    sm["body"] << { "t" => "if", "unless" => false, "cond" => [{ "c" => "has", "item" => "薬草" }],
                   "then" => [{ "t" => "take", "item" => "薬草" }, { "t" => "say", "text" => "薬草をもらった。" }],
                   "elifs" => [], "else" => nil }
    [{ index: soldier["index"], model: sm }]
  end
  added = File.read(path)
  lines = "  if bag.has?(\"薬草\")\n    take \"薬草\"\n    say \"薬草をもらった。\"\n  end\n"
  check.call("a block added (#{code}) writes only its lines, as one would write them by hand",
             code == 200 && added.include?("くれるぞ。」\"\n#{lines}end\n") && added.sub(lines, "") == before)
  code, = ev_put.call("castle") { |objs| [{ index: soldier["index"], model: soldier["model"] }] }
  check.call("... and taken away again (#{code}): git status of scenario/ is empty", code == 200 && git_dirty.call.empty?)
  code, = ev_put.call("castle") { [{ index: nil, model: { kind: "chest", x: 3, y: 3, item: "薬草", gold: nil } }] }
  added = File.read(path).include?("chest at: [5, 3], gold: 300\nchest at: [3, 3], item: \"薬草\"\n")
  code2, = ev_put.call("castle") { |objs| [{ index: objs.find { |o| o["model"]["x"] == 3 && o["model"]["kind"] == "chest" }["index"], model: nil }] }
  check.call("a chest added after the last chest (#{code}) and dropped (#{code2}) leaves git status empty",
             code == 200 && added && code2 == 200 && git_dirty.call.empty?)
  {
    "an item that does not exist" => ->(m) { m["body"] << { "t" => "give", "item" => "無い草" } },
    "a monster that does not exist" => ->(m) { m["body"] << { "t" => "battle", "foes" => ["nobody"], "boss" => false } },
    "a warp to no map" => ->(m) { m["body"] << { "t" => "warp", "map" => "nowhere", "x" => 1, "y" => 1, "dir" => nil } },
    "a look that does not exist" => ->(m) { m["look"] = "Nobody" },
    "a sound effect that does not exist" => ->(m) { m["body"] << { "t" => "se", "name" => "boom" } },
    "a balloon that does not exist" => ->(m) { m["body"] << { "t" => "balloon", "id" => nil, "kind" => "wink" } },
    "a spell that does not exist" => ->(m) { m["body"] << { "t" => "learn", "id" => "yuu", "spell" => "無い呪文" } },
    "a Ruby box that closes the block early" => ->(m) { m["body"] << { "t" => "ruby", "code" => "end\nsay 1" } },
    "Ruby that does not parse" => ->(m) { m["body"] << { "t" => "ruby", "code" => "say(" } }
  }.each do |what, edit|
    code, r = ev_put.call("castle") do |objs|
      sm = JSON.parse(JSON.generate(objs.find { |o| o["model"]["id"] == "soldier" }["model"]))
      edit.call(sm)
      [{ index: objs.find { |o| o["model"]["id"] == "soldier" }["index"], model: sm }]
    end
    check.call("#{what} is refused (#{code}: #{r.is_a?(Hash) ? r['error'].to_s.lines.last.to_s.strip[0, 70] : r})",
               code == 422 && git_dirty.call.empty?)
  end
  code, r = ev_put.call("castle") { [{ index: nil, model: { kind: "ruby", code: "lights :on" } }] }
  check.call("Ruby the engine cannot run is refused by the engine (#{code}: #{r.is_a?(Hash) ? r['error'].to_s[0, 70] : r})",
             code == 422 && r["error"].to_s.include?("engine") && git_dirty.call.empty?)
  _, evd = req.call(Net::HTTP::Get, "/api/events/castle")
  code, = req.call(Net::HTTP::Put, "/api/events/castle", { version: "0", changes: [] })
  check.call("a save over an events file changed since it was opened is refused (#{code})", code == 409)
  check.call("GET events gives the names to pick from",
             evd["names"]["items"].include?("薬草") && evd["names"]["flags"].include?("quest") && evd["names"]["maps"].include?("field"))

  # 6, 7 the database
  db_body = lambda do |dbd, force: false|
    b = { "version" => dbd["version"], "levels" => dbd["levels"] }
    b["force"] = true if force
    dbd["tables"].each { |t, v| b[t] = v["rows"].each_with_index.map { |r, i| { "orig" => i, "row" => r } } }
    b
  end
  _, dbd = req.call(Net::HTTP::Get, "/api/db")
  code, r = req.call(Net::HTTP::Put, "/api/db", db_body.call(dbd, force: true))
  check.call("PUT /api/db unchanged (written: #{code == 200 ? r['written'].size : r})", code == 200 && r["written"].size == 4)
  check.call("after saving the tables unchanged, git status of scenario/ is empty", git_dirty.call.empty?)

  {
    "item" => ["銅の鍵", "青銅の鍵"], "item " => ["棍棒", "木の棒"], "spell" => ["ヒバナ", "ヒノコ"],
    "monster" => ["spider", "kumo"], "member" => ["mina", "minako"]
  }.each do |kind, (from, to)|
    kind = kind.strip
    before = RpgEditor::Refs.new(app).uses_of(kind, from).count { |u| u.how == :ref }
    _, plan = req.call(Net::HTTP::Post, "/api/db/rename/plan", { kind: kind, from: from, to: to })
    code, r = req.call(Net::HTTP::Post, "/api/db/rename", { kind: kind, from: from, to: to, version: plan["version"] })
    now = RpgEditor::Refs.new(app)
    ok = code == 200 && now.uses_of(kind, from).none? { |u| u.how == :ref } &&
         now.uses_of(kind, to).count { |u| u.how == :ref } == before && now.dangling.empty?
    check.call("rename #{kind} #{from} -> #{to}: #{plan['edits']&.size} lines, #{before} uses, none left (#{code})", ok)
    _, plan = req.call(Net::HTTP::Post, "/api/db/rename/plan", { kind: kind, from: to, to: from })
    code, = req.call(Net::HTTP::Post, "/api/db/rename", { kind: kind, from: to, to: from, version: plan["version"] })
    check.call("... and back: git status of scenario/ is empty (#{code})", code == 200 && git_dirty.call.empty?)
  end
  # The battle balance's expectations name members and items too (E5).
  bpath = File.join(app, RpgEditor::Balance::FILE)
  bbefore = File.read(bpath)
  {
    "item" => ["薬草", "やくそう"], "member" => ["garo", "garoo"]
  }.each do |kind, (from, to)|
    n = RpgEditor::Refs.new(app).uses_of(kind, from).count { |u| u.file.end_with?("balance.json") }
    _, plan = req.call(Net::HTTP::Post, "/api/db/rename/plan", { kind: kind, from: from, to: to })
    code, = req.call(Net::HTTP::Post, "/api/db/rename", { kind: kind, from: from, to: to, version: plan["version"] })
    b = JSON.parse(File.read(bpath))["expect"]
    keyed = kind == "item" ? b["field:1"]["bag"].keys == [to, "毒消し草"] : b["field:1"]["equip"].keys == ["yuu", to]
    bal_ok = project.balance.read[:problems].empty?
    _, plan = req.call(Net::HTTP::Post, "/api/db/rename/plan", { kind: kind, from: to, to: from })
    code2, = req.call(Net::HTTP::Post, "/api/db/rename", { kind: kind, from: to, to: from, version: plan["version"] })
    check.call("rename #{kind} #{from} -> #{to} reaches balance.json (#{n} uses; a key keeps its place; " \
               "the expectations still read) and back (#{code}, #{code2})",
               n.positive? && code == 200 && keyed && bal_ok && code2 == 200 && File.read(bpath) == bbefore && git_dirty.call.empty?)
  end
  _, dbd = req.call(Net::HTTP::Get, "/api/db")
  b = db_body.call(dbd)
  b["items"] = b["items"].reject { |e| e["row"]["name"] == "毒消し草" }
  code, r = req.call(Net::HTTP::Put, "/api/db", b)
  check.call("dropping an item the expectations use is refused, naming balance.json among the places (#{code})",
             code == 422 && r["error"].include?("balance.json") && git_dirty.call.empty?)
  _, plan = req.call(Net::HTTP::Post, "/api/db/rename/plan", { kind: "item", from: "薬草", to: "上薬草" })
  check.call("a rename onto a name that is taken is refused", plan.is_a?(Hash) && plan["error"].to_s.include?("already"))
  code, = req.call(Net::HTTP::Post, "/api/db/rename", { kind: "item", from: "薬草", to: "やくそう", version: "0" })
  check.call("a rename from an old list is refused (#{code})", code == 409 && git_dirty.call.empty?)

  _, dbd = req.call(Net::HTTP::Get, "/api/db")
  b = db_body.call(dbd)
  b["items"] = b["items"].reject { |e| e["row"]["name"] == "銅の鍵" }
  code, r = req.call(Net::HTTP::Put, "/api/db", b)
  check.call("dropping a used item is refused, saying where (#{code})",
             code == 422 && r["error"].include?("key_item") && r["error"].include?("cave.rb") && git_dirty.call.empty?)
  b = db_body.call(dbd)
  b["items"].insert(3, { "orig" => nil, "row" => { "name" => "試しの草", "kind" => "tool", "price" => 5, "heal" => 5 } })
  code, = req.call(Net::HTTP::Put, "/api/db", b)
  added = File.read(File.join(app, "scenario", "items.json")).include?("試しの草")
  _, d2 = req.call(Net::HTTP::Get, "/api/db")
  code2, = req.call(Net::HTTP::Put, "/api/db", db_body.call(d2).tap { |x| x["items"].reject! { |e| e["row"]["name"] == "試しの草" } })
  check.call("a row added (#{code}) and dropped again (#{code2}) leaves git status empty",
             code == 200 && added && code2 == 200 && git_dirty.call.empty?)
  b = db_body.call(dbd)
  b["monsters"][0]["row"] = b["monsters"][0]["row"].merge("hp" => "many")
  code, = req.call(Net::HTTP::Put, "/api/db", b)
  check.call("a malformed row is refused (#{code})", code == 422 && git_dirty.call.empty?)
  b = db_body.call(dbd)
  b["members"][0]["row"] = b["members"][0]["row"].merge("equip" => ["布の服", nil, nil, nil])
  code, = req.call(Net::HTTP::Put, "/api/db", b)
  check.call("armour in the weapon's place is refused (#{code})", code == 422 && git_dirty.call.empty?)
  code, = req.call(Net::HTTP::Put, "/api/db", db_body.call(dbd).merge("version" => "0"))
  check.call("a save over tables changed since they were opened is refused (#{code})", code == 409)

  code, = req.call(Net::HTTP::Get, "/api/project", nil, { "Host" => "example.com" })
  check.call("another Host is refused (#{code})", code == 403)
  code, = req.call(Net::HTTP::Post, "/api/bake", {}, { "X-Rpg-Editor" => "0" })
  check.call("a change without X-Rpg-Editor: 1 is refused (#{code})", code == 403)
  code, d = req.call(Net::HTTP::Post, "/api/maps/#{m}/render", { rows: d["rows"] })
  check.call("render gives every square (#{code})", code == 200 && d["wrong"].empty? && d["cells"].size == project.summary[:maps].first[:height])
ensure
  server.stop
  th.join(2)
end

# 11. battle balance
require "open3"
require "rbconfig"
require File.join(project.root, "tools", "manifest")
bal = project.balance
installed = Manifest.install_files(Manifest.load(app))
check.call("the expectations (#{RpgEditor::Balance::FILE}) are not installed on the device " \
           "(#{installed.size} files installed, scenario/ ones: #{installed.count { |f| f.start_with?('scenario/') }})",
           File.exist?(bal.path) && !installed.include?(RpgEditor::Balance::FILE) &&
           installed.none? { |f| f.start_with?("scenario/src") })
btext = File.read(bal.path)
check.call("balance.json reads and writes back the same", bal.render(JSON.parse(btext)) == btext)
order = bal.read[:regions].map { |r| r["key"] }
lvs = order.map { |k| bal.send(:resolve, JSON.parse(btext)["expect"], k)&.fetch("level") }
check.call("the places in the story's order, by the level expected (#{order.first} .. #{order.last})",
           lvs.compact.each_cons(2).all? { |a, b| a <= b } && order.first == "field:3" && order.last == "lair2:battle:dragon")
places = bal.places["regions"]
check.call("the places: #{places.count { |r| r['kind'] == 'encounter' }} encounters, " \
           "#{places.count { |r| r['boss'] }} bosses, every group's chances add up to 1",
           places.any? && places.all? { |r| (r["groups"].sum { |g| g["p"] } - 1).abs < 1e-9 })
sim = lambda do |job|
  out, st = Open3.capture2(RbConfig.ruby, RpgEditor::Balance::SIM, "run", app, stdin_data: JSON.generate(job))
  rows = out.lines.map { |l| JSON.parse(l) }.filter_map { |d| d["row"]&.except("ms") }
  st.success? ? rows : nil
end
expect = JSON.parse(btext)["expect"]
first = places.find { |r| r["key"] == "field:3" }
pick = %w[field:3 cave:battle:guardian].map { |k| places.find { |r| r["key"] == k }.merge("expect" => bal.resolve(expect, k)) }
job = { "seed" => 7, "runs" => 20, "policy" => "basic", "regions" => pick }
a = sim.call(job)
b = sim.call(job)
c = sim.call(job.merge("seed" => 8))
check.call("the same seed gives the same table (#{a&.size} groups), another seed another",
           a && a.size == first["groups"].size + 1 && a == b && a != c && a.none? { |r| r["error"] })
lv1 = { "level" => 1, "party" => ["yuu"] }
one = sim.call({ "seed" => 1, "runs" => 100, "policy" => "basic",
                 "regions" => [{ "key" => "t", "groups" => [{ "ids" => [first["foes"][0]], "p" => 1.0 }], "expect" => lv1 }] })
boss = places.select { |r| r["boss"] }.max_by { |r| bal.resolve(expect, r["key"])["level"] }   # the last one met
last = sim.call({ "seed" => 1, "runs" => 100, "policy" => "basic",
                  "regions" => [boss.merge("expect" => lv1.merge("party" => JSON.parse(File.read(File.join(app, 'scenario', 'game.json')))['party']))] })
check.call("Lv 1 beats one #{first['foes'][0]} (#{one&.first&.fetch('won')}/100) and loses to #{boss['foes'].join(',')} " \
           "(#{last&.first&.fetch('won')}/100)", one && one[0]["won"] >= 95 && last && last[0]["won"] <= 5)
server = RpgEditor.start(app, port: 0, quiet: true)
th = Thread.new { server.run }
begin
  http = Net::HTTP.new("127.0.0.1", server.port)
  http.read_timeout = 60
  call = lambda do |klass, path, body = nil|
    r = klass.new(path, "Content-Type" => "application/json", "X-Rpg-Editor" => "1")
    r.body = JSON.generate(body) if body
    res = http.request(r)
    [res.code.to_i, JSON.parse(res.body)]
  end
  code, d = call.call(Net::HTTP::Get, "/api/balance")
  code2, = call.call(Net::HTTP::Put, "/api/balance", d.slice("version", "seed", "runs", "policy", "expect").merge("force" => true))
  check.call("the expectations saved unchanged over HTTP (#{code}, #{code2}) leave git status empty",
             code == 200 && code2 == 200 && d["problems"].empty? && git_dirty.call.empty?)
  bad = d["expect"].merge("field:3" => d["expect"]["field:3"].merge("party" => ["nobody"]))
  code, = call.call(Net::HTTP::Put, "/api/balance", d.slice("version").merge("expect" => bad))
  check.call("an expectation naming no member is refused (#{code})", code == 422 && git_dirty.call.empty?)
  code, s = call.call(Net::HTTP::Post, "/api/balance/run", { "runs" => 10, "seed" => 1, "policy" => "attack", "keys" => ["field:3"] })
  t0 = Time.now
  s = call.call(Net::HTTP::Get, "/api/balance/job")[1] while s["state"] == "running" && Time.now - t0 < 60
  check.call("a run over HTTP (#{code}): #{s['state']}, #{s['done']}/#{s['total']} groups, a summary for field:3",
             code == 200 && s["state"] == "done" && s["done"] == first["groups"].size && s["summary"].first["key"] == "field:3")
  call.call(Net::HTTP::Post, "/api/balance/run", { "runs" => 2000 })
  code, s = call.call(Net::HTTP::Post, "/api/balance/stop")
  sleep 0.5
  code2, s2 = call.call(Net::HTTP::Get, "/api/balance/job")
  check.call("a run is stopped (#{s['state']}, #{s2['done']} of #{s2['total']} groups; its process gone)",
             code == 200 && s2["state"] == "stopped" && `pgrep -f "balance_sim[.]rb run #{app}"`.strip.empty?)
ensure
  server.stop
  th.join(2)
end

# 12. tiles and pictures, the game's settings (E5)
git_dirty_app = -> { `git -C #{project.root.inspect} status --porcelain -- #{app.inspect}`.strip }
project.game["tilesets"].each do |set|
  path = File.join(app, "scenario", "src", "#{set}.tiles")
  text = File.read(path)
  check.call("#{set}.tiles reads and writes back the same", RpgEditor::TilesText.new(text).write == text)
end
server = RpgEditor.start(app, port: 0, quiet: true)
th = Thread.new { server.run }
begin
  http = Net::HTTP.new("127.0.0.1", server.port)
  http.read_timeout = 120
  call = lambda do |klass, path, body = nil|
    r = klass.new(path, "Content-Type" => "application/json", "X-Rpg-Editor" => "1")
    r.body = JSON.generate(body) if body
    res = http.request(r)
    [res.code.to_i, (JSON.parse(res.body) rescue res.body)]
  end
  project.game["tilesets"].each do |set|
    _, d = call.call(Net::HTTP::Get, "/api/tiles/#{set}")
    code, r = call.call(Net::HTTP::Put, "/api/tiles/#{set}", { version: d["version"], force: true })
    check.call("PUT tiles #{set} unchanged (#{code}, written #{r.is_a?(Hash) ? r['written']&.size : r})", code == 200)
  end
  check.call("after saving every tile set unchanged, git status of the game is empty", git_dirty_app.call.empty?)

  wpath = File.join(app, "scenario", "src", "world.tiles")
  before = File.read(wpath)
  _, d = call.call(Net::HTTP::Get, "/api/tiles/world")
  t_line = d["items"].find { |x| x["kind"] == "entry" && x["char"] == "t" }["line"]
  free = d["free"].first
  add = { after: t_line, fields: { char: free, layer: "o", how: "stamp", spot: "12,26,2,2", on: ".", walk: "block" } }
  _, pv = call.call(Net::HTTP::Post, "/api/tiles/world/preview", { adds: [add] })
  shown = pv["palette"]&.find { |e| e["char"] == free }
  code, = call.call(Net::HTTP::Put, "/api/tiles/world", { version: d["version"], adds: [add] })
  added = File.read(wpath)
  line = added.lines[t_line + 1]
  _, d2 = call.call(Net::HTTP::Get, "/api/tiles/world")
  new_line = d2["items"].find { |x| x["kind"] == "entry" && x["char"] == free }["line"]
  code2, = call.call(Net::HTTP::Put, "/api/tiles/world", { version: d2["version"], changes: [{ line: new_line, drop: true }] })
  check.call("a tile added (#{code}: #{line.to_s.strip.inspect}, drawn in the preview: #{shown && shown['spots'].size} pictures) " \
             "and dropped (#{code2}) gives the file back", code == 200 && line == "#{free}  o  stamp  12,26,2,2  .  block\n" &&
             shown && code2 == 200 && File.read(wpath) == before && git_dirty_app.call.empty?)
  dot = d["items"].find { |x| x["kind"] == "entry" && x["char"] == "." }
  code, r = call.call(Net::HTTP::Put, "/api/tiles/world", { version: d["version"], changes: [{ line: dot["line"], drop: true }] })
  check.call("dropping a character on the maps is refused (#{code}: #{r.is_a?(Hash) ? r['error'].to_s.lines.last.to_s.strip : r})",
             code == 422 && git_dirty_app.call.empty?)
  bad = add.merge(fields: add[:fields].merge(spot: "q:1,1"))
  code, r = call.call(Net::HTTP::Put, "/api/tiles/world", { version: d["version"], adds: [bad] })
  check.call("a tile from an art the set does not have is refused by make_maps.rb (#{code})",
             code == 422 && r["error"].include?("make_maps") && git_dirty_app.call.empty?)
  code, = call.call(Net::HTTP::Put, "/api/tiles/world", { version: "0" })
  check.call("a tile set changed since it was opened is refused (#{code})", code == 409)

  # the pictures: the looks are game.json's, cut the same way for all (bake_gfx.rb)
  _, g = call.call(Net::HTTP::Get, "/api/gfx")
  looks = g["looks"].map { |l| l["name"] }
  code, = call.call(Net::HTTP::Put, "/api/gfx/looks", { version: g["version"], looks: looks.rotate })
  _, g2 = call.call(Net::HTTP::Get, "/api/gfx")
  code2, = call.call(Net::HTTP::Put, "/api/gfx/looks", { version: g2["version"], looks: looks })
  check.call("the looks reordered (#{code}) and put back (#{code2}) leave git status empty",
             code == 200 && code2 == 200 && git_dirty_app.call.empty?)
  used = g["looks"].find { |l| l["used"].any? }["name"]
  code, r = call.call(Net::HTTP::Put, "/api/gfx/looks", { version: g["version"], looks: looks - [used] })
  check.call("a look still used (#{used}) is not dropped (#{code})", code == 422 && git_dirty_app.call.empty?)
  code, = call.call(Net::HTTP::Put, "/api/gfx/looks", { version: g["version"], looks: looks + g["not_people"] })
  check.call("a sheet that is not a person's (#{g['not_people'].join(', ')}) is not a look (#{code})",
             !g["not_people"].empty? && code == 422 && git_dirty_app.call.empty?)
  res = http.request(Net::HTTP::Get.new("/api/gfx/look/#{looks[0]}.png"))
  img = ChunkyPNG::Image.from_blob(res.body)
  baked = ChunkyPNG::Image.from_file(File.join(app, "scenario", "gfx", "chars.png"))
  check.call("a look shown is its row of the baked chars.png (#{img.width}x#{img.height})",
             img.width == baked.width && (0...img.height).all? { |y| img.row(y) == baked.row(y) })

  # art files and credits
  code, r = call.call(Net::HTTP::Post, "/api/art", { path: "monsters/m01.png", asset: "a", author: "b", source: "c", license: "CC BY 4.0" })
  check.call("a credit that is not CC0 is refused (#{code})", code == 422 && r["error"].include?("CC0") && git_dirty_app.call.empty?)
  _, a = call.call(Net::HTTP::Get, "/api/art")
  check.call("every picture under art/ is in CREDITS.md (#{a['files'].size})", a["files"].all? { |f| f["credited"] })

  # the game's settings
  _, s = call.call(Net::HTTP::Get, "/api/settings")
  code, = call.call(Net::HTTP::Put, "/api/settings/game", { version: s["version"], game: s["game"], force: true })
  code2, = call.call(Net::HTTP::Put, "/api/settings/toml", { version: s["version"], toml: s["toml"], force: true })
  check.call("game.json and the .app.toml saved unchanged (#{code}, #{code2}) leave git status empty",
             code == 200 && code2 == 200 && git_dirty_app.call.empty?)
  check.call("the game's own opening and credits fit the screen (#{s['screen']['w']}x#{s['screen']['h']}, #{s['screen']['lines']} lines)",
             s["warnings"].empty?)
  toml_path = File.join(app, "#{project.id}.app.toml")
  tbefore = File.read(toml_path)
  _, s = call.call(Net::HTTP::Get, "/api/settings")
  t2 = s["toml"].merge("app_version" => "2.0.1", "app_images" => ["#{project.id}.png"], "app_description_ja" => "説明 \"引用\"")
  code, = call.call(Net::HTTP::Put, "/api/settings/toml", { version: s["version"], toml: t2 })
  changed = File.read(toml_path)
  diff = (changed.lines - tbefore.lines).map(&:strip)
  ok_lines = diff.sort == ['app_description_ja = "説明 \"引用\""', 'app_images = ["rpg_demo.png"]', 'app_version = "2.0.1"'].sort
  _, s2 = call.call(Net::HTTP::Get, "/api/settings")
  code2, = call.call(Net::HTTP::Put, "/api/settings/toml", { version: s2["version"], toml: s["toml"] })
  check.call("the store's keys changed (#{code}: only their lines, app_images added) and back (#{code2})",
             code == 200 && ok_lines && s2["toml"]["app_description_ja"] == '説明 "引用"' && code2 == 200 && File.read(toml_path) == tbefore)
  {
    "a version that is not X.Y.Z" => { "app_version" => "2.1" },
    "five pictures" => { "app_images" => Array.new(5) { |i| "p#{i}.png" } },
    "a picture that is not there" => { "app_images" => ["nope.png"] },
    "a key not the store's" => { "app_min_os" => "9.9.9" }
  }.each do |what, ch|
    code, = call.call(Net::HTTP::Put, "/api/settings/toml", { version: s["version"], toml: ch })
    check.call("#{what} is refused (#{code})", code == 422 && git_dirty_app.call.empty?)
  end
  {
    "a start on a square that cannot be stood on" => ->(g) { g["start"] = g["start"].merge("x" => 0, "y" => 0) },
    "a start outside the map" => ->(g) { g["start"] = g["start"].merge("x" => 999) },
    "a member who is not there in the party" => ->(g) { g["party"] = ["nobody"] },
    "a key item that is not an item" => ->(g) { g["key_item"] = "無い鍵" },
    "a map not in the list for the title" => ->(g) { g["title_map"] = "nowhere" },
    "a tile set dropped that a map uses" => ->(g) { g["tilesets"] = g["tilesets"] - ["kenney"] }
  }.each do |what, edit|
    g = JSON.parse(JSON.generate(s["game"]))
    edit.call(g)
    code, r = call.call(Net::HTTP::Put, "/api/settings/game", { version: s["version"], game: g })
    check.call("#{what} is refused (#{code}: #{r.is_a?(Hash) ? r['error'].to_s.lines.last.to_s.strip[0, 60] : r})",
               code == 422 && git_dirty_app.call.empty?)
  end
  g = JSON.parse(JSON.generate(s["game"]))
  g["opening"][0] = g["opening"][0] + ["あ" * 40]
  g["credits"] = g["credits"] + ["い" * 36]
  w = project.settings.warnings(g)
  check.call("an opening line and a credits line too wide are found (#{w.size}), the game's own are not",
             w.size == 2 && w.map { |x| x[:where] } == ["opening 1", "credits #{g['credits'].size}"])
  g = JSON.parse(JSON.generate(s["game"]))
  g["opening"][1] = g["opening"][1].reverse
  g["start"] = g["start"].merge("x" => g["start"]["x"] + 1)
  code, = call.call(Net::HTTP::Put, "/api/settings/game", { version: s["version"], game: g })
  gdiff = File.read(project.game_path).lines - `git -C #{project.root.inspect} show HEAD:#{project.rel(project.game_path)}`.lines
  _, s3 = call.call(Net::HTTP::Get, "/api/settings")
  code2, = call.call(Net::HTTP::Put, "/api/settings/game", { version: s3["version"], game: s["game"] })
  check.call("game.json changed (#{code}: #{gdiff.size} lines) and back (#{code2}) leaves git status empty",
             code == 200 && gdiff.size == 2 && code2 == 200 && git_dirty_app.call.empty?)
ensure
  server.stop
  th.join(2)
end

# The bake: the maps and the sheets made again are the same bytes.
out, st = Open3.capture2e(RbConfig.ruby, File.join(app, "tools", "make_maps.rb"))
out2, st2 = Open3.capture2e(RbConfig.ruby, File.join(app, "tools", "bake_gfx.rb"))
check.call("make_maps.rb and bake_gfx.rb bake the same bytes as committed (#{out2.lines.size} sheets)",
           st.success? && st2.success? && git_dirty_app.call.empty?)

puts failures.empty? ? "rpg_editor: all checks passed" : "rpg_editor: #{failures.size} check(s) failed"
exit(failures.empty? ? 0 : 1)
