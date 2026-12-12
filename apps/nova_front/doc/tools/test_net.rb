# PC test of ui/net.rb: two NfNet joined by a fake Link, no network.
#   ruby apps/nova_front/doc/tools/test_net.rb
module Machine; @t = 0; def self.board_millis = (@t += 50); end
module Asterism; class Error < StandardError; end; class RemoteError < Error; def remote_message = message; end; end
NODES = {}
# A call's answer is worked out when it is read (as if the other board
# answered a little later): the since race shows up.
Fut = Struct.new(:job) do
  def done? = true
  def value
    job.call
  rescue ArgumentError => e
    raise Asterism::RemoteError.new(e.message)
  end
end
class Px
  def initialize(net, path, from) = (@net, @path, @from = net, path, from)
  def asterism_path = @path
  def async = self
  def method_missing(m, *a)
    obj = NODES[@path.split("/")[0]]
    from = @from
    job = -> { $calling = from; obj.public_send(m, *a) }
    return Fut.new(job) unless m == :bye
    v = job.call                      # bye's answer is not read: it arrives anyway
    Fut.new(-> { v })
  end
end
Call = Struct.new(:from)
class Conn
  def initialize(node) = @node = node
  def expose(*) = nil
  def [](path, timeout: nil) = Px.new(nil, path, @node)
  def each(pat) = NODES.keys.map { |n| Px.new(nil, "#{n}/nova_front/match", @node) }
  def current_call = Call.new($calling)
end
module FmrbAsterism
  class Link
    attr_reader :node
    def initialize(app, name, **kw) = (@node = app; @conn = Conn.new(app))
    def update = true
    def up? = true
    def reason = ""
    def conn = @conn
    def close = nil
  end
end
load File.expand_path("../../ui/net.rb", __dir__)
v = NfNet.version(File.expand_path("../../", __dir__) + "/", ["engine/rules.rb", "data/units.json"])
check0 = v.is_a?(Integer) && v > 0 && v < 16777213
abort("FAIL version") unless check0
a = NfNet.new("boardA", 5); b = NfNet.new("boardB", 5)
NODES["boardA"] = a; NODES["boardB"] = b
def check(w, ok) = ok ? nil : abort("FAIL #{w}")
a.open(2, true, 1, 777)
b.look
3.times { |i| b.update(i * 3000) }
check("found", b.found.size == 1 && b.found[0][1]["map"] == 2 && b.found[0][0] == "boardA/nova_front/match")
check("own not listed", a.tap { |x| x.look; x.update(0) }.found.empty?)
b.join_battle(b.found[0][0], b.found[0][1]["game"])
b.update(10000)
check("deal", b.deal["seed"] == 777 && b.peer == "boardA" && a.peer == "boardB")
a.record([:move, 1, 2, 3]); a.record([:end_turn])
b.update(20000); b.update(21000)
check("b got", b.next_command == [:move, 1, 2, 3] && b.next_command == [:end_turn] && b.next_command.nil?)
b.record([:build, 4, 5, "tank"]); b.record([:end_turn])
a.update(30000); a.update(31000)
check("a got", a.next_command == [:build, 4, 5, "tank"] && a.next_command == [:end_turn])
5.times { |i| a.update(40000 + i * 500); b.update(40000 + i * 500) }
check("no doubles", a.next_command.nil? && b.next_command.nil?)
# The since race: a asks, then plays; b takes a's move; a's answer then
# holds a's own move: it must not come in twice.
a.update(60000)                       # a's since(n) is on its way
a.record([:move, 7, 1, 1])
b.update(61000)                       # b asks a and gets the move
b.update(62000)
a.update(63000)                       # a reads its answer: [the move]
check("race: b got it", b.next_command == [:move, 7, 1, 1])
check("race: a not twice", a.next_command.nil?)
5.times { |i| a.update(70000 + i * 500); b.update(70000 + i * 500) }
check("race: logs alike", a.instance_variable_get(:@log) == b.instance_variable_get(:@log))
c = NfNet.new("boardC", 5); NODES["boardC"] = c
c.look; 3.times { |i| c.update(50000 + i * 3000) }
check("taken battle not listed", c.found.empty?)
b.close
check("bye", a.left?)
d = NfNet.new("boardD", 6); NODES["boardD"] = d
e = NfNet.new("boardE", 5); NODES["boardE"] = e
e.open(0, false, 2, 9)
d.look; 3.times { |i| d.update(80000 + i * 3000) }
f = d.found.find { |p, _| p.start_with?("boardE/") }
check("other version listed, marked", f && !d.same_version?(f[1]))
d.join_battle(f[0], f[1]["game"]); d.update(90000)
check("other version refused", d.deal.nil? && d.refused == "version differs" && e.peer.nil?)
puts "net ok"
