# frozen_string_literal: true

# A Family mruby device (a Modern board, e.g. Tab5 or P4-Nano) driven over
# Wi-Fi through its remote control server on port 80: send an app to it,
# start and stop it, look at the screen, click and type. Standard library
# only.
#
# Adapted from the family-mruby repository's tools/: fmrb_rd_token.rb (the
# token store, its file format and pairing), fmrb_rd_fs.rb (/fs/*),
# fmrb_rd_launch.rb / fmrb_rd_ps.rb / fmrb_rd_kill.rb (/app/*),
# fmrb_rd_snap.rb (one frame of /stream) and fmrb_rd_input.rb (the /ws
# input messages). Only what these tools need is kept.
#
# Where things are kept (per user, never in the repository):
#
#   ~/.config/fmrb/devices.json        the names given with device_add:
#                                      { "devices": { name => { ip, host,
#                                      board, keyboard } }, "default": name }
#   ~/.config/fmrb/remote_tokens.json  the tokens of paired release builds,
#                                      keyed by the board's mDNS name; the
#                                      same file and format as the
#                                      family-mruby tools, so a PC paired by
#                                      either is paired for both
#
# FMRB_CONFIG_DIR moves both. The directory is 0700, the files 0600.
#
# A development build answers anyone and needs no token. A release build
# answers a paired PC only: the owner opens Config > Remote control > Pair a
# PC on the board, reads the six-digit number, and device_add takes it once.

require "base64"
require "digest"
require "fileutils"
require "json"
require "net/http"
require "securerandom"
require "socket"
require "time"
require "uri"

require_relative "input"
require_relative "keymap"
require_relative "table"

