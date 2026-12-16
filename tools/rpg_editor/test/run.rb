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
# 13. Named places (E8): every place and named destination reads and writes
#    back the same, a place changed or added and put back gives the text
#    again; every destination of the game resolves, and the ones rewritten
#    to names land where their numbers did (the baked exits and edges, and
#    the engine's own lookup of a warp's or outside's name in the baked map);
#    a name a map does not have and a square outside the map are refused
#    (the map's save, make_maps.rb, the events' save); a warp to a wall, a
#    chest tile without its chest and a person in a wall are told; the
#    things often made at once (door, chest, move, inn) write plain lines.
# 14. The engine as its own app and a new game (see the section).
# 17. Try in the browser (E12): see the section.
# 18. E13: the guide's examples, a person's keywords in any order, a call of
#    common.rb's methods, warp and outside with arrive: true (see the section).
# 19. E14: see the section; 17 also checks only changed files sent and a save put in the page's /home.
# 20. E15: regions (painted, baked, read by the engine), `say text` in a def, see the section.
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
require_relative "../lib/near_miss"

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
m2["body"][0]["code"] = m2["body"][0]["code"].sub('say "one"   # a note at the end of a line', 'say "changed"')
out = es.write([{ "index" => person[:index], "model" => m2 }])
check.call("Ruby boxes (#{boxes.size}: a line with a note, a block and || and && mixed one after another are one box (E10); " \
           "a heredoc and a say of a variable another) and the lines the editor " \
           "does not know come back as they were when one changes",
           boxes.size == 2 && boxes[0].lines.size == 5 && out == ruby_text.sub('say "one"   # a note at the end of a line', 'say "changed"') &&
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
    elsif player.x >= 3 && player.y < 7
      say "e"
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
           kinds.size == 18 && sets == %w[var var var flagset selfset] && wm["body"][0]["or"] == true &&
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
voice_text = "person :q, look: \"Mage-Red\", at: [1, 2], appear: :b, voice: :soft do\n  say \"x\"\nend"
qm = RpgEditor::EventScript.new(voice_text).objects[0][:model]
check.call("a person's voice: (E10) is read and written back the same",
           qm["kind"] == "person" && qm["voice"] == "soft" && RpgEditor::EventScript.gen(JSON.parse(JSON.generate(qm))) == voice_text)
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
check.call("the game's own text: #{found} say that does not fit", found.zero?)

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
                       { rows: d["rows"], exits: d["exits"], edge: d["edge"], places: d["places"], moves: [],
                         version: d["version"], force: true })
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
  wall = d["rows"].each_with_index.lazy.flat_map { |row, y| row.size.times.map { |x| [x, y] } }
                  .find { |x, y| RpgEditor::Places.new(project).walk_of(m, x, y) == "block" }
  code, r = req.call(Net::HTTP::Put, "/api/maps/#{m}",
                     { rows: d["rows"], exits: d["exits"] + [{ x: ex["x"], y: ex["y"], map: m, tx: wall[0], ty: wall[1] }],
                       edge: d["edge"], version: d["version"] })
  check.call("an exit to a square one cannot stand on is refused by make_maps.rb (#{code})",
             code == 422 && r["error"].to_s.include?("cannot be stood on"))
  code, r = req.call(Net::HTTP::Put, "/api/maps/#{m}",
                     { rows: d["rows"], exits: d["exits"] + [{ x: ex["x"], y: ex["y"], map: m, tx: -5, ty: -5 }],
                       edge: d["edge"], version: d["version"] })
  check.call("an exit to a square outside the map is refused (#{code})",
             code == 422 && r["error"].to_s.include?("outside the map"))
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
    "a voice that does not exist" => ->(m) { m["voice"] = "squeak" },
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
  check.call("GET events gives the names to pick from (the voices too)",
             evd["names"]["items"].include?("薬草") && evd["names"]["flags"].include?("quest") && evd["names"]["maps"].include?("field") &&
             evd["names"]["voices"] == %w[high low soft])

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
  # E14: n battles in a row, no rest between (field:3 only, 20 runs)
  code, s = call.call(Net::HTTP::Post, "/api/balance/run", { "runs" => 20, "seed" => 1, "policy" => "basic", "keys" => ["field:3"], "streak" => 5 })
  t0 = Time.now
  s = call.call(Net::HTTP::Get, "/api/balance/job")[1] while s["state"] == "running" && Time.now - t0 < 60
  st = s["streaks"]&.first || {}
  code2, = call.call(Net::HTTP::Post, "/api/balance/run", { "runs" => 1, "keys" => ["field:3"], "streak" => 99 })
  check.call("a run of 5 battles in a row over HTTP (#{code}): #{st['through']}/#{st['runs']} through, #{st['wins']} won on average; " \
             "a streak over the most is refused (#{code2})",
             code == 200 && s["state"] == "done" && s["done"] == s["total"] && st["key"] == "field:3" && st["n"] == 5 &&
             st["runs"] == 20 && st["through"].between?(0, 20) && st["wins"].between?(0, 5) && code2 == 422)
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
    "a voice the engine does not have" => ->(g) { g["voice"] = "squeak" },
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

# 13. named places (E8)
require "open3"
require File.join(project.engine_app, "tools", "rdbin") unless defined?(RdBinReader)
places = RpgEditor::Places.new(project)
maps.each do |m|
  path = project.map_path(m)
  text = File.read(path)
  t = RdMapText.new(text, path)
  pls = t.places.map(&:to_h)
  next if pls.empty?

  moved = pls.map { |q| q.merge(x: q[:x] + 1, name: "#{q[:name]}_x", dir: "left") } + [{ name: "new_one", x: 0, y: 0 }]
  t.set_commands(t.exits.map(&:to_h), t.edge&.to_h, moved)
  t2 = RdMapText.new(t.to_s, path)
  changed = t2.places.map(&:name) == moved.map { |q| q[:name] }
  t2.set_commands(t2.exits.map(&:to_h), t2.edge&.to_h, t2.places.map(&:to_h).first(pls.size).zip(pls).map { |a, b| b.merge(line: a[:line]) })
  check.call("#{m}: #{pls.size} place(s) renamed, moved and one added, then put back, gives the same text", changed && t2.to_s == text)
end
t = RdMapText.new("tiles world\nborder ~\n---\n..\n---\nexit 0 0 field 1 1\n", "draft")
t.set_commands(t.exits.map(&:to_h), nil, [{ name: "here", x: 1, y: 0, dir: "up" }])
check.call("a place on a map that had none goes before the first command",
           t.to_s == "tiles world\nborder ~\n---\n..\n---\nplace here 1 0 up\nexit 0 0 field 1 1\n")
all = places.links
check.call("every destination of the game resolves (#{all.size}: #{all.count { |l| l[:place] }} by name)",
           all.all? { |l| l[:to] } && maps.all? { |m| places.check(m)[:errors].empty? })
check.call("the game's own maps and events have nothing to tell (warnings: #{maps.sum { |m| places.check(m)[:warnings].size }})",
           maps.all? { |m| places.check(m)[:warnings].empty? })
if project.id == "rpg_demo"
  # The destinations as they were written in numbers before they were names.
  before = {
    "field" => [[24, 20, "castle", 12, 20, "up"], [25, 20, "castle", 12, 20, "up"], [19, 25, "town", 12, 18, "up"],
                [5, 35, "cave", 2, 2, "down"], [36, 27, "tower1", 9, 12, "up"], [36, 28, "tower1", 9, 12, "up"]],
    "cave" => [[3, 2, "field", 5, 36, "down"], [27, 2, "field", 19, 26, "down"]],
    "lair1" => [[2, 2, "field", 8, 4, "down"], [27, 8, "lair2", 2, 3, "down"]],
    "lair2" => [[2, 2, "lair1", 27, 7, "down"]],
    "tower1" => [[9, 13, "field", 36, 29, "down"], [16, 2, "tower2", 2, 3, "down"]],
    "tower2" => [[2, 2, "tower1", 16, 3, "down"]],
    "castle" => [[nil, nil, "field", 24, 21, "down"]], "town" => [[nil, nil, "field", 19, 26, "down"]]
  }
  events_before = [["lair1", "outside", "field", 8, 4, "down"], ["lair2", "outside", "field", 8, 4, "down"],
                   ["lair2", "warp", "field", 8, 4, "down"], ["tower1", "outside", "field", 36, 29, "down"],
                   ["tower2", "outside", "field", 36, 29, "down"], ["cave", "outside", "field", 5, 36, "down"],
                   ["field", "warp", "lair1", 2, 3, "down"]]
  dirs = %w[down up left right]
  baked = before.to_h do |m, _|
    c = RdBinReader.read(File.join(app, "scenario", "maps", "#{m}.rdb"))
    ex = c["EXIT"].unpack("vvCvvC" * (c["EXIT"].bytesize / 10)).each_slice(6).to_a
    eto, ex_x, ex_y, edir = c["INFO"].unpack("v4CCvvC")[5..]
    ex << [nil, nil, eto, ex_x, ex_y, edir] unless eto == 255
    [m, ex]
  end
  want = before.transform_values { |l| l.map { |x, y, to, tx, ty, d| [x, y, maps.index(to), tx, ty, dirs.index(d)] } }
  named = all.count { |l| %w[exit edge].include?(l[:kind]) && l[:place] }
  check.call("the #{named} exits and edges written as names bake to the numbers they had (EXIT, INFO)", baked == want && named == 16)
  # The engine's own lookup (engine/map.rb RdMap#place) in the baked maps.
  evl = all.select { |l| %w[warp outside].include?(l[:kind]) }
  script = <<~RUBY
    class TileMap; def self.from_bytes(_) = new; def width = 0; def height = 0; end
    load File.join(ARGV[0], "bin.rb"); load File.join(ARGV[0], "map.rb")
    STDIN.read.split("\n").each { |q| m, n = q.split; puts RdMap.new(0, File.join(ARGV[1], m + ".rdb")).place(n).inspect }
  RUBY
  out, = Open3.capture2(RbConfig.ruby, "-e", script, project.engine_dir, File.join(app, "scenario", "maps"),
                        stdin_data: evl.map { |l| "#{l[:map]} #{l[:place]}" }.join("\n"))
  got = evl.zip(out.lines.map { |v| eval(v) }).map do |l, pl|
    d = l[:dir] || (pl && dirs[pl[2]])
    [l[:from], l[:kind], l[:map], pl&.first, pl&.[](1), d]
  end
  check.call("the #{evl.size} warp and outside names, looked up by the engine in the baked maps, land where their numbers did",
             evl.all? { |l| l[:place] } && got.sort == events_before.sort)
