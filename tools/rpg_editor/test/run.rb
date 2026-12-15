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
# 9. Every events file reads as objects and blocks with nothing left as Ruby,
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
    if flag?(:a) || flag?(:b)
      say "either"
    end
    # a comment of its own
    if has?("薬草")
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
check.call("Ruby boxes (#{boxes.size}: a line with a note, a block, an ||, a heredoc, a say of a variable) and the lines the editor " \
           "does not know come back as they were when a block beside them changes",
           boxes.size == 5 && out == ruby_text.sub('say "one"   # a note at the end of a line', 'say "changed"') &&
           es.write(es.objects.map { |o| { "index" => o[:index], "model" => o[:model] } }) == ruby_text)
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
  lines = "  if has?(\"薬草\")\n    take \"薬草\"\n    say \"薬草をもらった。\"\n  end\n"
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

puts failures.empty? ? "rpg_editor: all checks passed" : "rpg_editor: #{failures.size} check(s) failed"
exit(failures.empty? ? 0 : 1)
