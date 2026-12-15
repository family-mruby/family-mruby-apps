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

puts failures.empty? ? "rpg_editor: all checks passed" : "rpg_editor: #{failures.size} check(s) failed"
exit(failures.empty? ? 0 : 1)
