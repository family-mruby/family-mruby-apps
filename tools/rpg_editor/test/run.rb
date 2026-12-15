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
  check.call("#{m}.txt reads and writes back the same", RpgEditor::MapText.read(path).to_s == File.read(path))
  ev = project.events_path(m)
  next unless File.exist?(ev)

  check.call("events/#{m}.rb reads and writes back the same", RpgEditor::EventsText.read(ev).to_s == File.read(ev))
end

# 4. edits undone
maps.each do |m|
  path = project.map_path(m)
  text = File.read(path)
  t = RpgEditor::MapText.new(text, path)
  exits = t.exits.map(&:to_h)
  edge = t.edge&.to_h
  t.set_commands(exits + [{ x: 0, y: 0, map: m, tx: 1, ty: 1 }], nil)
  t2 = RpgEditor::MapText.new(t.to_s, path)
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
