# PC test of ui/net.rb: two NfNet joined by a fake Link, no network.
#   ruby apps/nova_front/doc/tools/test_net.rb
module Machine; @t = 0; def self.board_millis = (@t += 50); end
module Asterism; class Error < StandardError; end; class RemoteError < Error; def remote_message = message; end; end
NODES = {}
Fut = Struct.new(:v, :e) do
  def done? = true
  def value = e ? raise(e) : v
end
class Px
  def initialize(net, path, from) = (@net, @path, @from = net, path, from)
  def asterism_path = @path
  def async = self
  def method_missing(m, *a)
    obj = NODES[@path.split("/")[0]]
    $calling = @from
    Fut.new(obj.public_send(m, *a), nil)
  rescue ArgumentError => e
    Fut.new(nil, Asterism::RemoteError.new(e.message))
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
a = NfNet.new("boardA"); b = NfNet.new("boardB")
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
c = NfNet.new("boardC"); NODES["boardC"] = c
c.look; 3.times { |i| c.update(50000 + i * 3000) }
check("taken battle not listed", c.found.empty?)
b.close
check("bye", a.left?)
puts "net ok"