module FmrbDev
  class Error < StandardError; end unless const_defined?(:Error)

  # devices.json and remote_tokens.json.
  module DeviceStore
    TOKEN_HEADER = "X-Fmrb-Token"

    module_function

    def dir = ENV["FMRB_CONFIG_DIR"].to_s.empty? ? File.join(Dir.home, ".config", "fmrb") : ENV["FMRB_CONFIG_DIR"]
    def devices_path = File.join(dir, "devices.json")
    def tokens_path = File.join(dir, "remote_tokens.json")

    def read(path, key)
      doc = JSON.parse(File.read(path))
      doc.is_a?(Hash) && doc[key].is_a?(Hash) ? doc : { key => {} }
    rescue Errno::ENOENT, JSON::ParserError
      { key => {} }
    end

    # Written beside and renamed over, 0600 in a 0700 directory.
    def write(path, doc)
      FileUtils.mkdir_p(dir, mode: 0o700)
      File.chmod(0o700, dir) rescue nil
      tmp = "#{path}.tmp#{Process.pid}"
      File.open(tmp, File::WRONLY | File::CREAT | File::TRUNC, 0o600) { |f| f.write(JSON.pretty_generate(doc)) }
      File.chmod(0o600, tmp)
      File.rename(tmp, path)
    end

    def devices = read(devices_path, "devices")
    def save_devices(doc) = write(devices_path, doc)

    def token(host)
      return nil if host.to_s.empty?
      read(tokens_path, "boards").dig("boards", host.to_s.delete_suffix(".local"), "token")
    end

    def save_token(host, token, ip, board)
      doc = read(tokens_path, "boards")
      doc["boards"].each { |name, e| e.delete("ip") if name != host && e["ip"] == ip }
      doc["boards"][host] = { "token" => token, "ip" => ip, "board" => board, "paired_at" => Time.now.utc.iso8601 }
      write(tokens_path, doc)
    end
  end

  # HTTP, the MJPEG stream and the input WebSocket of one board.
  class DeviceLink
    HTTP_TIMEOUT = 10
    # /ws messages (fmruby-core main/drivers/remote_desktop/rd_input.c);
    # modifiers are FMRB_KEYMAP_MOD_* (fmrb_keymap.h).
    MSG_MOUSE_MOVE = 0x01
    MSG_MOUSE_BUTTON = 0x02
    MSG_KEY = 0x03
    MSG_MOUSE_WHEEL = 0x06
    MOD_SHIFT = 0x01
    MOD_CTRL = 0x04
    MOD_ALT = 0x10

    attr_reader :addr, :host

    # addr: "IP" or "IP:PORT". host: the board's mDNS name (its token's key).
    def initialize(addr, host: nil)
      @addr = addr
      @host = host
      h, p = addr.split(":", 2)
      @ip = h
      @port = (p || 80).to_i
    end

    def token = DeviceStore.token(@host)

    # GET /status: ip, mode, board, host, guard. Needs no token.
    def status
      res = http(Net::HTTP::Get, "/status", auth: false, timeout: 5)
      raise Error, "#{@addr} answered #{res.code} to /status; is it a Family mruby board?" unless res.code == "200"
      JSON.parse(res.body)
    rescue JSON::ParserError
      raise Error, "#{@addr}: /status is not JSON; is it a Family mruby board?"
    end

    # POST /pair?code=: the token for this PC, or nil for a development build.
    def pair(code)
      code = code.to_s.strip
      raise Error, "pair_code is the six digits the board shows in Config > Remote control > Pair a PC" unless code.match?(/\A\d{1,6}\z/)
      res = http(Net::HTTP::Post, "/pair?code=#{code}", auth: false)
      doc = JSON.parse(res.body) rescue nil
      raise Error, "#{@addr} answered #{res.code} to /pair: #{res.body.to_s[0, 200]}" unless doc.is_a?(Hash)
      raise Error, "pairing refused: #{doc['err']} (#{doc['guard']})" unless doc["ok"]
      doc["token"].to_s.empty? ? nil : doc["token"]
    end

    # A JSON request; raises with the board's reason unless it says ok.
    def json(klass, route, query = {}, body: nil, timeout: HTTP_TIMEOUT, allow: [])
      res = http(klass, route_with(route, query), body: body, timeout: timeout)
      doc = JSON.parse(res.body) rescue nil
      # /app/list answers without "ok"; the others say ok: true or false.
      return doc if doc.is_a?(Hash) && (doc["ok"] == true || allow.include?(res.code.to_i) ||
                                        (res.code == "200" && !doc.key?("ok")))
      if res.code == "404" && !(doc.is_a?(Hash) && doc.key?("ok"))
        raise Error, "#{route}: this firmware does not have it (404); a release from before 2026-11-16 has no remote control"
      end
      raise Error, "#{route} #{query.values.first}: #{res.code} #{doc ? doc['err'] : res.body.to_s[0, 200]}"
    end

    def get_file(path)
      res = http(Net::HTTP::Get, route_with("/fs/get", path: path), timeout: 60)
      raise Error, "/fs/get #{path}: #{res.code}" unless res.code == "200"
      res.body.b
    end

    def put_file(path, data)
      json(Net::HTTP::Put, "/fs/put", { path: path }, body: data, timeout: 30 + data.bytesize / 20_000)
    end

    # One JPEG of the MJPEG stream.
    def snapshot(timeout: 15)
      s = TCPSocket.new(@ip, @port, connect_timeout: 5)
      auth = token ? "#{DeviceStore::TOKEN_HEADER}: #{token}\r\n" : ""
      s.write("GET /stream HTTP/1.1\r\nHost: #{@ip}\r\n#{auth}Connection: close\r\n\r\n")
      buf = +"".b
      deadline = Time.now + timeout
      while Time.now < deadline
        break unless IO.select([s], nil, nil, deadline - Time.now)
        chunk = s.read_nonblock(16_384, exception: false)
        break if chunk.nil?
        next if chunk == :wait_readable
        buf << chunk
        if buf.start_with?("HTTP/".b) && buf.include?("\r\n\r\n".b)
          code = buf[%r{\AHTTP/1\.[01] (\d+)}n, 1].to_i
          denied!(buf.split("\r\n\r\n".b, 2)[1]) if code == 401
          raise Error, "/stream: #{code}" if code != 200
        end
        soi = buf.index("\xFF\xD8".b) or next
        eoi = buf.index("\xFF\xD9".b, soi + 2) or next
        return buf.byteslice(soi, eoi + 2 - soi)
      end
      raise Error, "no frame from #{@addr}/stream in #{timeout}s"
    ensure
      s&.close
    end

    # Opens /ws (asking /auth first: a refused WebSocket cannot say why),
    # yields a sender, closes.
    def websocket
      s = open_stream("/ws", websocket: true)
      yield(->(payload) { ws_send(s, payload) })
    ensure
      s&.close
    end

    # A socket on a route that goes on sending (/ws, /ws_video, /stream),
    # its answer's headers read; the caller closes it. Asks /auth first.
    def open_stream(route, websocket:)
      http(Net::HTTP::Get, "/auth", timeout: 5) # raises with the steps on a 401
      tok = token
      s = TCPSocket.new(@ip, @port, connect_timeout: 5)
      head = "Host: #{@ip}\r\n"
      head += "#{DeviceStore::TOKEN_HEADER}: #{tok}\r\n" if tok
      path = route
      if websocket
        # The token goes in the query as well: the firmware's handler runs
        # after the handshake, when the headers can no longer be read.
        path += "?token=#{tok}" if tok
        head += "Upgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\n" \
                "Sec-WebSocket-Key: #{Base64.strict_encode64(SecureRandom.random_bytes(16))}\r\n"
      end
      s.write("GET #{path} HTTP/1.1\r\n#{head}\r\n")
      raise Error, "#{route}: no answer" unless IO.select([s], nil, nil, 5)
      line = s.gets.to_s
      raise Error, "#{route} refused: #{line.strip}" unless line.include?(websocket ? " 101" : " 200")
      loop { break if s.gets.to_s.strip.empty? }
      s
    rescue StandardError
      s&.close
      raise
    end

    # A GET answered as it comes, for a route an older firmware may not have
    # (the caller looks at the code).
    def get(route) = http(Net::HTTP::Get, route)

    private

    def ws_send(s, payload)
      mask = SecureRandom.random_bytes(4)
      masked = payload.bytes.each_with_index.map { |b, i| b ^ mask.getbyte(i % 4) }.pack("C*")
      s.write([0x82, 0x80 | payload.bytesize].pack("C2") + mask + masked)
    end

    def route_with(route, query)
      return route if query.empty?
      "#{route}?" + query.map { |k, v| "#{k}=#{URI.encode_www_form_component(v.to_s)}" }.join("&")
    end

    def http(klass, path, body: nil, auth: true, timeout: HTTP_TIMEOUT)
      req = klass.new(path)
      tok = auth ? token : nil
      req[DeviceStore::TOKEN_HEADER] = tok if tok
      if body
        req.body = body
        req["Content-Type"] = "application/octet-stream"
      end
      res = Net::HTTP.start(@ip, @port, open_timeout: 5, read_timeout: timeout) { |h| h.request(req) }
      denied!(res.body) if auth && res.code == "401"
      res
    rescue Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ENETUNREACH, Errno::ETIMEDOUT,
           Net::OpenTimeout, SocketError => e
      raise Unreachable, "#{@addr} does not answer (#{e.class.name.split('::').last}): is the board on and on this network?"
    end

    def denied!(body)
      doc = JSON.parse(body.to_s) rescue nil
      reason = doc.is_a?(Hash) && doc["err"] ? doc["err"] : "the board refused this PC"
      steps = if doc.is_a?(Hash) && doc["guard"] == "closed"
                "On the board: Config > Remote control: ON. A PC paired before needs nothing more."
              else
                "On the board: Config > Remote control, step to Pair a PC and read the six-digit number; " \
                  "then device_add again with pair_code."
              end
      raise Error, "401 #{reason}. #{steps}"
    end
  end

  class Unreachable < Error; end

  # What the tools do with the registered devices.
  class Devices
    # Room kept free on the board's filesystem after a push.
    RESERVE_BYTES = 64 * 1024
    # The mark a push leaves in /app/usr/<id>/. The App Store keeps no record
    # of its own beyond the files it writes (its installed list is "the
    # folder has <id>.app.toml", fmruby-core main/ruby/default_app/
    # appstore.app.rb), so an app folder with <id>.app.toml and without this
    # mark was put there by the store (or another way than this tool) and is
    # not overwritten unless asked. The launcher lists *.app.rb only, so it
    # does not see the mark; the store's reinstall or removal deletes the
    # whole folder, the mark with it.
    PUSH_MARK = ".fmrb_dev_push"

    def initialize(runtime)
      @rt = runtime
    end

    # Registers (or updates) a device by name; pairs a release build.
    def add(name:, ip:, pair_code: nil, keyboard: nil, default: true)
      raise Error, "ip is the board's address (Config shows it, or its remote desktop page)" if ip.to_s.strip.empty?
      name = name.to_s.strip
      raise Error, "name: letters, digits, - and _ only" unless name.match?(/\A[A-Za-z0-9_-]{1,32}\z/)
      raise Error, "keyboard: us or jp" if keyboard && !%w[us jp].include?(keyboard)
      link = DeviceLink.new(ip.strip)
      st = link.status
      raise Error, "#{ip} has no remote desktop (/status mode #{st['mode'].inspect}); only Modern boards can be driven" if st["mode"] == "none"
      host = st["host"]
      link = DeviceLink.new(ip.strip, host: host)
      guard = st["guard"] || "free"
      paired = nil
      if pair_code && !pair_code.to_s.empty?
        tok = link.pair(pair_code)
        if tok
          DeviceStore.save_token(host, tok, st["ip"] || ip, st["board"])
          paired = "paired; token kept in #{DeviceStore.tokens_path}"
        else
          paired = "not needed (a development build)"
        end
      end
      layout = keyboard || device_layout(link) || "us"
      doc = DeviceStore.devices
      doc["devices"][name] = { "ip" => ip.strip, "host" => host, "board" => st["board"], "keyboard" => layout }
      doc["default"] = name if default || doc["default"].nil?
      DeviceStore.save_devices(doc)
      access = case guard
               when "free" then "open (a development build: no pairing)"
               when "open" then link.token ? "paired" : "needs pairing: give pair_code (Config > Remote control > Pair a PC)"
               else "remote control is OFF on the board (Config > Remote control)"
               end
      r = { name: name, ip: ip.strip, board: st["board"], host: host, build: guard == "free" ? "development" : "release",
            access: access, keyboard: layout, default: doc["default"] == name, saved_in: DeviceStore.devices_path }
      r[:pairing] = paired if paired
      r
    end

    def list
      doc = DeviceStore.devices
      doc["devices"].map do |name, d|
        { name: name, ip: d["ip"], board: d["board"], host: d["host"], keyboard: d["keyboard"],
          token: DeviceStore.token(d["host"]) ? "stored" : "none", default: doc["default"] == name }
      end
    end

    def remove(name)
      doc = DeviceStore.devices
      raise Error, "no device named #{name}" unless doc["devices"].delete(name)
      doc["default"] = doc["devices"].keys.first if doc["default"] == name
      DeviceStore.save_devices(doc)
      { removed: name, note: "a token stays in #{DeviceStore.tokens_path} (the board forgets PCs in Config)" }
    end

    # The link to a named device (or the default one). When the stored
    # address stops answering, the board's mDNS name is tried (DHCP moves it).
    def link(name = nil)
      doc = DeviceStore.devices
      raise Error, "no device registered; device_add with its name and ip first" if doc["devices"].empty?
      name = name.to_s.empty? ? (doc["default"] || doc["devices"].keys.first) : name
      d = doc["devices"][name] or raise Error, "no device named #{name} (device_list shows them)"
      l = DeviceLink.new(d["ip"], host: d["host"])
      begin
        st = l.status
      rescue Unreachable => e
        ip = mdns(d["host"]) or raise Error, "#{e.message} If its address changed, device_add #{name} with the new ip."
        l = DeviceLink.new(ip, host: d["host"])
        st = l.status
        d["ip"] = ip
        DeviceStore.save_devices(doc)
      end
      if d["host"] && st["host"] && st["host"] != d["host"]
        raise Error, "#{d['ip']} is now another board (#{st['host']}, not #{d['host']}); device_add #{name} with its new ip"
      end
      [name, l, d, st]
    end

    # --- push -----------------------------------------------------------------

    # The files the App Store installs: manifest, script, app_files (a "dir/"
    # entry expanded to the files under it), stamps. Paths relative to the
    # app directory, some of them in directories ("assets/a.png").
    def install_set(dir)
      require File.join(@rt.config.root, "tools", "manifest")
      m = Manifest.load(dir)
      Manifest.install_files(m).map do |n|
        path = File.join(dir, n)
        raise Error, "#{@rt.rel(path)}: listed in the manifest but missing" unless File.file?(path)
        n
      end
    rescue Manifest::Error => e
      raise Error, e.message.sub("#{@rt.config.root}/", "")
    end

    # The app, and first what it requires (app_requires, as the store would
    # install them): each sends only what differs, so a dependency already
    # there costs a listing. A dependency the App Store installed is left as
    # it is when it is at least the version app_requires_min asks for.
    def push(spec, device: nil, overwrite: false)
      require File.join(@rt.config.root, "tools", "manifest")
      dir = @rt.resolve_app(spec)
      name, l, = link(device)
      mins = Manifest.load(dir)["app_requires_min"]
      mins = {} unless mins.is_a?(Hash)
      deps = @rt.requires_of(dir).map do |d|
        push_dir(d, l, name, overwrite, min: mins[File.basename(d)] || "0.0.0")
      end
      r = push_dir(dir, l, name, overwrite)
      r[:requires] = deps unless deps.empty?
      r
    rescue Manifest::Error => e
      raise Error, e.message.sub("#{@rt.config.root}/", "")
    end

    # min: the dependency's lowest version (a dependency), nil (the app).
    def push_dir(dir, l, name, overwrite, min: nil)
      id = File.basename(dir)
      raise Error, "#{@rt.rel(dir)}: the directory name must be the app id ([a-z0-9_])" unless id.match?(/\A[a-z0-9_]{1,31}\z/)
      names = install_set(dir)
      t0 = Time.now
      remote_dir = "/app/usr/#{id}"
      on_board = remote_tree(l, remote_dir)
      marked = on_board.key?(PUSH_MARK)
      if !marked && on_board.key?("#{id}.app.toml") && !overwrite && min
        have = l.get_file("#{remote_dir}/#{id}.app.toml")[/^\s*app_version\s*=\s*"([^"]*)"/, 1].to_s
        if (have.split(".").map(&:to_i) <=> min.split(".").map(&:to_i)) >= 0
          return { app: id, kept: "the App Store's #{id} #{have} (at least #{min}); pass overwrite: true (--overwrite) to send this checkout's" }
        end
        raise Error, "#{remote_dir} on #{name} holds #{id} #{have} installed by the App Store, older than the " \
                     "#{min} needed; nothing was sent. Pass overwrite: true (--overwrite) to send this checkout's"
      end
      if !marked && on_board.key?("#{id}.app.toml") && !overwrite
        raise Error, "#{remote_dir} on #{name} holds #{id} installed by the App Store (or another way than " \
                     "device_push: it has no #{PUSH_MARK}); nothing was sent. Sending would replace the " \
                     "store's copy with this checkout's; pass overwrite: true (--overwrite) to do that"
      end
      on_board.delete(PUSH_MARK)
      plan = names.map do |n|
        data = File.binread(File.join(dir, n))
        e = on_board[n]
        same = e && !e["dir"] && e["size"] == data.bytesize && remote_md5(l, "#{remote_dir}/#{n}") == Digest::MD5.hexdigest(data)
        { name: n, data: data, same: same, old: e ? e["size"].to_i : 0 }
      end
      send = plan.reject { |p| p[:same] }
      need = send.sum { |p| p[:data].bytesize - p[:old] }
      df = begin
        l.json(Net::HTTP::Get, "/fs/df", { path: "/app" })
      rescue Error
        nil
      end
      if df && need.positive? && df["free"].to_i - need < RESERVE_BYTES
        raise Error, "not enough room on #{name}: #{need} bytes to send, #{df['free']} free " \
                     "(#{RESERVE_BYTES / 1024} KB kept free); nothing was sent"
      end
      unless send.empty? && marked
        l.json(Net::HTTP::Post, "/fs/mkdir", { path: "/app/usr" })
        l.json(Net::HTTP::Post, "/fs/mkdir", { path: remote_dir })
      end
      # The directories the files to send sit in, each parent before its
      # children; the ones already on the board are left alone.
      send.flat_map { |p| parents_of(p[:name]) }.uniq.each do |d|
        next if on_board.dig(d, "dir")
        l.json(Net::HTTP::Post, "/fs/mkdir", { path: "#{remote_dir}/#{d}" })
      end
      # The mark goes first, so a push cut short is still this tool's to redo.
      l.put_file("#{remote_dir}/#{PUSH_MARK}", %({"sent_by":"fmrb_dev device_push","app":"#{id}"}\n)) unless marked
      sent = send.map do |p|
        path = "#{remote_dir}/#{p[:name]}"
        l.put_file(path, p[:data])
        got = remote_md5(l, path)
        want = Digest::MD5.hexdigest(p[:data])
        if got ? got != want : remote_entries(l, File.dirname(path)).dig(File.basename(p[:name]), "size") != p[:data].bytesize
          raise Error, "#{path}: what landed on the board differs from #{@rt.rel(File.join(dir, p[:name]))}; push again"
        end
        "#{p[:name]} (#{p[:data].bytesize} bytes)"
      end
      rescan = sent.empty? ? nil : rescan(l)
      extra = on_board.reject { |_n, e| e["dir"] }.keys - names
      r = { device: name, app: id, device_path: "#{remote_dir}/#{id}.app.rb", sent: sent,
            unchanged: plan.select { |p| p[:same] }.map { |p| p[:name] },
            checked: remote_md5_supported?(l) ? "md5" : "size", seconds: (Time.now - t0).round(1) }
      r[:free_after] = df["free"].to_i - [need, 0].max if df
      r[:launcher] = rescan if rescan
      r[:not_in_app] = extra unless extra.empty?
      r[:replaced] = "the copy that was not sent by device_push (overwrite: true)" if !marked && overwrite && !on_board.empty?
      r
    end

    # Deletes /app/usr/<id>/ on the board: only an app of this checkout.
    # A copy the store installed (the same test as push's) is kept unless force.
    def remove_app(spec, device: nil, force: false)
      dir = @rt.resolve_app(spec)
      id = File.basename(dir)
      name, l, = link(device)
      remote_dir = "/app/usr/#{id}"
      entries = remote_tree(l, remote_dir)
      return { device: name, app: id, removed: false, note: "#{remote_dir} is not on the board" } if entries.empty? && !dir_exists?(l, remote_dir)
      if !entries.key?(PUSH_MARK) && entries.key?("#{id}.app.toml") && !force
        raise Error, "#{remote_dir} on #{name} holds #{id} installed by the App Store (or another way than " \
                     "device_push: it has no #{PUSH_MARK}); nothing was deleted. Pass force: true (--force) " \
                     "only if the user wants the installed app gone"
      end
      stop(l, dir)
      # Only what a push puts there: anything else may be the user's.
      files, dirs = entries.partition { |_n, e| !e["dir"] }.map { |kv| kv.map(&:first) }
      others = files - install_set(dir) - [PUSH_MARK]
      unless others.empty?
        raise Error, "#{remote_dir} on #{name} also holds #{others.join(', ')}, which this app does not " \
                     "send; nothing was deleted (remove it on the board if it is not needed)"
      end
      files.each { |n| l.json(Net::HTTP::Delete, "/fs/del", { path: "#{remote_dir}/#{n}" }) }
      # the directories, the deepest first, so each is empty when it goes
      dirs.sort_by { |d| -d.count("/") }.each { |d| l.json(Net::HTTP::Delete, "/fs/del", { path: "#{remote_dir}/#{d}" }) }
      l.json(Net::HTTP::Delete, "/fs/del", { path: remote_dir })
      { device: name, app: id, removed: true, files: files, launcher: rescan(l) }
    end

    # --- apps -----------------------------------------------------------------

    # The apps with their pool (used / peak / total) and the lowest free
    # stack; a firmware before these numbers gives pid, name and state, and
    # the table leaves the other columns empty.
    def ps(device: nil)
      name, l, = link(device)
      apps = l.json(Net::HTTP::Get, "/app/list")["apps"] || []
      { device: name, apps: apps, table: Table.ps(apps) }
    end

    # The board as a whole: memory, versions, storage (fs: walks the
    # filesystems' metadata, a little slower), apps against the slots, the
    # display's tables, the Wi-Fi signal. A firmware without /sys/info
    # answers 404: info is nil then, and the note says so.
    def info(device: nil, fs: true)
      name, l, = link(device)
      res = l.get(fs ? "/sys/info?fs=1" : "/sys/info")
      doc = JSON.parse(res.body) rescue nil
      doc = nil unless res.code == "200" && doc.is_a?(Hash)
      if doc.nil? && res.code != "404"
        raise Error, "/sys/info: #{res.code} #{res.body.to_s[0, 200]}"
      end
      { device: name, info: doc, table: Table.info(doc) }
    end

    def launch(spec, device: nil)
      dir = @rt.resolve_app(spec)
      id = File.basename(dir)
      name, l, = link(device)
      path = "/app/usr/#{id}/#{id}.app.rb"
      unless remote_entries(l, "/app/usr/#{id}").key?("#{id}.app.rb")
        raise Error, "#{path} is not on #{name}; device_push #{id} first"
      end
      stopped = stop(l, dir)
      sleep 0.3 unless stopped.empty?
      r = l.json(Net::HTTP::Post, "/app/launch", { path: path }, timeout: 15)
      { device: name, app: id, path: path, pid: r["pid"], stopped_before: stopped }
    end

    def kill(pid: nil, app: nil, device: nil)
      name, l, = link(device)
      if pid
        l.json(Net::HTTP::Post, "/app/kill", { pid: Integer(pid) })
        return { device: name, stopped: [Integer(pid)] }
      end
      raise Error, "kill needs pid or app" if app.to_s.empty?
      stopped = stop(l, @rt.resolve_app(app))
      { device: name, stopped: stopped, note: stopped.empty? ? "it was not running" : nil }.compact
    end

    # --- screen and input -----------------------------------------------------

    def screenshot(device: nil)
      name, l, _d, st = link(device)
      raise Error, "#{name} has no remote desktop (/status mode none)" if st["mode"] == "none"
      jpeg = l.snapshot
      { device: name, jpeg: jpeg, size: jpeg_size(jpeg) }
    end

    # The same words as the runtime's input, minus ime; alt+ works here.
    def input(words, device: nil)
      name, l, d, = link(device)
      chars = Keymap.for(d["keyboard"] || "us")
      msgs = to_messages(words, chars, d["keyboard"] || "us")
      l.websocket do |send|
        msgs.each do |m|
          if m.is_a?(Numeric)
            sleep(m / 1000.0)
          else
            send.call(m)
            sleep 0.03
          end
        end
      end
      { device: name, events: msgs.count { |m| !m.is_a?(Numeric) }, keyboard: d["keyboard"] || "us" }
    end

    private

    def mdns(host)
      return nil if host.to_s.empty?
      Addrinfo.getaddrinfo("#{host}.local", 80, Socket::AF_INET).first&.ip_address
    rescue SocketError
      nil
    end

    # The board's keyboard layout from its /etc/system_conf.toml, or nil.
    def device_layout(l)
      text = l.get_file("/etc/system_conf.toml").force_encoding("UTF-8")
      text[/^\s*keyboard_layout\s*=\s*"(us|jp)"/, 1]
    rescue Error
      nil
    end

    def remote_entries(l, dir)
      doc = l.json(Net::HTTP::Get, "/fs/list", { path: dir }, allow: [404])
      return {} unless doc["ok"]
      (doc["entries"] || []).to_h { |e| [e["name"], e] }
    end

    # Everything under dir, every level: relative path -> its entry (files
    # and directories; a directory's entry has "dir" => true).
    def remote_tree(l, dir, rel = "")
      out = {}
      remote_entries(l, rel.empty? ? dir : "#{dir}/#{rel}").each do |n, e|
        path = rel.empty? ? n : "#{rel}/#{n}"
        out[path] = e
        out.merge!(remote_tree(l, dir, path)) if e["dir"]
      end
      out
    end

    # "a/b/c.png" -> ["a", "a/b"]
    def parents_of(path)
      parts = path.split("/")[0...-1]
      (1..parts.size).map { |i| parts[0, i].join("/") }
    end

    def dir_exists?(l, dir)
      parent = File.dirname(dir)
      remote_entries(l, parent).dig(File.basename(dir), "dir") == true
    end

    def remote_md5(l, path)
      return nil unless remote_md5_supported?(l)
      l.json(Net::HTTP::Get, "/fs/md5", { path: path })["md5"]
    rescue Error
      nil
    end

    def remote_md5_supported?(l)
      return @md5 unless @md5.nil?
      @md5 = begin
        l.json(Net::HTTP::Get, "/fs/md5", { path: "/" }, allow: [400, 404, 500])
        true
      rescue Error
        false
      end
    end

    def rescan(l)
      l.json(Net::HTTP::Post, "/app/rescan")
      "asked to read /app again (the launcher lists the app)"
    rescue Error
      "the launcher lists it after a reboot (no /app/rescan on this firmware)"
    end

    # Stops the running copies of the app; returns their pids.
    def stop(l, dir)
      names = @rt.app_names(dir)
      apps = l.json(Net::HTTP::Get, "/app/list")["apps"] || []
      apps.select { |a| names.include?(a["name"].to_s) }.map do |a|
        l.json(Net::HTTP::Post, "/app/kill", { pid: a["pid"] })
        a["pid"]
      end
    end

    def jpeg_size(jpeg)
      i = 2
      while i + 9 < jpeg.bytesize
        return nil unless jpeg.getbyte(i) == 0xFF
        marker = jpeg.getbyte(i + 1)
        len = jpeg.byteslice(i + 2, 2).unpack1("n")
        if (0xC0..0xC3).cover?(marker)
          h, w = jpeg.byteslice(i + 5, 4).unpack("nn")
          return "#{w}x#{h}"
        end
        i += 2 + len
      end
      nil
    end

    # Words -> /ws messages, with Integers for pauses (ms).
    def to_messages(words, chars, layout)
      out = []
      last = [0, 0]
      i = 0
      take = lambda do |n|
        vals = words[i + 1, n]
        raise Error, "#{words[i]}: needs #{n} argument(s)" if vals.nil? || vals.length < n
        i += n
        vals.map { |v| Integer(v.to_s, 10) rescue raise(Error, "#{v.inspect} is not a number") }
      end
      button = lambda do |b, state, x, y|
        [DeviceLink::MSG_MOUSE_BUTTON, x, y, b, state].pack("Cs<s<C2")
      end
      while i < words.length
        cmd = words[i]
        case cmd
        when "sleep" then out << take.call(1)[0]
        when "move"
          last = take.call(2)
          out << [DeviceLink::MSG_MOUSE_MOVE, *last].pack("Cs<s<")
        when "wheel"
          out << [DeviceLink::MSG_MOUSE_WHEEL, *last, take.call(1)[0].clamp(-127, 127)].pack("Cs<s<c")
        when "click", "down", "up"
          last = take.call(2)
          b = 1
          if words[i + 1] == "--button"
            b = Integer(words[i + 2].to_s, 10) rescue raise(Error, "--button needs 1, 2 or 3")
            i += 2
          end
          if cmd == "click"
            out << [DeviceLink::MSG_MOUSE_MOVE, *last].pack("Cs<s<") << 60
            out << button.call(b, 1, *last) << 60 << button.call(b, 0, *last)
          else
            out << button.call(b, cmd == "down" ? 1 : 0, *last)
          end
        when "key", "keydown", "keyup"
          spec = words[i + 1] or raise Error, "#{cmd}: needs a key name"
          i += 1
          sc, mod = key_lookup(spec, chars)
          out << [DeviceLink::MSG_KEY, 1, sc, mod].pack("C4") unless cmd == "keyup"
          out << 80 if cmd == "key"
          out << [DeviceLink::MSG_KEY, 0, sc, mod].pack("C4") unless cmd == "keydown"
        when "text"
          str = words[i + 1] or raise Error, "text: needs a string"
          i += 1
          str.each_char do |c|
            sc, shift = chars[c] || Input.fallback(c)
            raise Error, "text: cannot type #{c.inspect} with the #{layout} layout (a device takes ASCII only here)" unless sc
            mod = shift ? DeviceLink::MOD_SHIFT : 0
            out << [DeviceLink::MSG_KEY, 1, sc, mod].pack("C4") << 40 << [DeviceLink::MSG_KEY, 0, sc, mod].pack("C4") << 40
          end
        when "ime"
          raise Error, "ime does not reach a device (its remote input has keys and the mouse only); " \
                       "try Japanese text in the runtime"
        else
          raise Error, "unknown command #{cmd.inspect} (move click down up key keydown keyup wheel text sleep)"
        end
        i += 1
      end
      out
    end

    def key_lookup(spec, chars)
      mod = 0
      name = spec
      loop do
        if name.start_with?("shift+") then mod |= DeviceLink::MOD_SHIFT; name = name[6..]
        elsif name.start_with?("ctrl+") then mod |= DeviceLink::MOD_CTRL; name = name[5..]
        elsif name.start_with?("alt+") then mod |= DeviceLink::MOD_ALT; name = name[4..]
        else break
        end
      end
      low = name.downcase
      return [Input::SPECIAL_KEYS[low][0], mod] if Input::SPECIAL_KEYS.key?(low)
      if name.length == 1
        sc, shift = chars[name] || Input.fallback(name)
        return [sc, mod | (shift ? DeviceLink::MOD_SHIFT : 0)] if sc
      end
      raise Error, "unknown key #{spec.inspect} (a-z 0-9 enter esc tab space backspace up down left right " \
                   "home end pageup pagedown insert delete f1-f12, with shift+ ctrl+ alt+)"
    end
  end
end