end
# A name a map does not have, a square outside it: refused before anything is written.
m = maps.first
draft = RdMapText.read(project.map_path(m))
bad = draft.exits.map(&:to_h)
target = bad.first || { x: 0, y: 0 }
bad += [{ x: target[:x], y: target[:y], map: maps[1], place: "nowhere" }]
draft.set_commands(bad, draft.edge&.to_h)
out = project.scratch_bake({ project.map_path(m) => draft.to_s })
check.call("make_maps.rb stops on a name the map does not have (#{out[:output].lines.grep(/no place/).first.to_s.strip.sub(/\A.*maps\//, '')})",
           !out[:ok] && out[:output].include?("has no place nowhere"))
draft = RdMapText.read(project.map_path(m))
draft.set_commands(draft.exits.map(&:to_h), draft.edge&.to_h, draft.places.map(&:to_h) + [{ name: "far", x: 999, y: 0 }])
out = project.scratch_bake({ project.map_path(m) => draft.to_s })
check.call("make_maps.rb stops on a place outside the map", !out[:ok] && out[:output].include?("outside the map"))
used = all.find { |l| l[:place] && l[:kind] == "warp" }
pdraft = RdMapText.read(project.map_path(used[:map]))
pdraft.set_commands(pdraft.exits.map(&:to_h), pdraft.edge&.to_h, pdraft.places.map(&:to_h).reject { |q| q[:name] == used[:place] })
found = RpgEditor::Places.new(project, maps: { used[:map] => pdraft.to_s }).check(used[:map])
check.call("dropping a place a warp uses is stopped (#{found[:errors].first})",
           found[:errors].any? { |e| e.include?("has no place #{used[:place]}") })
# What is told, not stopped.
ev_m = used[:from]
ev_text = File.read(project.events_path(ev_m))
wl = places.links.find { |l| l[:kind] == "exit" && l[:from] == ev_m } || places.links.find { |l| l[:from] == ev_m }
wall = nil
pmap = RdMapText.read(project.map_path(ev_m))
pmap.height.times { |y| pmap.width.times { |x| wall ||= [x, y] if places.walk_of(ev_m, x, y) == "block" } }
told_text = ev_text + "\nstep at: [1, 1] do\n  warp :#{ev_m}, #{wall[0]}, #{wall[1]}\nend\n" \
                      "\nperson :ghost, look: \"#{project.game['looks'][0]}\", at: [#{wall[0]}, #{wall[1]}] do\nend\n"
chest_char = project.tiles(pmap.tiles).set[:entries].values.find { |e| e.walk == "chest" }&.char
rows = pmap.rows.dup
free = nil
pmap.height.times { |y| pmap.width.times { |x| free ||= [x, y] if places.walk_of(ev_m, x, y) == "walk" } }
rows[free[1]] = rows[free[1]].dup.tap { |r| r[free[0]] = chest_char } if chest_char
pmap.rows = rows
told = RpgEditor::Places.new(project, maps: { ev_m => pmap.to_s }, events: { ev_m => told_text }).check(ev_m)
check.call("a warp to a wall, a person in a wall and a chest tile with no chest are told, not stopped (#{told[:warnings].size})",
           told[:errors].empty? && told[:warnings].any? { |w| w.include?("cannot be stood on") } &&
           told[:warnings].any? { |w| w.include?("ghost") } && (chest_char.nil? || told[:warnings].any? { |w| w.include?("no chest at:") }))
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
  code, pr = call.call(Net::HTTP::Get, "/api/places")
  check.call("GET /api/places: every map's places and the #{pr['links']&.size} ways (#{code})",
             code == 200 && pr["links"].size == all.size && pr["maps"].keys == maps)
  # warp and outside: a name the map does not have, a square outside it
  code, ev = call.call(Net::HTTP::Get, "/api/events/#{ev_m}")
  find_warp = lambda do |list|
    Array(list).each do |b|
      return b if b["t"] == "warp"

      inner = [b["then"], b["else"]] + Array(b["elifs"]).map { |e| e["body"] } + Array(b["whens"]).map { |e| e["body"] }
      inner.each { |l| (f = find_warp.call(l)) and return f }
    end
    nil
  end
  o = ev["objects"].find { |x| x["model"]["kind"] == "outside" } ||
      ev["objects"].find { |x| find_warp.call(x["model"]["body"]) }
  bad_place = JSON.parse(JSON.generate(o["model"]))
  bad_xy = JSON.parse(JSON.generate(o["model"]))
  if bad_place["kind"] == "outside"
    bad_place.merge!("place" => "nowhere")
    bad_xy = bad_xy.except("place").merge("x" => 999, "y" => 0)
  else
    w = find_warp.call(bad_place["body"])
    w["place"] = "nowhere"
    w2 = find_warp.call(bad_xy["body"])
    w2.delete("place")
    w2.merge!("x" => 999, "y" => 0)
  end
  code, res1 = call.call(Net::HTTP::Put, "/api/events/#{ev_m}", { version: ev["version"], changes: [{ index: o["index"], model: bad_place }] })
  code2, res2 = call.call(Net::HTTP::Put, "/api/events/#{ev_m}", { version: ev["version"], changes: [{ index: o["index"], model: bad_xy }] })
  check.call("an events save naming a place the map does not have (#{code}) or a square outside it (#{code2}) is refused",
             code == 422 && res1["error"].include?("has no place nowhere") && code2 == 422 &&
             res2["error"].include?("outside the map") && git_dirty_app.call.empty?)
  # The things often made at once, each on a free square, then the files put back.
  qm = maps.find { |x| x != ev_m } || ev_m
  qmap = RdMapText.read(project.map_path(qm))
  qplaces = RpgEditor::Places.new(project)
  taken = qplaces.objects(qm).map { |x| [x[:x], x[:y]] } + qmap.exits.map { |e| [e.x, e.y] }
  frees = []
  qmap.height.times { |y| qmap.width.times { |x| frees << [x, y] if qplaces.walk_of(qm, x, y) == "walk" && !taken.include?([x, y]) } }
  keep = { project.map_path(qm) => File.read(project.map_path(qm)) }
  keep[project.events_path(qm)] = File.read(project.events_path(qm)) if File.exist?(project.events_path(qm))
  dest = all.find { |l| l[:place] }
  item = project.db.texts.then { |tx| JSON.parse(tx["items.json"])["items"][0]["name"] }
  made = []
  [{ kind: "chest", item: item }, { kind: "move", to: { map: dest[:map], place: dest[:place] } },
   { kind: "door", to: { map: dest[:map], place: dest[:place] } }, { kind: "inn", price: 7 }].each_with_index do |q, i|
    _, md = call.call(Net::HTTP::Get, "/api/maps/#{qm}")
    x, y = frees[i * 7]
    code, res = call.call(Net::HTTP::Post, "/api/maps/#{qm}/quick", q.merge(x: x, y: y, version: md["version"]))
    made << [q[:kind], code, res.is_a?(Hash) ? res["written"]&.size || res["error"] : res]
  end
  mt = File.read(project.map_path(qm))
  et = File.read(project.events_path(qm))
  ok = made.all? { |_, c, _| c == 200 } && et.include?("chest at: [#{frees[0].join(', ')}], item: #{item.inspect}") &&
       et.include?("step at: [#{frees[7].join(', ')}] do\n  warp :#{dest[:map]}, :#{dest[:place]}\nend") &&
       mt.include?("exit #{frees[14].join(' ')} #{dest[:map]} #{dest[:place]}") && et.include?("  inn 7\nend")
  keep.each { |path, text| File.write(path, text) }
  check.call("door, chest, move and inn made at once (#{made.map { |k, c, n| "#{k} #{c} #{n}" }.join(', ')}) " \
             "are plain lines; put back, git status is empty", ok && git_dirty_app.call.empty?)
ensure
  server.stop
  th.join(2)
end

# 14. The engine as its own app and a new game (E9): the engine's version is
# written once; a game made from the template in a scratch directory
# passes validate, opens in the editor (every tab's reading, a save, the
# bake), runs where the runtime would put it (what it requires first) and
# says what it lacks for the store; bad ids are refused; the editor opens
# another game.
require "tmpdir"
require_relative "../lib/new_game"
eng = project.engine_app
eng_ver = File.read(File.join(eng, "rd_engine.rb"))[/RD_ENGINE_VERSION = "([^"]+)"/, 1]
check.call("rd_engine.rb says the version its manifest says (#{eng_ver})",
           eng_ver && File.read(File.join(eng, "rd_engine.app.toml")).include?("app_version = \"#{eng_ver}\""))
require File.join(project.root, "tools", "fmrb_dev", "runtime")
rt = FmrbDev::Runtime.new(FmrbDev::Config.new(project.root))
check.call("#{project.id} runs with what it requires installed first (#{rt.requires_of(app).map { |d| File.basename(d) }.join(', ')})",
           rt.requires_of(app) == [eng])
