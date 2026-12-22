#!/usr/bin/env ruby
# frozen_string_literal: true

# Tests of the device tools (tools/fmrb_dev/device.rb) against a fake board
# on a loopback port: registering, pairing a release build and keeping the
# token, pushing only what differs, refusing when the board is full,
# refusing an app the App Store installed, launching and stopping, removing, one frame of the stream, the input
# messages, and ps / info from an older and a newer firmware. Nothing touches ~/.config/fmrb or a real board.
#
#   ruby tools/device_test.rb
#
# The fake answers the way the firmware does (fmruby-core
# main/drivers/devctl/devctl_http.c and remote_desktop/rd_http.c), modelled
# on the family-mruby repository's tools/fmrb_rd_token_test.rb.

require "minitest/autorun"
require "digest"
require "json"
require "socket"
require "tmpdir"
require "uri"

ENV["FMRB_CONFIG_DIR"] = File.join(Dir.mktmpdir("fmrb-device-test"), "conf")
require_relative "fmrb_dev/runtime"
require_relative "fmrb_dev/device"
require_relative "fmrb_dev/record"

class FakeBoard
  TOKEN = "0123456789abcdef0123456789abcdef"
  JPEG = "\xFF\xD8\xFF\xC0\x00\x11\x08\x00\xF0\x01\xAA\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01\xFF\xD9".b
  attr_accessor :guard, :free, :md5, :sys_info
  attr_reader :port, :files, :dirs, :apps, :ws_frames, :hits

  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @guard = nil # nil: development build; :open / :closed: release
    @free = 4 * 1024 * 1024
    @md5 = true
    @sys_info = nil # nil: a firmware without /sys/info (404)
    @files = { "/etc/system_conf.toml" => "keyboard_layout = \"jp\"\n".b }
    @dirs = %w[/ /app /etc /home]
    @apps = [{ "pid" => 0, "name" => "fmrb_kernel", "state" => "running" },
             { "pid" => 2, "name" => "system_desktop", "state" => "running" }]
    @next_pid = 5
    @ws_frames = []
    @hits = []
    @thread = Thread.new { loop { Thread.new(@server.accept) { |c| serve(c) } } rescue nil }
  end

  def addr = "127.0.0.1:#{@port}"

  def stop
    @thread.kill
    @server.close
  end

  private

  def serve(c)
    method, target, = c.gets.to_s.split
    headers = {}
    while (h = c.gets.to_s) && !h.strip.empty?
      k, v = h.split(":", 2)
      headers[k.strip.downcase] = v.to_s.strip
    end
    body = headers["content-length"] ? c.read(headers["content-length"].to_i) : nil
    path, query = target.to_s.split("?", 2)
    q = URI.decode_www_form(query.to_s).to_h
    tok = headers["x-fmrb-token"] || q["token"]
    @hits << [method, path, q["path"]]
    return websocket(c) if path == "/ws" && authorized?(tok)
    return video(c) if path == "/ws_video" && authorized?(tok)
    status, out = route(method, path, q, body, tok)
    if path == "/stream" && status == 200
      c.write("HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace;boundary=f\r\n\r\n" \
              "--f\r\nContent-Type: image/jpeg\r\n\r\n".b + JPEG + "\r\n".b)
      return
    end
    c.write("HTTP/1.1 #{status} X\r\nContent-Type: application/json\r\nContent-Length: #{out.bytesize}\r\n" \
            "Connection: close\r\n\r\n#{out}")
  rescue StandardError
    nil
  ensure
    c.close rescue nil
  end

  # /ws_video: a picture before the first key frame, then three with the
  # 14-byte header (432 encoded, 426x240 to show), the last over 64 KB.
  def video(c)
    c.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n\r\n")
    [[0, 900, 10], [1, 1000, 10], [0, 1066, 300], [0, 1200, 70_000]].each do |flags, ms, size|
      m = [1, flags, 432, ms, 426, 240, 240].pack("CCvVvvv") + "\0\0\0\1".b + "x".b * size
      len = m.bytesize
      c.write([0x82].pack("C") + (len < 126 ? [len].pack("C") : len < 65_536 ? [126, len].pack("Cn") : [127, len].pack("CQ>")) + m)
    end
    c.write([0x88, 0].pack("C2"))
  end

  def authorized?(tok) = @guard.nil? || (@guard == :open && tok == TOKEN)

  def route(method, path, q, body, tok)
    g = @guard.nil? ? "free" : @guard.to_s
    case [method, path]
    when %w[GET /status]
      return [200, %({"ip":"127.0.0.1","mode":"mjpeg","streaming":false,"fps":0.0,"kbps":0,) +
                   %("board":"naryav4","host":"fmruby-c0ffee","guard":"#{g}"})]
    when %w[POST /pair]
      return [200, '{"ok":true,"guard":"free","token":""}'] if @guard.nil?
      return [403, '{"ok":false,"guard":"closed","err":"remote control is off on this board"}'] if @guard == :closed
      return q["code"] == "042137" ? [200, %({"ok":true,"guard":"open","token":"#{TOKEN}"})] :
                                     [403, '{"ok":false,"guard":"wrong","err":"that is not the number"}']
    end
    unless authorized?(tok)
      return [401, %({"ok":false,"guard":"#{@guard == :closed ? 'closed' : 'no_token'}","err":"this PC is not paired"})]
    end
    p = q["path"]
    case [method, path]
    when %w[GET /auth] then [200, '{"ok":true}']
    when %w[GET /stream] then [200, ""]
    when %w[GET /fs/list]
      return [404, '{"ok":false,"err":"no such directory"}'] unless @dirs.include?(p)
      entries = (@files.keys + @dirs).select { |f| f != p && File.dirname(f) == p }.uniq.map do |f|
        { name: File.basename(f), size: @files[f]&.bytesize || 0, dir: @dirs.include?(f) }
      end
      [200, JSON.generate(ok: true, entries: entries)]
    when %w[GET /fs/get] then @files[p] ? [200, @files[p]] : [404, '{"ok":false,"err":"no such file"}']
    when %w[GET /fs/md5]
      return [404, "not found"] unless @md5
      @files[p] ? [200, JSON.generate(ok: true, md5: Digest::MD5.hexdigest(@files[p]), size: @files[p].bytesize)] :
                  [404, '{"ok":false,"err":"no such file"}']
    when %w[GET /fs/df] then [200, JSON.generate(ok: true, total: 8 << 20, free: @free)]
    when %w[PUT /fs/put]
      return [500, '{"ok":false,"err":"cannot create file (directory missing?)"}'] unless @dirs.include?(File.dirname(p))
      @files[p] = body.to_s.b
      [200, '{"ok":true}']
    when %w[POST /fs/mkdir]
      return [200, '{"ok":true,"existed":true}'] if @dirs.include?(p)
      return [500, '{"ok":false,"err":"mkdir failed (parent missing?)"}'] unless @dirs.include?(File.dirname(p))
      @dirs << p
      [200, '{"ok":true}']
    when %w[DELETE /fs/del]
      if @dirs.include?(p)
        return [409, '{"ok":false,"err":"directory not empty"}'] if (@files.keys + @dirs).any? { |f| File.dirname(f) == p && f != p }
        @dirs.delete(p)
      else
        return [404, '{"ok":false,"err":"no such file"}'] unless @files.delete(p)
      end
      [200, '{"ok":true}']
    when %w[GET /app/list] then [200, JSON.generate(apps: @apps)]
    when %w[GET /sys/info]
      return [404, "Nothing matches the given URI"] unless @sys_info
      doc = @sys_info.dup
      doc.delete("storage") unless q["fs"] == "1"
      [200, JSON.generate(doc)]
    when %w[POST /app/launch]
      return [200, '{"ok":false,"err":-1}'] unless @files[p]
      id = File.basename(p, ".app.rb")
      toml = @files[p.sub(/\.app\.rb\z/, ".app.toml")].to_s
      name = toml[/app_screen_name\s*=\s*"([^"]*)"/, 1] || id
      @apps << { "pid" => @next_pid, "name" => name, "state" => "running" }
      @next_pid += 1
      [200, %({"ok":true,"pid":#{@next_pid - 1}})]
    when %w[POST /app/kill]
      pid = q["pid"].to_i
      return [200, '{"ok":false,"err":"system"}'] if pid <= 2
      @apps.reject! { |a| a["pid"] == pid }
      [200, '{"ok":true}']
    when %w[POST /app/rescan] then [200, '{"ok":true}']
    else [404, "not found"]
    end
  end

  def websocket(c)
    c.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n")
    loop do
      head = c.read(2) or break
      break if head.bytesize < 2
      len = head.getbyte(1) & 0x7F
      mask = c.read(4).bytes
      data = c.read(len).bytes.each_with_index.map { |b, i| b ^ mask[i % 4] }.pack("C*")
      @ws_frames << data
    end
  end
end

class DeviceToolsTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def setup
    FileUtils.rm_rf(FmrbDev::DeviceStore.dir)
    @board = FakeBoard.new
    @rt = FmrbDev::Runtime.new
    @dev = FmrbDev::Devices.new(@rt)
  end

  def teardown
    @board.stop
  end

  def add(**kw) = @dev.add(name: "board", ip: @board.addr, **kw)

  def test_add_a_development_build_reads_its_layout_and_keeps_no_token
    r = add
    assert_equal "development", r[:build]
    assert_equal "jp", r[:keyboard]
    assert_equal "fmruby-c0ffee", r[:host]
    refute File.exist?(FmrbDev::DeviceStore.tokens_path)
    assert_equal 0o600, File.stat(FmrbDev::DeviceStore.devices_path).mode & 0o777
    assert_equal 0o700, File.stat(FmrbDev::DeviceStore.dir).mode & 0o777
    assert_equal [["board", true]], @dev.list.map { |d| [d[:name], d[:default]] }
  end

  def test_release_build_pairs_and_the_token_is_kept_in_the_shared_file
    @board.guard = :open
    r = add
    assert_match(/needs pairing/, r[:access])
    e = assert_raises(FmrbDev::Error) { @dev.ps }
    assert_match(/401.*Pair a PC.*pair_code/, e.message)
    assert_raises(FmrbDev::Error) { add(pair_code: "111111") }
    r = add(pair_code: "042137")
    assert_equal "paired", r[:access]
    tokens = JSON.parse(File.read(FmrbDev::DeviceStore.tokens_path))
    assert_equal FakeBoard::TOKEN, tokens.dig("boards", "fmruby-c0ffee", "token") # fmrb_rd_token.rb's format
    assert_equal 0o600, File.stat(FmrbDev::DeviceStore.tokens_path).mode & 0o777
    assert_equal "stored", @dev.list.first[:token]
    assert_equal %w[fmrb_kernel system_desktop], @dev.ps[:apps].map { |a| a["name"] }
  end

  def test_closed_release_build_says_to_turn_it_on
    @board.guard = :closed
    add
    e = assert_raises(FmrbDev::Error) { @dev.ps }
    assert_match(/Remote control: ON/, e.message)
  end

  def test_push_sends_what_differs_and_checks_it
    add
    r = @dev.push("hello_store")
    assert_equal %w[hello_store.app.toml hello_store.app.rb], r[:sent].map { |s| s.split.first }
    assert_equal "md5", r[:checked]
    src = File.binread(File.join(ROOT, "apps/hello_store/hello_store.app.rb"))
    assert_equal src, @board.files["/app/usr/hello_store/hello_store.app.rb"]
    refute @board.files.key?("/app/usr/hello_store/hello_store.png") # the store does not install the picture
    r = @dev.push("hello_store")
    assert_empty r[:sent]
    assert_equal 2, r[:unchanged].size
    @board.files["/app/usr/hello_store/hello_store.app.rb"] = "changed".b
    @board.files["/app/usr/hello_store/notes.txt"] = "the user's".b
    r = @dev.push("hello_store")
    assert_equal ["hello_store.app.rb"], r[:sent].map { |s| s.split.first }
    assert_equal ["notes.txt"], r[:not_in_app]
  end

  def test_push_leaves_its_mark_and_updates_its_own_copy_without_overwrite
    add
    @dev.push("hello_store")
    mark = "/app/usr/hello_store/#{FmrbDev::Devices::PUSH_MARK}"
    assert_match(/device_push/, @board.files[mark])
    @board.files["/app/usr/hello_store/hello_store.app.rb"] = "changed".b
    r = @dev.push("hello_store")
    assert_equal ["hello_store.app.rb"], r[:sent].map { |s| s.split.first }
    refute r.key?(:not_in_app) # the mark is not reported as the user's
    refute r.key?(:replaced)
  end

  def test_push_refuses_an_app_the_store_installed_unless_overwrite
    add
    store = { "hello_store.app.toml" => "app_id = \"hello_store\"\napp_version = \"1.0\"\n",
              "hello_store.app.rb" => "# the store's copy\n" }
    @board.dirs.push("/app/usr", "/app/usr/hello_store")
    store.each { |n, d| @board.files["/app/usr/hello_store/#{n}"] = d.b }
    e = assert_raises(FmrbDev::Error) { @dev.push("hello_store") }
    assert_match(/installed by the App Store.*nothing was sent.*overwrite: true/m, e.message)
    store.each { |n, d| assert_equal d, @board.files["/app/usr/hello_store/#{n}"] }
    refute @board.files.key?("/app/usr/hello_store/#{FmrbDev::Devices::PUSH_MARK}")
    refute @board.hits.any? { |m, _p, _q| m == "PUT" }
    r = @dev.push("hello_store", overwrite: true)
    assert_equal 2, r[:sent].size
    assert r[:replaced]
    src = File.binread(File.join(ROOT, "apps/hello_store/hello_store.app.rb"))
    assert_equal src, @board.files["/app/usr/hello_store/hello_store.app.rb"]
    assert @board.files.key?("/app/usr/hello_store/#{FmrbDev::Devices::PUSH_MARK}")
    assert_empty @dev.push("hello_store")[:sent] # now its own: no flag needed
  end

  def test_remove_refuses_an_app_the_store_installed_unless_force
    add
    store = { "hello_store.app.toml" => "app_id = \"hello_store\"\n", "hello_store.app.rb" => "# store\n" }
    @board.dirs.push("/app/usr", "/app/usr/hello_store")
    store.each { |n, d| @board.files["/app/usr/hello_store/#{n}"] = d.b }
    @board.apps << { "pid" => 9, "name" => "hello_store", "state" => "running" }
    e = assert_raises(FmrbDev::Error) { @dev.remove_app("hello_store") }
    assert_match(/installed by the App Store.*nothing was deleted.*force: true/m, e.message)
    store.each_key { |n| assert @board.files.key?("/app/usr/hello_store/#{n}") }
    assert(@board.apps.any? { |a| a["pid"] == 9 }) # not stopped either
    r = @dev.remove_app("hello_store", force: true)
    assert r[:removed]
    refute @board.dirs.include?("/app/usr/hello_store")
  end

  def test_push_and_remove_an_app_with_files_in_directories
    add
    app = File.join(Dir.mktmpdir("fmrb-device-test-app"), "hello_store")
    FileUtils.cp_r(File.join(ROOT, "apps/hello_store"), app)
    FileUtils.mkdir_p(File.join(app, "assets/maps"))
    File.write(File.join(app, "assets/a.txt"), "a")
    File.write(File.join(app, "assets/maps/b.txt"), "bb")
    toml = File.join(app, "hello_store.app.toml")
    File.write(toml, File.read(toml) + %(\napp_files = ["assets/"]\napp_min_os = "3.4.0"\n))
    r = @dev.push(app)
    assert_equal %w[hello_store.app.toml hello_store.app.rb assets/a.txt assets/maps/b.txt],
                 r[:sent].map { |s| s.split.first }
    assert @board.dirs.include?("/app/usr/hello_store/assets/maps")
    assert_equal "bb", @board.files["/app/usr/hello_store/assets/maps/b.txt"]
    assert_empty @dev.push(app)[:sent]
    @board.files["/app/usr/hello_store/assets/maps/b.txt"] = "changed".b
    assert_equal ["assets/maps/b.txt"], @dev.push(app)[:sent].map { |s| s.split.first }
    @board.files["/app/usr/hello_store/assets/notes.txt"] = "the user's".b
    e = assert_raises(FmrbDev::Error) { @dev.remove_app(app) }
    assert_match(%r{assets/notes\.txt.*nothing was deleted}, e.message)
    @board.files.delete("/app/usr/hello_store/assets/notes.txt")
    r = @dev.remove_app(app)
    assert r[:removed]
    assert_empty @board.files.keys.grep(%r{/app/usr/hello_store})
    assert_empty @board.dirs.grep(%r{/app/usr/hello_store})
  end

  def test_push_with_overwrite_marks_even_when_nothing_differs
    add
    @dev.push("hello_store")
    @board.files.delete("/app/usr/hello_store/#{FmrbDev::Devices::PUSH_MARK}")
    assert_raises(FmrbDev::Error) { @dev.push("hello_store") }
    r = @dev.push("hello_store", overwrite: true)
    assert_empty r[:sent]
    assert @board.files.key?("/app/usr/hello_store/#{FmrbDev::Devices::PUSH_MARK}")
    @dev.push("hello_store")
  end

  def test_push_without_md5_compares_sizes
    @board.md5 = false
    add
    assert_equal "size", @dev.push("hello_store")[:checked]
  end

  def test_push_refuses_when_the_board_is_full
    add
    @board.free = 10_000
    e = assert_raises(FmrbDev::Error) { @dev.push("hello_store") }
    assert_match(/not enough room.*nothing was sent/, e.message)
    refute @board.dirs.include?("/app/usr/hello_store")
  end

  def test_launch_restarts_a_running_copy_and_kill_and_remove
    add
    e = assert_raises(FmrbDev::Error) { @dev.launch("hello_store") }
    assert_match(/device_push/, e.message)
    @dev.push("hello_store")
    first = @dev.launch("hello_store")
    second = @dev.launch("hello_store")
    assert_equal [first[:pid]], second[:stopped_before]
    assert_equal [second[:pid]], @dev.kill(app: "hello_store")[:stopped]
    @dev.launch("hello_store")
    @board.files["/app/usr/hello_store/save.dat"] = "the user's".b
    e = assert_raises(FmrbDev::Error) { @dev.remove_app("hello_store") }
    assert_match(/save\.dat.*nothing was deleted/, e.message)
    assert @board.files.key?("/app/usr/hello_store/hello_store.app.rb")
    @board.files.delete("/app/usr/hello_store/save.dat")
    r = @dev.remove_app("hello_store")
    assert r[:removed]
    refute @board.dirs.include?("/app/usr/hello_store")
    assert_empty @board.files.keys.grep(%r{/app/usr/hello_store})
    assert_equal 2, @dev.ps[:apps].size
    refute @dev.remove_app("hello_store")[:removed]
  end

  def test_ps_from_an_older_firmware_leaves_the_numbers_empty
    add
    r = @dev.ps
    assert_equal 2, r[:apps].size
    head, kernel, = r[:table].lines.map(&:rstrip)
    assert_equal %w[pid name state engine used/peak/total(KB) stack_free], head.split
    assert_equal %w[0 fmrb_kernel running], kernel.split
  end

  def test_ps_from_a_newer_firmware_shows_the_pool_and_the_stack
    add
    @board.apps << { "pid" => 5, "name" => "My Game", "state" => "RUNNING", "engine" => "mruby",
                     "mem_total" => 1_048_576, "mem_used" => 307_200, "mem_peak" => 409_600,
                     "mem_largest" => 600_000, "mem_frag" => 3, "stack_free" => 5320,
                     "exc_hw" => 0, "catch_hw" => 0, "extra_canvases" => 0 }
    row = @dev.ps[:table].lines.last
    assert_match(/\A5\s+My Game\s+RUNNING\s+mruby\s+300\/400\/1024\s+5320\z/, row.rstrip)
  end

  def test_info_from_an_older_firmware_is_nil_and_says_so
    add
    r = @dev.info
    assert_nil r[:info]
    assert_match(%r{does not answer /sys/info}, r[:table])
  end

  def test_info_from_a_newer_firmware
    add
    @board.sys_info = {
      "ok" => true, "os" => "9.9.9", "build" => "v9.9.9", "link" => 9, "board" => "naryav4",
      "chip" => "esp32p4", "uptime_ms" => 3_723_000,
      "internal" => { "free" => 204_800, "min_free" => 153_600, "largest" => 102_400, "total" => 512_000 },
      "psram" => { "free" => 20 << 20, "min_free" => 18 << 20, "largest" => 8 << 20, "total" => 32 << 20 },
      "apps" => { "running" => 1, "max" => 5 },
      "gfx" => { "canvases" => [3, 10], "images" => [0, 8], "sprite_images" => [2, 64], "sprite_instances" => [25, 320] },
      "wifi" => { "rssi" => -52 },
      "storage" => { "total" => 8 << 20, "free" => 2 << 20 }, "fs_took_us" => 900, "took_us" => 1200
    }
    r = @dev.info
    assert_equal "naryav4", r[:info]["board"]
    t = r[:table]
    assert_match(/up 1h02m03s/, t)
    assert_match(/internal free 200 KB of 500 KB, lowest free 150 KB, largest block 100 KB/, t)
    assert_match(/apps\s+1 running of 5/, t)
    assert_match(/storage\s+free 2048 KB of 8192 KB/, t)
    assert_match(%r{canvases 3/10, images 0/8, sprite_images 2/64, sprite_instances 25/320}, t)
    assert_match(/rssi -52 dBm/, t)
    refute @dev.info(fs: false)[:info].key?("storage")
    assert_equal ["GET", "/sys/info", nil], @board.hits.last
  end

  def test_screenshot_is_one_jpeg_of_the_stream
    add
    r = @dev.screenshot
    assert_equal FakeBoard::JPEG, r[:jpeg]
    assert_equal "426x240", r[:size]
  end

  def test_record_takes_the_h264_pictures_from_the_first_key_frame
    @board.guard = :open
    add(pair_code: "042137")
    t = FmrbDev::Recorder.new(@dev.send(:link, nil)[1]).take(5)
    assert_equal [1.0, 1.066, 1.2], t.times
    assert_equal [14, 304, 70_004], t.pictures.map(&:bytesize)
    assert(t.pictures.all? { |p| p.start_with?("\0\0\0\1".b) })
    assert_equal [[426, 240]] * 3, t.sizes
    a = [640, 360]
    b = [426, 240]
    assert_equal [[0, 2, a], [2, 3, b], [5, 1, a]], FmrbDev::Recorder.runs([a, a, b, b, b, a])
    assert_equal "the board closed the stream", t.note
    assert_equal "file '0.png'\nduration 0.0660\nfile '1.png'\nduration 0.1340\nfile '2.png'\nduration 0.0660\n",
                 FmrbDev::Recorder.concat_list(t.times, "png")
  end

  def test_record_with_too_few_pictures_is_an_error
    add
    e = assert_raises(FmrbDev::Error) { FmrbDev::Recorder.new(@dev.send(:link, nil)[1]).take(5, mode: :mjpeg) }
    assert_match(/closed the stream/, e.message)
  end

  def test_input_messages
    add(keyboard: "us")
    r = @dev.input(["click", "10", "20", "key", "ctrl+s", "text", "A:", "wheel", "-2"])
    sleep 0.3
    f = @board.ws_frames
    assert_equal r[:events], f.size
    assert_equal [0x01, 10, 20], f[0].unpack("Cs<s<")
    assert_equal [0x02, 10, 20, 1, 1], f[1].unpack("Cs<s<C2")
    assert_equal [0x03, 1, 0x16, 0x04], f[3].unpack("C4")            # ctrl+s
    assert_equal [0x03, 1, 0x04, 0x01], f[5].unpack("C4")            # A = shift+a
    assert_equal [0x03, 1, 0x33, 0x01], f[7].unpack("C4")            # : = shift+; on us
    assert_equal [0x06, 10, 20, -2], f[9].unpack("Cs<s<c")
    assert_raises(FmrbDev::Error) { @dev.input(%w[ime x]) }
  end

  def test_a_board_at_the_address_that_is_another_board_is_refused
    add
    doc = FmrbDev::DeviceStore.devices
    doc["devices"]["board"]["host"] = "fmruby-123456"
    FmrbDev::DeviceStore.save_devices(doc)
    e = assert_raises(FmrbDev::Error) { @dev.ps }
    assert_match(/another board/, e.message)
  end
end
