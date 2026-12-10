# nova_front: a battle between two boards over Asterism (no game host).
#
# Each board's app is "nova_front" on the network and exposes one object,
# "match" (<node>/nova_front/match), with these calls:
#   info              the battle this board has opened and waits on, or nil:
#                     {"game", "map", "fog", "side", "ver"} (side: the opener's)
#   join(game, ver)   take that battle; the answer is
#                     {"game", "seed", "map", "fog", "side", "ver"} (the
#                     opener's side). Refused unless ver, the joiner's
#                     version (NfNet.version), is the opener's.
#   since(game, n)    the battle's commands from the n-th on (an Array)
#   bye(game)         the other side has left the battle
#
# Both boards keep the same list of commands: their own and the other's, in
# the order they were carried out. Turns take turns, so only one side adds
# at a time, and each side asks the other, every POLL_MS, for what it has
# beyond its own list's length. A board that drops off the network asks
# again from where it stopped when it is back: nothing is lost or doubled.
# Commands travel with their name as a String ("move", ...).
#
# The two boards work the battle out each on its own, from the same seed and
# commands. In case they still come apart (a fault in the rules, a command
# lost), the side that ends its turn adds its whole battle to it,
# ["end_turn", NfRules#state]; the other side compares it with its own after
# the end_turn and takes it if they differ. So a turn ends with both
# boards the same.
class NfNet
  APP = "nova_front"
  OBJECT = "match"
  POLL_MS = 400        # how often to ask the other side for its commands
  SCAN_MS = 2000       # how often the list of opened battles is looked for
  QUIET_MS = 6000      # no answer for this long: "waiting for the other side"
  CALL_S = 3           # a call's time limit, seconds
  RETRY_MS = 10000     # how long to wait before connecting again
  NAMES = { "move" => :move, "attack" => :attack, "capture" => :capture,
            "build" => :build, "end_turn" => :end_turn }

  # found: the opened battles seen, [[path, info], ...]
  # deal: the opener's answer to join (a Hash), once it came
  attr_reader :found, :deal, :peer, :game

  # The version of everything both boards must have alike to play each
  # other: the rules, the data, the maps and this file. A sum of their bytes
  # (kept under 2**24, as the board's Integer is small).
  def self.version(root, files)
    h = 0
    i = 0
    while i < files.size
      s = ::File.open(root + files[i], "r") { |f| f.read }
      n = s.bytesize
      j = 0
      while j < n
        h = (h * 31 + s.getbyte(j)) % 16777213
        j += 1
      end
      s = nil
      i += 1
    end
    h
  end

  # ver: NfNet.version of this board's files.
  def initialize(app, ver)
    @ver = ver
    # A try to connect holds the app for a few seconds when the router is
    # not there: not too often, so a battle stays playable meanwhile.
    @link = FmrbAsterism::Link.new(app, APP, tag: "nova", retry_ms: RETRY_MS)
    @offer = nil       # the battle this board opened: the info Hash
    @game = nil        # the battle's id, once opened or joined
    @peer = nil        # the other board's node
    @log = []          # every command of the battle, in order (as sent)
    @inbox = []        # the other side's commands not yet carried out here
    @call = nil        # a since / join on its way
    @asked = 0         # the length of @log when the since on its way was sent
    @scans = []        # info calls on their way, [[path, future], ...]
    @found = []
    @deal = nil
    @refused = nil
    @left = false      # the other side said bye
    @heard_at = 0      # when the other side last answered or called
    @poll_at = 0
    @scan_at = 0
  end

  # ---- for the app ----------------------------------------------------------

  # Every on_update: answers calls, collects answers, asks for more.
  def update(now)
    return unless @link.update
    if @game && @peer
      collect(now)
      ask(now)
    elsif @call                    # a join on its way
      collect_join(now)
    elsif @offer.nil? && @game.nil? && @scanning
      scan(now)
    end
  end

  def connected?
    @link.up?
  end

  # Why it is not connected ("" while it is).
  def reason
    @link.reason
  end

  # Called by the app's link_up: (again) after every connect.
  def link_up(link)
    link.conn.expose(OBJECT, self, methods: { info: 0, join: 2, since: 2, bye: 1 })
  end

  # Open a battle and wait for someone to take it.
  def open(map_i, fog, side, seed)
    @game = "#{@link.node}-#{seed}"
    @offer = { "game" => @game, "map" => map_i, "fog" => fog, "side" => side, "seed" => seed,
               "ver" => @ver }
  end

  # Look for opened battles (found) until join or stop.
  def look
    @scanning = true
    @scan_at = 0
  end

  # Ask the board at path for the battle game; deal holds the answer.
  def join_battle(path, game)
    @scanning = false
    @deal = nil
    @refused = nil
    @call = proxy(path).async.join(game, @ver)
    @join_path = path
  rescue ::Asterism::Error => e
    @call = nil
    @refused = e.message
  end

  # Why the last join failed, or nil.
  def refused
    @refused
  end

  def joining?
    !@call.nil? && @peer.nil?
  end

  # A command carried out on this board: the other side will ask for it.
  def record(cmd)
    @log << encode(cmd)
  end

  # The other side's next command (a Symbol-named Array), or nil.
  def next_command
    return nil if @inbox.empty?
    decode(@inbox.shift)
  end

  # No word from the other side for a while.
  def quiet?(now)
    !connected? || now - @heard_at > QUIET_MS
  end

  # Is v (an info from found) a battle this board can play?
  def same_version?(v)
    v["ver"] == @ver
  end

  # The other side has left the battle.
  def left?
    @left
  end

  # Leave the battle (the other side is told, not waited for) and the network.
  def close
    begin
      proxy(peer_path).async.bye(@game) if @peer && @link.up?
    rescue ::Asterism::Error
      nil
    end
    @link.close
  end

  # ---- called from the other board (inside @link.update) -------------------

  def info
    return nil if @offer.nil? || @peer
    o = @offer
    { "game" => o["game"], "map" => o["map"], "fog" => o["fog"], "side" => o["side"], "ver" => @ver }
  end

  # Taking the battle this board opened.
  def join(game, ver)
    raise ArgumentError, "no such battle" if @offer.nil? || game != @offer["game"]
    raise ArgumentError, "version differs" if ver != @ver
    from = @link.conn.current_call.from
    raise ArgumentError, "taken" if @peer && @peer != from
    @peer = from
    heard
    @offer
  end

  def since(game, n)
    raise ArgumentError, "no such battle" if game != @game
    heard
    n = n.to_i
    return [] if n >= @log.size
    @log[n, @log.size - n]
  end

  def bye(game)
    @left = true if game == @game
    nil
  end

  private

  def heard
    @heard_at = Machine.board_millis
  end

  def proxy(path)
    @link.conn[path, timeout: CALL_S]
  end

  def peer_path
    "#{@peer}/#{APP}/#{OBJECT}"
  end

  def encode(cmd)
    a = cmd.dup
    a[0] = a[0].to_s
    a
  end

  def decode(a)
    c = a.dup
    c[0] = NAMES[c[0]]
    c
  end

  def ask(now)
    return if @call || now < @poll_at
    @poll_at = now + POLL_MS
    @asked = @log.size
    @call = proxy(peer_path).async.since(@game, @asked)
  rescue ::Asterism::Error
    @call = nil
  end

  def collect(now)
    f = @call
    return unless f && f.done?
    @call = nil
    begin
      got = f.value
      heard
      # What this board added while the since was on its way may already
      # be in the other's list, and so in got: skip it, it is here already.
      i = @log.size - @asked
      while got && i < got.size
        @log << got[i]
        @inbox << got[i]
        i += 1
      end
    rescue ::Asterism::Error
      nil                          # asked again after POLL_MS
    end
  end

  def collect_join(now)
    f = @call
    return unless f.done?
    @call = nil
    begin
      d = f.value
      @deal = d
      @game = d["game"]
      @peer = @join_path.split("/")[0]
      heard
    rescue ::Asterism::RemoteError => e
      @refused = e.remote_message
    rescue ::Asterism::Error => e
      @refused = e.message
    end
  end

  # Ask every board's match what it has opened; keep what answered.
  def scan(now)
    i = 0
    while i < @scans.size
      path, f = @scans[i]
      if f.done?
        @scans.delete_at(i)
        begin
          v = f.value
          keep(path, v)
        rescue ::Asterism::Error
          keep(path, nil)
        end
      else
        i += 1
      end
    end
    return if now < @scan_at || !@scans.empty?
    @scan_at = now + SCAN_MS
    me = @link.node
    list = @link.conn.each("*/#{APP}/#{OBJECT}")
    i = 0
    while i < list.size
      px = list[i]
      path = px.asterism_path
      @scans << [path, px.async.info] unless path.start_with?(me + "/")
      i += 1
    end
  rescue ::Asterism::Error
    nil
  end

  def keep(path, v)
    i = 0
    while i < @found.size
      if @found[i][0] == path
        if v
          @found[i] = [path, v]
        else
          @found.delete_at(i)
        end
        return
      end
      i += 1
    end
    @found << [path, v] if v
  end
end