Dir.mktmpdir("rpg_new_game_test") do |tmp|
  t0 = Time.now
  ng = RpgEditor::NewGame.create("e9_trial", "試しの旅", parent: tmp)
  check.call("a new game is made from the template (#{(Time.now - t0).round(1)} s: " \
             "#{Dir.glob('**/*', base: ng).count { |f| File.file?(File.join(ng, f)) }} files)",
             File.file?(File.join(ng, "e9_trial.app.rb")) && File.file?(File.join(ng, "scenario", "maps", "field.rdb")))
  require File.join(project.root, "tools", "validate")
  errs = Validate.run_app(project.root, ng)
  check.call("the new game passes validate (#{errs.size} problems)#{errs.empty? ? '' : ': ' + errs.join('; ')}", errs.empty?)
  check.call("the new game runs where the runtime puts it, rd_engine first", rt.requires_of(ng) == [eng])
  refused = [["Bad", "x"], ["rd_engine", "x"], ["e9_trial", "x"], ["ok_id", ""]].map do |id, title|
    RpgEditor::NewGame.create(id, title, parent: tmp)
    false
  rescue RpgEditor::NewGame::Refused
    true
  end
  check.call("a bad id, the engine's id, one already there and no title are refused", refused.all?)
  srv = RpgEditor.start(ng, port: 0, quiet: true)
  sth = Thread.new { srv.run }
  begin
    h2 = Net::HTTP.new("127.0.0.1", srv.port)
    h2.read_timeout = 120
    rq = lambda do |klass, path, body = nil|
      r = klass.new(path, { "Content-Type" => "application/json", "Host" => "localhost:#{srv.port}", "X-Rpg-Editor" => "1" })
      r.body = JSON.generate(body) if body
      res = h2.request(r)
      [res.code.to_i, res["Content-Type"].to_s.include?("json") ? JSON.parse(res.body) : res.body]
    end
    reads = %w[/api/project /api/tilesets/world /api/maps/field /api/places /api/db /api/events/field /api/balance
               /api/tiles/world /api/art /api/gfx /api/settings /api/gfx/look/Soldier-Blue.png /api/art/monsters/m32.png]
    codes = reads.map { |pth| rq.call(Net::HTTP::Get, pth)[0] }
    check.call("the new game opens in the editor: every tab reads (#{codes.count(200)}/#{reads.size} answered 200)",
               codes.all?(200))
    _, mp = rq.call(Net::HTTP::Get, "/api/maps/field")
    before = File.read(File.join(ng, "scenario", "src", "maps", "field.txt"))
    code, = rq.call(Net::HTTP::Put, "/api/maps/field", { "rows" => mp["rows"], "version" => mp["version"], "force" => true })
    check.call("its map saved unchanged (#{code}) is the same text", code == 200 && File.read(File.join(ng, "scenario", "src", "maps", "field.txt")) == before)
    code, bk = rq.call(Net::HTTP::Post, "/api/bake", {})
    check.call("it bakes (#{code}), the record naming files from the game's directory (#{bk["output"].lines.first.to_s.strip})",
               code == 200 && bk["ok"] && bk["output"].include?("wrote scenario/maps/field.rdb") && !bk["output"].include?(ng))
    code, pre = rq.call(Net::HTTP::Get, "/api/prestore")
    ng_keys = pre["items"].select { |i| i["state"] == "ng" }.map { |i| i["label"] }
    check.call("before the store: validate passes and what is left is the template's texts (#{ng_keys.join(', ')})",
               code == 200 && pre["items"].first["state"] == "ok" && ng_keys.sort == ["作者 (app_author)", "説明 (en)", "説明 (ja)"].sort &&
               pre["items"].any? { |i| i["key"] == "pictures" && i["state"] == "note" } &&
               pre["items"].any? { |i| i["key"] == "baked" && i["state"] == "ok" })
    code, = rq.call(Net::HTTP::Post, "/api/new_game", { "id" => "e9_trial", "title" => "x" })
    check.call("a new game over one already there is refused (#{code})", code == 422)
    code, op = rq.call(Net::HTTP::Post, "/api/open", { "id" => project.id })
    _, pj = rq.call(Net::HTTP::Get, "/api/project")
    check.call("the editor opens another game (#{code}: #{op.is_a?(Hash) ? op['app'] : op})", code == 200 && pj["id"] == project.id)
    code, pre = rq.call(Net::HTTP::Get, "/api/prestore")
    check.call("before the store, #{project.id}: validate and its requirements pass (#{pre['problems']} to fix: " \
               "#{pre['items'].select { |i| i['state'] == 'ng' }.map { |i| i['label'] }.join(', ')})",
               code == 200 && pre["items"].select { |i| %i[validate requires].map(&:to_s).include?(i["key"]) }.all? { |i| i["state"] == "ok" })
  ensure
    srv.stop
    sth.join(2)
  end
end

# 15. E10, on a game made from the template: common.rb opens as methods
# (also before it exists) and a Ruby box of several statements stays one
# box; two people of one id are told about, not refused; a flag, a var, a
# record (me.self) and a named place renamed reach every place that writes
# them, and renamed back give the files again; a taken name is refused.
Dir.mktmpdir("rpg_e10_test") do |tmp|
  ng = RpgEditor::NewGame.create("e10_trial", "試し", parent: tmp)
  srv = RpgEditor.start(ng, port: 0, quiet: true)
  sth = Thread.new { srv.run }
  begin
    h3 = Net::HTTP.new("127.0.0.1", srv.port)
    h3.read_timeout = 120
    rq = lambda do |klass, path, body = nil|
      r = klass.new(path, { "Content-Type" => "application/json", "Host" => "localhost:#{srv.port}", "X-Rpg-Editor" => "1" })
      r.body = JSON.generate(body) if body
      res = h3.request(r)
      [res.code.to_i, res["Content-Type"].to_s.include?("json") ? JSON.parse(res.body) : res.body]
    end
    code, cm = rq.call(Net::HTTP::Get, "/api/events/common")
    check.call("common.rb opens before it exists (#{code}: #{cm.is_a?(Hash) ? cm['objects'].size : cm} things)",
               code == 200 && cm["objects"].empty?)
    meth = { "kind" => "def", "name" => "greet", "params" => "who",
             "body" => [{ "t" => "say", "text" => "やあ" }, { "t" => "ruby", "code" => "n = 1\nn += who.size" }, { "t" => "set", "name" => "met" }] }
    code, r = rq.call(Net::HTTP::Put, "/api/events/common", { version: cm["version"], changes: [{ index: nil, model: meth }] })
    cpath = File.join(ng, "scenario", "events", "common.rb")
    _, cm = rq.call(Net::HTTP::Get, "/api/events/common")
    back = cm["objects"].map { |o| o["model"] }
    check.call("a method added to common.rb (#{code}#{code == 200 ? '' : ': ' + r['error'].to_s[0, 80]}) reads back as one method, " \
               "its two Ruby statements one box",
               code == 200 && File.read(cpath) == "def greet(who)\n  say \"やあ\"\n  n = 1\n  n += who.size\n  set :met\nend\n" &&
               back == [meth])
    fpath = File.join(ng, "scenario", "events", "field.rb")
    f0 = File.read(fpath)
    File.write(fpath, f0 + <<~RUBY)

      person :twin, look: "Soldier-Blue", at: [10, 5] do
        vars[:coins] += 1
        greet "x"
        if vars[:coins] >= 2 && flags[:met]
          me.self[:told] = true
        end
      end

      person :twin, look: "Soldier-Blue", at: [12, 7] do
        warp :field, :start
      end
    RUBY
    f1 = File.read(fpath)
    _, ev = rq.call(Net::HTTP::Get, "/api/events/field")
    code, sv = rq.call(Net::HTTP::Put, "/api/events/field", { version: ev["version"], changes: [], force: true })
    check.call("two people of one id are told about, not refused (#{code}: #{sv.is_a?(Hash) ? sv['checks'].grep(/twin/).size : sv})",
               code == 200 && sv["checks"].any? { |c| c.include?("person :twin") && c.include?("share") })
    _, nm = rq.call(Net::HTTP::Get, "/api/names")
    selfname = nm["self"].map { |x| x["name"] }.find { |x| x.end_with?(":told") }
    mpath = File.join(ng, "scenario", "src", "maps", "field.txt")
    m1 = File.read(mpath)
    renames = [["flag", "met", "greeted", 2], ["var", "coins", "gems", 2], ["self", selfname, "spoken", 1], ["place", "field:start", "home_spot", 2]]
    renames.each do |kind, from, to, n|
      code, plan = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: kind, from: from, to: to })
      code2, = rq.call(Net::HTTP::Post, "/api/names/rename", { kind: kind, from: from, to: to, version: plan["version"] })
      check.call("rename #{kind} #{from} -> #{to}: #{plan.is_a?(Hash) ? plan['edits']&.size : plan} lines listed first (#{code}), written (#{code2})",
                 code == 200 && plan["edits"].size == n && code2 == 200)
    end
    after = [File.read(fpath), File.read(cpath), File.read(mpath)]
    check.call("... every place changed: field.rb, common.rb and the map's place line",
               after[0].include?("vars[:gems] += 1") && after[0].include?("flags[:greeted]") && after[0].include?("me.self[:spoken]") &&
               after[0].include?("warp :field, :home_spot") && after[1].include?("set :greeted") && after[2].include?("place home_spot "))
    code, = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: "var", from: "gems", to: "gems" })
    code2, = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: "flag", from: "greeted", to: "Bad Name" })
    check.call("a rename to the same name (#{code}) or a bad name (#{code2}) is refused", code == 422 && code2 == 422)
    renames.reverse_each do |kind, from, to, _|
      from2 = kind == "self" ? from.sub(/told\z/, "spoken") : kind == "place" ? "field:home_spot" : to
      to2 = kind == "self" ? "told" : kind == "place" ? "start" : from
      _, plan = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: kind, from: from2, to: to2 })
      rq.call(Net::HTTP::Post, "/api/names/rename", { kind: kind, from: from2, to: to2, version: plan["version"] })
    end
    check.call("... and renamed back, the files are as they were", File.read(fpath) == f1 && File.read(mpath) == m1 &&
               File.read(cpath).include?("set :met"))
  ensure
    srv.stop
    sth.join(2)
  end
end

