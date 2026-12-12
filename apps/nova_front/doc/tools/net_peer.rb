# A second "board" on the PC: NfNet over the real Asterism, played by the CPU.
#   ruby apps/nova_front/doc/tools/net_peer.rb open MAP FOG SIDE   (opens a battle and waits)
#   ruby apps/nova_front/doc/tools/net_peer.rb join                (takes the first battle it finds)
# NF_SPOIL=1: on its first turn it spoils its own board (a unit's health),
# so the app must take this board's state at the turn's end.
# NF_VER=n: pretend to be another version (the app must refuse it).
require "asterism"
$stdout.sync = true
ROOT = File.expand_path("../..", __dir__) + "/"
ROUTER = ENV["NF_ROUTER"] || "tcp/127.0.0.1:7447"
module Machine; T0 = Process.clock_gettime(Process::CLOCK_MONOTONIC); def self.board_millis = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - T0) * 1000).to_i; end
module FmrbAsterism
  class Link
    attr_reader :node
    def initialize(app, name, **kw)
      @node = "nf-pc"
      @net = Asterism.connect(ROUTER, node: @node, app: name)
      app.link_up(self)
    end
    def update = (@net.poll; true)
    def up? = true
    def reason = ""
    def conn = @net
    def close = @net.close
  end
end
%w[json board rules ai].each { |n| load ROOT + "engine/#{n}.rb" }
load ROOT + "ui/net.rb"
rd = ->(n) { NfJson.parse(File.read(ROOT + n)) }
MAPS = %w[m01 m02 m03 m04]
class Owner; attr_accessor :net; def link_up(l) = net&.link_up(l); end
o = Owner.new
# The app's NovaFrontApp::NET_FILES.
FILES = %w[engine/board.rb engine/rules.rb ui/net.rb data/terrain.json data/units.json
           maps/m01.json maps/m02.json maps/m03.json maps/m04.json]
ver = ENV["NF_VER"] ? ENV["NF_VER"].to_i : NfNet.version(ROOT, FILES)
puts "version #{ver}"
net = NfNet.allocate; o.net = net; net.send(:initialize, o, ver)
mode = ARGV[0]
if mode == "open"
  map, fog, side = ARGV[1].to_i, ARGV[2] == "fog", ARGV[3].to_i
  seed = 4242
  net.open(map, fog, side, seed)
  puts "open: waiting"
  sleep 0.05 until (net.update(Machine.board_millis); net.peer)
else
  net.look
  loop { net.update(Machine.board_millis); break unless net.found.empty?; sleep 0.05 }
  path, info = net.found[0]
  puts "join #{path} #{info}"
  net.join_battle(path, info["game"])
  sleep 0.05 until (net.update(Machine.board_millis); net.deal || net.refused)
  abort "refused #{net.refused}" if net.refused
  d = net.deal; map, fog, side, seed = d["map"], d["fog"], 3 - d["side"], d["seed"]
end
puts "battle: peer #{net.peer} map #{MAPS[map]} fog #{fog} me #{side}"
bd = NfBoard.new(rd.("data/terrain.json"), rd.("data/units.json"), rd.("maps/#{MAPS[map]}.json"))
ru = NfRules.new(bd, seed, fog)
ai = NfAi.new(ru)
spoiled = false
until ru.winner || net.left?
  net.update(Machine.board_millis)
  if ru.turn == side
    if ENV["NF_SPOIL"] && !spoiled
      u = bd.units.find { |x| x.owner == side }
      puts "spoiling: unit #{u.id} hp #{u.hp} -> 9"
      u.hp = 9
      spoiled = true
    end
    c = ai.next_command
    abort "my command refused #{c}" unless ru.apply(c)
    net.record(c[0] == :end_turn ? [:end_turn, ru.state] : c)
    puts "me: end_turn" if c[0] == :end_turn
    sleep 0.3
  elsif (c = net.next_command)
    puts "them: #{c[0] == :end_turn ? "end_turn" : c.inspect}"
    puts "their command refused: #{c.inspect}" unless ru.apply(c)
    if c[0] == :end_turn && c[1] && ru.state != c[1]
      puts "boards differ: taking theirs"
      ru.load_state(c[1])
    end
  else
    sleep 0.05
  end
end
puts "end: winner #{ru.winner.inspect} left #{net.left?}"
3.times { net.update(Machine.board_millis); sleep 0.5 }
net.close