# 16. E11, on a game made from the template: a new map is made (its file,
# game.json's list; it opens, and the bake makes it); a name there already, a bad
# size and a fill that is not ground are refused; the author is one of the
# store's keys; a person with voice: does not stop the balance tab; a chest
# made with the quick tool sits on the ground it is put on.
Dir.mktmpdir("rpg_e11_test") do |tmp|
  ng = RpgEditor::NewGame.create("e11_trial", "試し", parent: tmp)
  srv = RpgEditor.start(ng, port: 0, quiet: true)
  sth = Thread.new { srv.run }
  begin
    h4 = Net::HTTP.new("127.0.0.1", srv.port)
    h4.read_timeout = 120
    rq = lambda do |klass, path, body = nil|
      r = klass.new(path, { "Content-Type" => "application/json", "Host" => "localhost:#{srv.port}", "X-Rpg-Editor" => "1" })
      r.body = JSON.generate(body) if body
      res = h4.request(r)
      [res.code.to_i, res["Content-Type"].to_s.include?("json") ? JSON.parse(res.body) : res.body]
    end
    p4 = RpgEditor::Project.new(ng)
    set = p4.tiles("world").set[:entries]
    ground = set.values.find { |t| t.layer != "o" && t.walk == "walk" }.char
    wall = set.values.find { |t| t.walk == "block" }.char
    code, r = rq.call(Net::HTTP::Post, "/api/maps", { name: "cave", tiles: "world", width: 12, height: 9, fill: ground, border: wall })
    mtext = File.exist?(p4.map_path("cave")) ? File.read(p4.map_path("cave")) : ""
    code2, mp = rq.call(Net::HTTP::Get, "/api/maps/cave")
    code3, bk = rq.call(Net::HTTP::Post, "/api/bake", {})
    check.call("a new map is made (#{code}#{code == 200 ? '' : ': ' + r['error'].to_s[0, 80]}): its file, game.json's list, it opens (#{code2}) and bakes (#{code3})",
               code == 200 && mtext.lines.count { |l| l.chomp == ground * 12 } == 9 &&
               JSON.parse(File.read(p4.game_path))["maps"].last == "cave" && code2 == 200 && mp["rows"].size == 9 &&
               code3 == 200 && bk["ok"] && File.file?(File.join(ng, "scenario", "maps", "cave.rdb")))
    bad = [{ name: "cave", width: 12, height: 9 }, { name: "big", width: 200, height: 9 }, { name: "Bad", width: 12, height: 9 },
           { name: "odd", width: 12, height: 9, fill: "?" }]
    codes = bad.map { |b| rq.call(Net::HTTP::Post, "/api/maps", { tiles: "world", fill: ground, border: wall }.merge(b))[0] }
    check.call("a name there already, a size too big, a bad name and a fill not in the set are refused (#{codes.join(', ')})",
               codes.all?(422) && !File.exist?(p4.map_path("big")))
    _, s = rq.call(Net::HTTP::Get, "/api/settings")
    code, = rq.call(Net::HTTP::Put, "/api/settings/toml", { version: s["version"], toml: { "app_author" => "Someone" } })
    _, s2 = rq.call(Net::HTTP::Get, "/api/settings")
    check.call("the author is changed with the store's keys (#{code})", code == 200 && s2["toml"]["app_author"] == "Someone")
    fpath = File.join(ng, "scenario", "events", "field.rb")
    File.write(fpath, File.read(fpath) + "\nperson :talker, look: \"Soldier-Blue\", at: [10, 5], voice: :low do\n  say \"やあ\"\nend\n")
    code, bl = rq.call(Net::HTTP::Get, "/api/balance")
    check.call("a person with voice: does not stop the balance tab (#{code}#{code == 200 ? '' : ': ' + bl.to_s[0, 80]})", code == 200)
  ensure
    srv.stop
    sth.join(2)
  end
end
sw = RpgEditor::Project.new(File.join(project.root, "apps", "star_well"))
if File.directory?(sw.app)
  wset = sw.tiles("world").set[:entries]
  check.call("the quick chest on a cave floor is the cave's chest, on grass the grass one, on a chest that chest " \
             "(#{sw.send(:walk_char, wset, 'chest', '_')} #{sw.send(:walk_char, wset, 'chest', '.')} #{sw.send(:walk_char, wset, 'chest', 'c')})",
             sw.send(:walk_char, wset, "chest", "_") == "c" && sw.send(:walk_char, wset, "chest", "c") == "c" &&
             sw.send(:walk_char, wset, "chest", ".") != "c")
end

# 17. Try in the browser (E12): with no browser build the editor says how to
# make one and opens no page; with one (a stand-in bundle here) its files are
# served cross-origin isolated under a page's token only; a stand-in page
# answering the ?drive=1 relay gets the engine's then the game's files, the
# ones the store installs (nothing of src/ or art/), stale ones removed, and
# the game launched by its path; the page's answers need no editor header,
# other changes still do.
require "base64"
require "fileutils"
Dir.mktmpdir("rpg_e12_test") do |tmp|
  none = RpgEditor.start(app, port: 0, quiet: true, web: File.join(tmp, "nothing"))
  nth = Thread.new { none.run }
  fake = File.join(tmp, "dist")
  FileUtils.mkdir_p(fake)
  %w[index.html core_web.js core_web.wasm core_web.data main.js].each { |f| File.write(File.join(fake, f), "x") }
  srv = RpgEditor.start(app, port: 0, quiet: true, web: fake)
  sth = Thread.new { srv.run }
  page = nil
  begin
    # Block-local names: the stand-in page calls this from its own thread.
    go = lambda do |port, klass, path, body = nil, hdr = { "X-Rpg-Editor" => "1" }; hp, rq, rs|
      hp = Net::HTTP.new("127.0.0.1", port)
      hp.read_timeout = 60
      rq = klass.new(path, { "Content-Type" => "application/json", "Host" => "localhost:#{port}" }.merge(hdr))
      rq.body = body.is_a?(String) ? body : JSON.generate(body) if body
      rs = hp.request(rq)
      [rs.code.to_i, rs["Content-Type"].to_s.include?("json") ? JSON.parse(rs.body) : rs.body, rs]
    end
    _, st = go.call(none.port, Net::HTTP::Get, "/api/web")
    code, = go.call(none.port, Net::HTTP::Post, "/api/web/session", {})
    check.call("no browser build: the editor says how to make one (#{st['how']}) and opens no page (#{code})",
               st["bundle"].nil? && st["how"].include?("rake wasm:dist") && code == 422)

    wt = RpgEditor::WebTry.new(project.root, fake)
    plan = wt.plan(app)
    eng = plan.first
    check.call("the files to send: #{plan.map { |id, _, n| "#{id} #{n.size}" }.join(', ')}, the engine first, as the store installs " \
               "them (nothing of src/ or art/)",
               plan.map(&:first) == [File.basename(project.engine_app), File.basename(app)] &&
               plan.last[2] == Manifest.install_files(Manifest.load(app)) && eng[2].include?("engine/world.rb") &&
               plan.flat_map { |_, _, n| n }.none? { |n| n.start_with?("scenario/src/", "art/") })

    _, ses = go.call(srv.port, Net::HTTP::Post, "/api/web/session", {})
    tok = ses["token"]
    c1, _, r1 = go.call(srv.port, Net::HTTP::Get, "/web/#{tok}/core_web.wasm")
    c2, = go.call(srv.port, Net::HTTP::Get, "/web/#{tok}/../../server.rb")
    c3, = go.call(srv.port, Net::HTTP::Get, "/web/#{tok}/secret.txt")
    c4, = go.call(srv.port, Net::HTTP::Get, "/web/0123abcd/index.html")
    check.call("the bundle is served under the page's token, cross-origin isolated (#{c1}); no other file (#{c2}, #{c3}), " \
               "no other token (#{c4})",
               c1 == 200 && r1["Cross-Origin-Embedder-Policy"] == "require-corp" && r1["Cross-Origin-Opener-Policy"] == "same-origin" &&
               r1["Content-Type"] == "application/wasm" && ses["url"].include?("drive=1") && c2 == 404 && c3 == 404 && c4 == 404)

    # The stand-in page: what main.js's driveLoop does, over the same paths.
    files = {}
    files["/flash/app/usr/#{File.basename(app)}/old_file.rb"] = "stale"
    launched = []
    nohdr = []
    killed = []
    reloads = []
    nokill = false
    page = Thread.new do
      loop do
        pc, cmd = go.call(srv.port, Net::HTTP::Get, "/web/#{tok}/drive/cmd")
        next unless pc == 200

        ans = case cmd["op"]
              when "status" then { "result" => { "running" => true, "frame" => 5, "home" => "persistent" } }
              when "launch" then launched << cmd["path"]; { "result" => { "pid" => 7 } }
              when "kill"
                if nokill then { "error" => "unknown op: kill" }
                else killed << cmd["pid"]; { "result" => { "killed" => cmd["pid"] } }
                end
              when "reload" then reloads << 1; { "result" => { "reloading" => true } }
              when "fs"
                pth = cmd["path"]
                case cmd["action"]
                when "put" then files[pth] = Base64.decode64(cmd["base64"]); { "result" => { "size" => files[pth].bytesize } }
                when "rm" then files.delete(pth); { "result" => { "removed" => pth } }
                when "ls"
                  kids = files.keys.select { |f| f.start_with?("#{pth}/") }.map { |f| f.delete_prefix("#{pth}/").split("/") }
                  if kids.empty? then { "error" => "No such file or directory" }
                  else
                    { "result" => { "entries" => kids.map do |k|
                      { "name" => k[0], "dir" => k.size > 1, "size" => k.size > 1 ? 0 : files["#{pth}/#{k[0]}"].bytesize }
                    end.uniq } }
                  end
                when "cat"
                  files[pth] ? { "result" => { "base64" => Base64.strict_encode64(files[pth]) } } : { "error" => "No such file" }
                end
              else { "error" => "unknown op" }
              end
        nohdr << go.call(srv.port, Net::HTTP::Post, "/web/#{tok}/drive/res", JSON.generate(ans.merge("id" => cmd["id"])), {})[0]
      end
    end
    code, r = go.call(srv.port, Net::HTTP::Post, "/api/web/run", { token: tok })
    want = plan.flat_map { |id, dir, names| names.map { |n| ["/flash/app/usr/#{id}/#{n}", File.binread(File.join(dir, n))] } }.to_h
    check.call("a run writes every file of the engine and the game as they are (#{code}: #{r['files']} files), removes the stale " \
               "one (#{Array(r['removed']).join(', ')}) and launches the game by its path (#{launched.join(', ')})",
               code == 200 && files == want && r["files"] == want.size && launched == ["/app/usr/#{File.basename(app)}/#{File.basename(app)}.app.rb"] &&
               r["removed"] == ["#{File.basename(app)}/old_file.rb"])
    # E14: again with nothing changed sends nothing; a file the page lost
    # (or holds at another size) is sent again; a run from a square puts a
    # save in the page's /home and keeps the one there before.
    code, r2 = go.call(srv.port, Net::HTTP::Post, "/api/web/run", { token: tok })
    lost = want.keys.last
    files.delete(lost)
    files[want.keys.first] = "x"
    hid = File.basename(app)
    files["/flash/home/#{hid}.save.json"] = "{\"old\":1}"
    start = JSON.parse(File.read(File.join(app, "scenario", "game.json")))["start"]
    code3, r3 = go.call(srv.port, Net::HTTP::Post, "/api/web/run",
                        { token: tok, at: { map: start["map"], x: start["x"], y: start["y"], dir: "up", level: 2 } })
    sv = (JSON.parse(files["/flash/home/#{hid}.save.json"].to_s) rescue {})
    keptf = r3 && r3["previous_save"] && File.join(project.root, r3["previous_save"])
    check.call("again with nothing changed: #{r2['files']} sent, #{r2['same']} not (#{code}); a lost file and one of another size " \
               "sent again (#{r3['files']}); a save for #{start['map']} (#{start['x']}, #{start['y']}) put in /home (#{code3}), " \
               "the one before kept (#{r3['previous_save']})",
               code == 200 && r2["files"].zero? && r2["same"] == want.size && code3 == 200 && r3["files"] == 2 &&
               files.slice(*want.keys) == want && !sv.empty? && sv.to_s.include?(start["map"]) && r3["at"]["level"] == 2 && r3["save"] == "/home/#{hid}.save.json" &&
               keptf && File.read(keptf) == "{\"old\":1}")
    File.delete(keptf) if keptf && File.exist?(keptf)
    # The page open: the game it opened is stopped by its pid and opened
    # again, the page not booted again; a bundle without kill is booted again.
    code6, r6 = go.call(srv.port, Net::HTTP::Post, "/api/web/run", { token: tok, reload: true })
    nokill = true
    code7, r7 = go.call(srv.port, Net::HTTP::Post, "/api/web/run", { token: tok, reload: true })
    check.call("with the page open, the game is stopped by its pid (#{killed.join(',')}) and opened again without booting the page " \
               "(#{code6}, reloaded #{r6 && r6['reloaded']}); a page without kill is booted again (#{code7}, reloads #{reloads.size})",
               code6 == 200 && killed == [7] && r6["killed"] == 7 && r6["reloaded"] == false &&
               code7 == 200 && r7["reloaded"] == true && r7["killed"].nil? && reloads.size == 1)
    _, st2 = go.call(srv.port, Net::HTTP::Get, "/api/web?token=#{tok}")
    c5, = go.call(srv.port, Net::HTTP::Post, "/api/web/session", {}, {})
    check.call("the page counts as open while it asks (#{st2['open']}); its answers need no editor header (#{nohdr.uniq.join(',')}), " \
               "other changes do (#{c5})", st2["open"] == true && nohdr.uniq == [200] && c5 == 403)
  ensure
    page&.kill
    srv.stop
    sth.join(2)
    none.stop
    nth.join(2)
  end
end

# 18. E13: the guide to writing events (apps/rd_engine/doc/events.md):
# every example under a "check" mark reads as what it says (a thing, a
# command, a condition: not Ruby) and comes back the same, and each row
# of the rewrites is Ruby on the left and a block on the right. A person's
# keywords in any order are a block and keep their order; a call of a
# method of common.rb is a block (not with another count of values, a
# value that is not plain, or a name common.rb does not have); warp and
# outside with arrive: true are blocks the engine reads; star_well's
# events are all blocks (rest_here a call). Over HTTP on a game made from
# the template: a call and a warp with arrive: true saved and read back,
# and a method renamed in its def and every call, and back.
guide = File.join(project.root, "apps", "rd_engine", "doc", "events.md")
if File.exist?(guide)
  ex = Hash.new { |h, k| h[k] = [] }
  mark = nil
  fence = nil
  File.read(guide).each_line do |l|
    if (m = l.match(/<!-- check: (\w+) -->/)) then mark = m[1]
    elsif l.start_with?("#") then mark = nil
    elsif mark && l.start_with?("```")
      if fence
        ex["fence"] << fence
        fence = nil
        mark = nil
      else
        fence = +""
      end
    elsif fence then fence << l
    elsif mark && l.start_with?("|") && !l.match?(/\A\|\s*-/)
      cells = l.strip.delete_prefix("|").delete_suffix("|").split(/(?<!\\)\|/).map(&:strip)
      codes = cells.map { |c| c[/`([^`]+)`/, 1]&.gsub("\\|", "|") }
      next if cells[0] == "語" || cells[0] == "箱になる"

      ex[mark] << (mark == "rewrite" ? codes[0, 2] + [cells[2].gsub("\\|", "|")] : codes[1])
    end
  end
  top = ->(c) { c.sub(/ do \.\.\. end\z/, " do\nend").sub(/ \.\.\. end\z/, "\nend") + "\n" }
  meths = RpgEditor::EventScript.methods_of(ex["top"].grep(/\Adef /).map { |c| top.call(c) }.join("\n"))
  stmt = lambda do |c|
    body = c.match?(/\A(if|unless) /) ? "  #{c}\n  end" : "  #{c}"
    es = RpgEditor::EventScript.new("arrive do\n#{body}\nend\n", methods: meths)
    [es.objects[0][:model]["body"][0], es]
  end
  bad = []
  ex["top"].each do |c|
    es = RpgEditor::EventScript.new(top.call(c), methods: meths)
    o = es.objects[0]
    bad << c unless es.objects.size == 1 && o[:kind] != "ruby" && RpgEditor::EventScript.gen(o[:model]) + "\n" == top.call(c)
  end
  ex["fence"].each do |c|
    es = RpgEditor::EventScript.new(c, methods: meths)
    walk = ->(l) { Array(l).flat_map { |b| [b["t"]] + walk.call(b["then"]) + Array(b["whens"]).flat_map { |w| walk.call(w["body"]) } + walk.call(b["else"]) } }
    ok = es.objects.all? { |o| o[:kind] != "ruby" && !walk.call(o[:model]["body"]).include?("ruby") }
    bad << c.lines.first.strip unless ok && es.write(es.objects.map { |o| { "index" => o[:index], "model" => o[:model] } }) == c
  end
  ex["stmt"].each do |c|
    b, es = stmt.call(c)
    bad << c unless b && b["t"] != "ruby" && RpgEditor::EventScript.gen(es.objects[0][:model]) == "arrive do\n  #{c}\nend"
  end
  ex["cond"].each do |c|
    b, = stmt.call("if #{c}")
    bad << c unless b && b["t"] == "if"
  end
  ex["rewrite"].each do |box, blk, _|
    l, = stmt.call(box)
    r, = stmt.call(blk)
    bad << "#{box} -> #{blk}" unless l["t"] == "ruby" && r["t"] != "ruby"
  end
  # The rewrites are the editor's hints (lib/near_miss.rb), row for row.
  nm = RpgEditor::NearMiss.rules.map { |r| [r[:example], r[:block], r[:why]] }
  check.call("the guide's rewrites are the editor's hints, row for row (#{nm.size})", ex["rewrite"] == nm)
  n = ex.values.sum(&:size)
  check.call("the guide's examples (#{ex.map { |k, v| "#{k} #{v.size}" }.join(', ')}) read as blocks, the rewrites' left as Ruby" \
             "#{bad.empty? ? '' : ': ' + bad.first(3).join(' / ')}",
             bad.empty? && ex["top"].size >= 15 && ex["stmt"].size >= 40 && ex["cond"].size >= 20 && ex["rewrite"].size >= 5 && n > 80)
else
  check.call("the guide apps/rd_engine/doc/events.md is there", false)
end

order_text = "person :d, look: \"Mage-Red\", at: [14, 8], appear: :lamp_lit, walk: 1 do\n  say \"x\"\nend"
om = RpgEditor::EventScript.new(order_text).objects[0][:model]
om2 = JSON.parse(JSON.generate(om)).merge("walk" => 2, "dir" => "up")
om3 = JSON.parse(JSON.generate(om)).tap { |h| h.delete("appear") }
fresh = { "kind" => "person", "id" => "n", "look" => "A", "x" => 1, "y" => 2, "dir" => "up", "walk" => nil, "gone" => nil,
          "appear" => "z", "body" => [] }
check.call("a person's keywords in another order are a block, written back in their order (#{om['order']&.join(' ')}); " \
           "a value changed keeps it, one added goes last, one dropped goes; a new person is in the editor's order",
           om["kind"] == "person" && RpgEditor::EventScript.gen(om) == order_text &&
           RpgEditor::EventScript.gen(om2).start_with?("person :d, look: \"Mage-Red\", at: [14, 8], appear: :lamp_lit, walk: 2, dir: :up do") &&
           RpgEditor::EventScript.gen(om3).start_with?("person :d, look: \"Mage-Red\", at: [14, 8], walk: 1 do") &&
           RpgEditor::EventScript.gen(fresh).start_with?("person :n, look: \"A\", at: [1, 2], dir: :up, appear: :z do") &&
           RpgEditor::EventScript.new("person :q, at: [1, 2], look: \"A\" do\nend").objects[0][:model]["order"] == %w[at look] &&
           RpgEditor::EventScript.new(File.read(project.events_path(maps.first))).objects.none? { |o| o[:model].key?("order") })
cm = { "greet" => [1, 2], "cheer" => [0, 0] }
calls = ["greet \"x\"", "greet(\"x\", 3)", "greet :a, true", "cheer", "cheer()"]
boxes2 = ["greet", "greet 1, 2, 3", "greet x", "greet name: 1", "cheer 1", "other \"x\"", "greet(\"x\") { }"]
read1 = ->(c) { RpgEditor::EventScript.new("arrive do\n  #{c}\nend\n", methods: cm).objects[0][:model]["body"][0] }
check.call("a call of a method of common.rb is a block (#{calls.size}) and comes back the same; another count of values, " \
           "a value that is not plain, a keyword, a name common.rb lacks and a block stay Ruby (#{boxes2.size})",
           calls.all? { |c| (b = read1.call(c))["t"] == "call" && RpgEditor::EventScript.gen_stmt(b, "") == c } &&
           boxes2.all? { |c| read1.call(c)["t"] == "ruby" } &&
           RpgEditor::EventScript.new("arrive do\n  greet \"x\"\nend\n").objects[0][:model]["body"][0]["t"] == "ruby" &&
           RpgEditor::EventScript.methods_of("def a(x, y = 1, *r)\nend\ndef b(k:)\nend\ndef c\nend\n") == { "a" => [1, nil], "c" => [0, 0] })
hinted = RpgEditor::NearMiss.rules.map do |r|
  code = r[:example].start_with?("if ") ? "#{r[:example]}\n  say \"x\"\nend" : r[:example]
  h = RpgEditor::NearMiss.hint(code)
  h && h[:lines] == [r[:block]] && RpgEditor::NearMiss.blocks?(h[:to]) && read1.call(r[:example].start_with?("if ") ? "#{r[:block]}\n  end" : r[:block])["t"] != "ruby"
end
check.call("each near miss (#{hinted.size}) gets its hint, the form it tells is a block; a box with no near miss, " \
           "or one whose rewrite would still be Ruby, gets none",
           hinted.all? && RpgEditor::NearMiss.hint("3.times { say \"x\" }").nil? &&
           RpgEditor::NearMiss.hint("if party[:seri].alive?\nend").nil? &&
           RpgEditor::NearMiss.hint("if party[:seri]\n  3.times { say \"x\" }\nend").nil?)
wa = ["warp :town, :gate, arrive: true", "warp :town, 3, 4, :up, arrive: true", "warp :town, 3, 4, arrive: true"]
wb = ["warp :town, :gate, arrive: false", "warp :town, :gate, at: true"]
check.call("warp with arrive: true is a block in both forms and comes back the same, outside too; arrive: false stays Ruby",
           wa.all? { |c| (b = read1.call(c))["t"] == "warp" && b["arrive"] == true && RpgEditor::EventScript.gen_stmt(b, "") == c } &&
           wb.all? { |c| read1.call(c)["t"] == "ruby" } &&
           (o = RpgEditor::EventScript.new("outside :field, :well, arrive: true\n").objects[0])[:kind] == "outside" &&
           o[:model]["arrive"] == true && RpgEditor::EventScript.gen(o[:model]) == "outside :field, :well, arrive: true")
sw = File.join(project.root, "apps", "star_well")
if File.directory?(sw)
  swp = RpgEditor::Project.new(sw)
  rubies = []
  ncalls = 0
  same = true
  swp.db.events_texts.each do |name, t|
    r = swp.events.read(name)
    count = lambda do |list|
      Array(list).each do |b|
        rubies << b["code"] if b["t"] == "ruby"
        ncalls += 1 if b["t"] == "call"
        count.call(b["then"])
        count.call(b["else"])
        Array(b["elifs"]).each { |e| count.call(e["body"]) }
        Array(b["whens"]).each { |w| count.call(w["body"]) }
      end
    end
    r[:objects].each { |o| rubies << o[:model]["code"] if o[:kind] == "ruby"; count.call(o[:model]["body"]) }
    es = RpgEditor::EventScript.new(t, methods: swp.events.methods_for(name, t))
    same &&= es.write(es.objects.map { |o| { "index" => o[:index], "model" => JSON.parse(JSON.generate(o[:model])) } }) == t
  end
  check.call("star_well's events are all blocks, `say text` in common.rb too since E15 (#{rubies.inspect} left as Ruby, " \
             "#{ncalls} calls of rest_here) and come back the same",
             rubies.empty? && ncalls >= 2 && same)
end
Dir.mktmpdir("rpg_e13_test") do |tmp|
  ng = RpgEditor::NewGame.create("e13_trial", "試し", parent: tmp)
  srv = RpgEditor.start(ng, port: 0, quiet: true)
  sth = Thread.new { srv.run }
  begin
    h5 = Net::HTTP.new("127.0.0.1", srv.port)
    h5.read_timeout = 120
    rq = lambda do |klass, path, body = nil|
      r = klass.new(path, { "Content-Type" => "application/json", "Host" => "localhost:#{srv.port}", "X-Rpg-Editor" => "1" })
      r.body = JSON.generate(body) if body
      res = h5.request(r)
      [res.code.to_i, res["Content-Type"].to_s.include?("json") ? JSON.parse(res.body) : res.body]
    end
    cpath = File.join(ng, "scenario", "events", "common.rb")
    File.write(cpath, "# common\n\ndef rest_here(text)\n  say text\n  recover\nend\n")
    _, ev = rq.call(Net::HTTP::Get, "/api/events/field")
    meths = ev["names"]["methods"]
    step = { "kind" => "step", "x" => 5, "y" => 5,
             "body" => [{ "t" => "call", "name" => "rest_here", "args" => [{ "k" => "str", "v" => "休む" }], "paren" => false },
                        { "t" => "warp", "map" => "field", "x" => 3, "y" => 3, "dir" => nil, "arrive" => true }] }
    code, r = rq.call(Net::HTTP::Put, "/api/events/field", { version: ev["version"], changes: [{ index: nil, model: step }] })
    fpath = File.join(ng, "scenario", "events", "field.rb")
    _, ev = rq.call(Net::HTTP::Get, "/api/events/field")
    back = ev["objects"].map { |o| o["model"] }.find { |m| m["kind"] == "step" }
    check.call("a call and a warp with arrive: true saved (#{code}#{code == 200 ? '' : ': ' + r['error'].to_s[0, 120]}) " \
               "read back as sent; the screen is offered common.rb's methods (#{meths.map { |x| x['name'] }.join(', ')})",
               code == 200 && back == step && File.read(fpath).include?("  rest_here \"休む\"\n  warp :field, 3, 3, arrive: true\n") &&
               meths == [{ "name" => "rest_here", "least" => 1, "most" => 1, "params" => "text" }])
    bad_call = { "kind" => "search", "x" => 6, "y" => 6,
                 "body" => [{ "t" => "call", "name" => "rest_here", "args" => [], "paren" => false }] }
    code, = rq.call(Net::HTTP::Put, "/api/events/field", { version: ev["version"], changes: [{ index: nil, model: bad_call }] })
    check.call("a call with too few values is refused (#{code})", code == 422)
    f1 = File.read(fpath)
    c1 = File.read(cpath)
    _, nm = rq.call(Net::HTTP::Get, "/api/names")
    code, plan = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: "method", from: "rest_here", to: "take_rest" })
    code2, = rq.call(Net::HTTP::Post, "/api/names/rename", { kind: "method", from: "rest_here", to: "take_rest", version: plan["version"] })
    check.call("rename method rest_here -> take_rest (#{nm['method']&.map { |x| "#{x['name']} #{x['uses']}" }&.join(', ')}): " \
               "#{plan.is_a?(Hash) ? plan['edits']&.size : plan} lines listed (#{code}), written (#{code2}), the def and the call",
               code == 200 && code2 == 200 && plan["edits"].size == 2 && File.read(cpath).include?("def take_rest(text)") &&
               File.read(fpath).include?("  take_rest \"休む\"\n") && nm["method"] == [{ "name" => "rest_here", "uses" => 1 }])
    c3, = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: "method", from: "take_rest", to: "say" })
    c4, = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: "method", from: "nothing", to: "x" })
    _, plan = rq.call(Net::HTTP::Post, "/api/names/rename/plan", { kind: "method", from: "take_rest", to: "rest_here" })
    rq.call(Net::HTTP::Post, "/api/names/rename", { kind: "method", from: "take_rest", to: "rest_here", version: plan["version"] })
    File.write(fpath, File.read(fpath) + "\nsearch at: [7, 7] do\n  if party[:hero]\n    say \"x\"\n  end\nend\n")
    _, ev = rq.call(Net::HTTP::Get, "/api/events/field")
    hh = ev["hints"].values.first
    code, page = rq.call(Net::HTTP::Get, "/guide")
    page = page.to_s.dup.force_encoding(Encoding::UTF_8)
    check.call("the event screen is told the near miss (#{hh && hh['lines'].inspect}); the guide opens from the editor (#{code}, " \
               "#{page.to_s.scan('<table>').size} tables)",
               ev["hints"].size == 1 && hh["lines"] == ["if party.include?(:hero)"] && code == 200 &&
               page.include?("<h1>イベントの書き方</h1>") && page.scan("<table>").size >= 5 && page.include?("<pre>"))
    File.write(fpath, f1)
    check.call("a method renamed to a word of the events (#{c3}) or from no method (#{c4}) is refused; renamed back, the files are as they were",
               c3 == 422 && c4 == 404 && File.read(fpath) == f1 && File.read(cpath) == c1)
  ensure
    srv.stop
    sth.join(2)
  end
end

# 19. E14
#
# The save made for "try at this square" asked for a level above the
# levels table is made at the table's top, and says so (it never ended).
begin
  sw14 = File.join(project.root, "apps", "star_well")
  top14 = JSON.parse(File.read(File.join(sw14, "scenario", "members.json")))["levels"].size
  args14 = [RbConfig.ruby, File.join(project.root, "tools", "rpg_editor", "lib", "mksave.rb"), sw14,
            "village", "5", "5", "down", (top14 + 10).to_s, "", ""]
  out14 = err14 = nil
  st14 = nil
  pid14 = nil
  Open3.popen3(*args14) do |i, o, e, w|
    i.close
    pid14 = w.pid
    ot = Thread.new { o.read }
    et = Thread.new { e.read }
    if w.join(20)
      out14 = ot.value
      err14 = et.value
      st14 = w.value
    else
      Process.kill("KILL", pid14)
    end
  end
  lv14 = st14&.success? ? JSON.parse(out14)["members"].map { |m| m["level"] }.uniq : nil
  check.call("a save asked at Lv #{top14 + 10} is made at the table's top (#{lv14.inspect}, top #{top14}) and says so (#{err14.to_s.strip})",
             st14&.success? && lv14 == [top14] && err14.to_s.include?("top #{top14}"))
end

# A new game's English name: made from the id when not given, the one
# given otherwise, refused when it is not ASCII; the check before the store
# tells (does not stop on) an English name that is not English letters.
Dir.mktmpdir("rpg_e14_test") do |tmp|
  a = RpgEditor::NewGame.create("e14_trial", "試し", parent: tmp)
  b = RpgEditor::NewGame.create("e14_named", "試し", name: "Lamp Quest", parent: tmp)
  nonascii = begin
    RpgEditor::NewGame.create("e14_bad", "試し", name: "試し", parent: tmp)
    false
  rescue RpgEditor::NewGame::Refused
    true
  end
  na = File.read(File.join(a, "e14_trial.app.toml"))[/^app_screen_name = (.*)$/, 1]
  nb = File.read(File.join(b, "e14_named.app.toml"))[/^app_screen_name = (.*)$/, 1]
  pa = RpgEditor::Prestore.new(RpgEditor::Project.new(a)).run[:items].find { |i| i[:label] == "名前 (en)" }
  tp = File.join(b, "e14_named.app.toml")
  File.write(tp, File.read(tp).sub(/^app_screen_name = .*$/, 'app_screen_name = "試し"'))
  pb = RpgEditor::Prestore.new(RpgEditor::Project.new(b)).run
  nb2 = pb[:items].find { |i| i[:label] == "名前 (en)" }
  check.call("a new game's English name is made from the id (#{na}) or given (#{nb}), a Japanese one refused; " \
             "the check before the store tells a Japanese English name (#{nb2 && nb2[:state]}) without stopping",
             na == '"E14 Trial"' && nb == '"Lamp Quest"' && nonascii && pa && pa[:state] == "ok" &&
             nb2 && nb2[:state] == "note" && !File.exist?(File.join(tmp, "e14_bad")))
end

# A key new to game.json goes on a line of its own; one new to an entry
# written on one line stays on that line.
begin
  gtext = File.read(File.join(project.root, "apps", "star_well", "scenario", "game.json"))
  jt = RpgEditor::JsonText.new(gtext)
  gd = jt.data
  gd["e14_new"] = "x"
  gd["start"]["e14"] = 1
  out14 = jt.write(gd)
  check.call("a key new to game.json is written on a line of its own, one new to a one-line entry on that line",
             out14.include?(",\n  \"e14_new\": \"x\"\n}") && out14[/^.*"start".*$/].include?(%("e14": 1})) &&
             JSON.parse(out14) == gd)
end

# Things put on an exit that is a (locked) door, and a way that lands
# there, are meant: not told. A step on an exit is told (the exit goes
# first, the step never runs).
begin
  swp = RpgEditor::Project.new(File.join(project.root, "apps", "star_well"))
  mt14 = RdMapText.new(File.read(swp.map_path("well1")), swp.map_path("well1"))
  e14 = mt14.exits.last
  mt14.rows[e14.y] = mt14.rows[e14.y].dup
  mt14.rows[e14.y][e14.x] = "L"
  at14 = "[#{e14.x}, #{e14.y}]"
  ev14 = File.read(swp.events_path("well1")) + "\nsearch at: #{at14} do\n  say \"x\"\nend\n"
  evs14 = ev14 + "\nstep at: #{at14} do\n  say \"x\"\nend\n"
  ev2_14 = File.read(swp.events_path("well2")) + "\nsearch at: [3, 11] do\n  warp :well1, #{e14.x}, #{e14.y}\nend\n"
  w1 = RpgEditor::Places.new(swp, maps: { "well1" => mt14.to_s }, events: { "well1" => ev14, "well2" => ev2_14 })
  w2 = RpgEditor::Places.new(swp, maps: { "well1" => mt14.to_s }, events: { "well1" => evs14 })
  told = w2.check("well1")[:warnings]
  check.call("on a locked door that is an exit, a search and a warp that lands there are not told " \
             "(#{(w1.check('well1')[:warnings] + w1.check('well2')[:warnings]).inspect}); a step there is (#{told.inspect})",
             w1.check("well1")[:warnings].empty? && w1.check("well2")[:warnings].empty? &&
             told.size == 1 && told[0].include?("the step never runs"))
end

# A whole map renamed, resized and deleted (MapOps), on a copy of
# star_well: renamed and renamed back, every file is as it was (the
# exits, game.json, balance.json; the texts moved back); a map that is
# named somewhere is not deleted, saying where; one named nowhere goes
# with its files; a map grown and cut back is the same text; squares cut
# off with things on them are refused, saying what.
Dir.mktmpdir("rpg_e14_maps") do |tmp|
  FileUtils.cp_r(File.join(project.root, "apps", "star_well"), tmp) # the engine is found under apps/
  mapp = File.join(tmp, "star_well")
  snap = -> { Dir.glob("scenario/**/*", base: mapp).select { |f| File.file?(File.join(mapp, f)) }.sort.to_h { |f| [f, File.binread(File.join(mapp, f))] } }
  mp = RpgEditor::Project.new(mapp)
  ops = mp.map_ops
  before = snap.call
  pl = ops.rename_plan("well1", "cave1")
  r1 = ops.rename("well1", "cave1", pl[:version])
  mid = snap.call
  places_ok = RpgEditor::Places.new(mp).then { |q| mp.game["maps"].all? { |m| q.check(m)[:errors].empty? } }
  pl2 = ops.rename_plan("cave1", "well1")
  ops.rename("cave1", "well1", pl2[:version])
  after = snap.call
  check.call("a map renamed (#{pl[:edits].size} lines, #{pl[:moves].size} files moved, baked #{r1[:bake][:ok]}) leads where it did, " \
             "and renamed back every file is as it was",
             r1[:bake][:ok] && places_ok && mid.key?("scenario/src/maps/cave1.txt") && mid.key?("scenario/maps/cave1.rdb") &&
             !mid.key?("scenario/maps/well1.rdb") && mid["scenario/src/maps/field.txt"].include?("exit 19 5 cave1 top") &&
             before == after)
  dp = ops.delete_plan("well2")
  refused = begin
    ops.delete("well2", dp[:version])
    false
  rescue RpgEditor::Project::Refused => e
    e.message.include?("well1.txt")
  end
  nm = mp.new_map("name" => "spare", "tiles" => "world", "width" => 10, "height" => 8, "fill" => ".", "border" => "~")
  mp.bake
  sp = ops.delete_plan("spare")
  rd = ops.delete("spare", sp[:version])
  gone = snap.call
  check.call("a map named by an exit is not deleted (#{dp[:refs].map { |x| x[:text] }.inspect}); one named nowhere is " \
             "(#{rd[:removed].map { |f| File.basename(f) }.join(', ')}), leaving the game as before",
             dp[:blocked] && refused && nm[:map] == "spare" && !sp[:blocked] && rd[:bake][:ok] && gone == before)
  rp = ops.resize_plan("well1", 20, 18, nil)
  gp = ops.resize_plan("well1", 30, 20, "_")
  ops.resize("well1", 30, 20, "_", gp[:version])
  grown = File.read(mp.map_path("well1"))
  bp = ops.resize_plan("well1", 28, 18, nil)
  ops.resize("well1", 28, 18, nil, bp[:version])
  check.call("a map grown (to 30x20) and cut back is the same text; cutting off a chest, an exit and a place is refused (#{rp[:blocked].size})",
             RdMapText.new(grown).width == 30 && RdMapText.new(grown).height == 20 && snap.call == before &&
             rp[:blocked].size == 3 && rp[:blocked].any? { |b| b.start_with?("chest") })

  # The tunes (Music): a map's tune changed and changed back gives the
  # file again; one taken away writes no music line; a tune of another
  # game comes in with its score; one put on a scene's name replaces it.
  mu = mp.music
  m0 = mu.read
  mu.set_map("field", "town", m0[:version])
  t1 = File.read(mp.events_path("field"))
  mu.set_map("field", "field", mu.read[:version])
  back = snap.call == before
  mu.set_map("field", nil, mu.read[:version])
  t2 = File.read(mp.events_path("field"))
  bad = begin
    mu.set_map("field", "nothing", mu.read[:version])
    false
  rescue RpgEditor::Project::Refused
    true
  end
  stale = begin
    mu.set_map("field", "town", m0[:version] + "x")
    false
  rescue RpgEditor::Project::Refused => e
    e.status == 409
  end
  c1 = mu.copy("rpg_demo", "dungeon", "deep", mu.read[:version])
  c2 = mu.copy("", "town", "battle", mu.read[:version])
  same = File.binread(File.join(mapp, "scenario", "sounds", "battle.fmsq")) == File.binread(File.join(mapp, "scenario", "sounds", "town.fmsq"))
  check.call("a map's tune changed (#{m0[:maps].find { |x| x[:map] == 'field' }[:music]} -> town) and back gives the file again, " \
             "none writes no line; a tune of rpg_demo comes in with its score (#{c1[:written].size} files); one put on battle replaces it " \
             "(#{c2[:replaced]}); a tune that is not there and an old version are refused; the other games are listed (#{m0[:games].map { |g| g[:id] }.join(', ')})",
             t1.include?("music :town") && !t2.include?("music ") && back && bad && stale && c1[:written].size == 2 &&
             File.exist?(File.join(mapp, "scenario", "src", "music", "deep.mml")) && c2[:replaced] && same &&
             m0[:games].any? { |g| g[:id] == "rpg_demo" } && m0[:scenes].all? { |x| x[:present] })

  # Pictures added several at once: the source asked once, one row of
  # the credits for them; more of the same source later join that row.
  pic = ->(n) { Base64.strict_encode64(File.binread(File.join(project.root, "apps", "rpg_demo", "art", "monsters", "m0#{n}.png"))) }
  src = { "asset" => "Test Pack", "author" => "Someone", "source" => "https://example.org/pack", "license" => "CC0" }
  crd = File.join(mapp, "art", "CREDITS.md")
  rows0 = File.read(crd).lines.count { |l| l.start_with?("|") }
  a1 = mp.art.art_add(src.merge("files" => [{ "path" => "extra/a1.png", "data" => pic.call(1) }, { "path" => "extra/a2.png", "data" => pic.call(2) }]))
  a2 = mp.art.art_add(src.merge("path" => "extra/a3.png", "data" => pic.call(3)))
  lines = File.read(crd).lines
  row = lines.find { |l| l.include?("Test Pack") }
  twice = begin
    mp.art.art_add(src.merge("files" => [{ "path" => "extra/b.png", "data" => pic.call(4) }, { "path" => "extra/b.png", "data" => pic.call(4) }]))
    false
  rescue RpgEditor::Project::Refused
    !File.exist?(File.join(mapp, "art", "extra", "b.png"))
  end
  check.call("pictures added two at once and one more of the same source are one row of the credits (#{row.to_s.strip}); " \
             "one given twice is refused and nothing written",
             a1[:written].size == 3 && a2[:written].size == 2 && lines.count { |l| l.start_with?("|") } == rows0 + 1 &&
             row.to_s.strip == "| `extra/` | Test Pack (`a1.png`, `a2.png`, `a3.png`) | Someone | https://example.org/pack | CC0 |" && twice)
end

# 20. E15
#
# Regions, on a copy of star_well: a map painted over the editor's save
# keeps every other line and gains a "--- regions" part; it bakes to a
# REGN chunk the engine reads (RdMap#region), the maps not painted bake
# as before (no chunk); encounter region: picks the squares (RdWorld#zone);
# a map resized grows and cuts the regions with it; every square cleared
# gives the text as it was.
Dir.mktmpdir("rpg_e15_regions") do |tmp|
  FileUtils.cp_r(File.join(project.root, "apps", "star_well"), tmp)
  rp = File.join(tmp, "star_well")
  pj = RpgEditor::Project.new(rp)
  fpath = pj.map_path("field")
  orig = File.read(fpath)
  m0 = pj.read_map("field")
  paint = m0[:rows].map { |r| "." * r.size }
  paint[4] = "..." + "2" * 5 + "." * (paint[4].size - 8)
  paint[5] = "..." + "3" * 5 + "." * (paint[5].size - 8)
  w1 = pj.save_map("field", "regions" => paint, "version" => m0[:version])
  painted = File.read(fpath)
  head_same = painted.start_with?(orig) && painted[orig.size..].start_with?("--- regions\n")
  back = RdMapText.new(painted).then { |t| t.regions == paint && t.region_at(3, 4) == 2 && t.region_at(8, 4).zero? && t.to_s == painted }
  others = (pj.game["maps"] - ["field"]).to_h { |mm| [mm, File.binread(File.join(rp, "scenario", "maps", "#{mm}.rdb"))] }
  bk = pj.bake
  chunks = RdBinReader.read(File.join(rp, "scenario", "maps", "field.rdb"))
  regn = chunks["REGN"]&.bytes
  none = (pj.game["maps"] - ["field"]).all? do |mm|
    f = File.join(rp, "scenario", "maps", "#{mm}.rdb")
    !RdBinReader.read(f).key?("REGN") && File.binread(f) == others[mm]
  end
  check.call("a map painted over the save keeps its text and gains a --- regions part (#{w1[:written].size} file), reads back the same; " \
             "it bakes a REGN chunk (#{regn&.size} bytes), the maps not painted bake the same bytes without one",
             head_same && back && bk[:ok] && regn && regn.size == paint.join.size && regn[4 * paint[0].size + 3] == 2 &&
             regn[5 * paint[0].size + 7] == 3 && regn.count(&:positive?) == 10 && none)
  script = <<~RUBY
    class TileMap; def self.from_bytes(_) = new; def width = 0; def height = 0; end
    %w[bin map walk world].each { |f| load File.join(ARGV[0], f + ".rb") }
    map = RdMap.new(0, ARGV[1])
    w = RdWorld.allocate
    w.instance_variable_set(:@map, map)
    w.instance_variable_set(:@encounters, [[9, ["bee"], 1, nil, 3], [9, ["bat"], 1, [0, 0, 5, 20], 2], [9, ["jelly"], 1, nil, nil]])
    z = ->(x, y) { w.send(:zone, x, y)[1][0] }
    p [map.region(3, 4), map.region(7, 5), map.region(8, 4), map.region(-1, 0), map.region(999, 0),
       z.(3, 5), z.(3, 4), z.(6, 4), z.(1, 1)]
  RUBY
  out, = Open3.capture2(RbConfig.ruby, "-e", script, pj.engine_dir, File.join(rp, "scenario", "maps", "field.rdb"))
  check.call("the engine reads the regions (#{out.strip}): region 3 meets the bees, region 2 inside the area the bats, " \
             "region 2 outside the area and no region the jellies",
             out.strip == '[2, 3, 0, 0, 0, "bee", "bat", "jelly", "jelly"]')
  # Walking from squares where nothing turns up into a region: the step in
  # is never a battle (a fresh count), however the dice fall; the steps
  # after it count down as before.
  script2 = <<~RUBY
    class TileMap; def self.from_bytes(_) = new; def width = 0; def height = 0; end
    %w[bin map walk world].each { |f| load File.join(ARGV[0], f + ".rb") }
    map = RdMap.new(0, ARGV[1])
    game = Object.new
    def game.count_up(_) = nil
    def game.party = []
    runner = Object.new
    def runner.start(*) = (@n = (@n || 0) + 1)
    def runner.n = @n || 0
    walk = Struct.new(:xs, :ys).new([0], [0])
    w = RdWorld.allocate
    { :@map => map, :@game => game, :@runner => runner, :@walk => walk, :@steps => [],
      :@encounters => [[2, ["bat"], 1, nil, 2]] }.each { |k, v| w.instance_variable_set(k, v) }
    put = ->(x, y) { walk.xs[0] = x + map.pad_x; walk.ys[0] = y + map.pad_y; w.send(:arrived) }
    first = 0
    later = 0
    200.times do
      w.instance_variable_set(:@encounter, nil)
      w.instance_variable_set(:@countdown, 0)
      put.(0, 0)
      n0 = runner.n
      put.(3, 4)
      first += runner.n - n0
      n1 = runner.n
      put.(3, 4)
      put.(3, 4)
      put.(3, 4)
      later += runner.n - n1
    end
    p [first, later.positive?]
  RUBY
  out2, = Open3.capture2(RbConfig.ruby, "-e", script2, pj.engine_dir, File.join(rp, "scenario", "maps", "field.rdb"))
  check.call("walking into a region is never a battle on the step in (#{out2.strip}: battles on that step, later ones still come)",
             out2.strip == "[0, true]")
  ops = pj.map_ops
  rw = RdMapText.new(painted).width
  rh = RdMapText.new(painted).height
  gp = ops.resize_plan("field", rw + 2, rh + 1, ".")
  ops.resize("field", rw + 2, rh + 1, ".", gp[:version])
  grown = RdMapText.new(File.read(fpath))
  cp = ops.resize_plan("field", rw, rh, nil)
  ops.resize("field", rw, rh, nil, cp[:version])
  check.call("a painted map grown (#{grown.regions[0].size}x#{grown.regions.size}) and cut back has its regions as they were",
             grown.regions.size == rh + 1 && grown.regions.all? { |r| r.size == rw + 2 } && grown.region_at(3, 4) == 2 &&
             File.read(fpath) == painted)
  m1 = pj.read_map("field")
  pj.save_map("field", "regions" => m1[:regions].map { |r| "." * r.size }, "version" => m1[:version])
  cleared = File.read(fpath) == orig
  bad = begin
    pj.save_map("field", "regions" => ["12"], "version" => pj.read_map("field")[:version])
    false
  rescue RpgEditor::Project::Refused => e
    e.message.include?("regions")
  end
  check.call("every square cleared gives the map's text as it was; regions of the wrong size are refused", cleared && bad && File.read(fpath) == orig)
  ev = "encounter every: 9, foes: [:bee], region: 2\nencounter every: 9, foes: [:bee], region: 0\n" \
       "encounter every: 9, foes: [:bee], region: 10\nencounter every: 9, foes: [:bee], area: [0, 0, 3, 3], region: 4\n"
  es = RpgEditor::EventScript.new(ev)
  kinds = es.objects.map { |o| o[:model]["kind"] }
  gen_bad = begin
    RpgEditor::EventScript.gen(es.objects[0][:model].merge("region" => 10))
    false
  rescue ArgumentError
    true
  end
  check.call("encounter region: 1 to 9 is a block (#{kinds.join(', ')}), 0 and 10 stay Ruby, written back the same; " \
             "a region of 10 is refused when written",
             kinds == %w[encounter ruby ruby encounter] && es.objects[3][:model]["region"] == 4 && es.write([]) == ev && gen_bad)
end

# say NAME in a def of common.rb, NAME one of its parameters, is a
# say_arg block (star_well's rest_here); a parameter the def writes to, a
# name that is not a parameter, say(text) and an expression stay Ruby; a
# say_arg naming what is not a parameter is not saved.
begin
  ct = "def a(text, n = 1)\n  say text\n  say n\nend\n\ndef b(text)\n  text = \"x\"\n  say text\nend\n\n" \
       "def c(text)\n  say other\n  say(text)\n  say text + \"!\"\nend\n"
  es = RpgEditor::EventScript.new(ct)
  bodies = es.objects.map { |o| o[:model]["body"].map { |x| x["t"] == "say_arg" ? "arg:#{x['name']}" : x["t"] } }
  Dir.mktmpdir("rpg_e15_say") do |tmp|
    FileUtils.cp_r(File.join(project.root, "apps", "star_well"), tmp)
    sp = RpgEditor::Project.new(File.join(tmp, "star_well"))
    cm = sp.events.read("common")
    o = cm[:objects].find { |x| x[:model]["name"] == "rest_here" }
    shown = o[:model]["body"][0]
    bad = JSON.parse(JSON.generate(o[:model]))
    bad["body"][0]["name"] = "words"
    refused = begin
      sp.events.save("common", "version" => cm[:version], "changes" => [{ "index" => o[:index], "model" => bad }])
      false
    rescue RpgEditor::Project::Refused
      true
    end
    renamed = JSON.parse(JSON.generate(o[:model]))
    renamed["params"] = "words"
    renamed["body"][0]["name"] = "words"
    sv = sp.events.save("common", "version" => cm[:version], "changes" => [{ "index" => o[:index], "model" => renamed }])
    after = File.read(sp.events_path("common"))
    check.call("say of a def's parameter is a block (#{shown.inspect}; #{bodies.inspect}); one naming no parameter is " \
               "not saved, the parameter and the say renamed together are (#{sv[:written].size} file)",
               shown == { "t" => "say_arg", "name" => "text" } &&
               bodies == [%w[arg:text arg:n], %w[ruby], %w[ruby]] && es.write([]) == ct && refused &&
               after.include?("def rest_here(words)\n  say words\n"))
  end
end

# The bake: the maps and the sheets made again are the same bytes.
out, st = Open3.capture2e(RbConfig.ruby, project.engine_tool("make_maps.rb"), app)
out2, st2 = Open3.capture2e(RbConfig.ruby, project.engine_tool("bake_gfx.rb"), app)
check.call("make_maps.rb and bake_gfx.rb bake the same bytes as committed (#{out2.lines.size} sheets)",
           st.success? && st2.success? && git_dirty_app.call.empty?)

puts failures.empty? ? "rpg_editor: all checks passed" : "rpg_editor: #{failures.size} check(s) failed"
exit(failures.empty? ? 0 : 1)
