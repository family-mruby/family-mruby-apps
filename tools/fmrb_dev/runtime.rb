# frozen_string_literal: true

# The released Family mruby, run in a docker container, for the app tools
# (tools/fmrb_dev.rb on the command line, tools/mcp_server.rb for Claude
# Code). Standard library only.
#
# What runs where:
#
#   image      fmrb-apps-runtime:<version>-<arch>, built on this PC from
#              runtime/Dockerfile and the release .deb (downloaded from
#              GitHub, checked against runtime/release.env). No firmware is
#              built.
#   container  fmrb-apps-runtime (FMRB_APPS_CONTAINER), as the PC's user,
#              headless. Two folders of this checkout are mounted into it:
#                .work/run   its control and inject sockets (screen, input)
#                .work/user  its /home, /etc and /app/usr
#              Its debug server (app start / list / stop) is published on
#              127.0.0.1 only, port 15565 (FMRB_APPS_PORT).
#
# Settings come from the environment, then .env at the top of the checkout
# (not in git), then runtime/release.env.

require "digest"
require "fileutils"
require "json"
require "net/http"
require "open3"
require "rbconfig"
require "socket"
require "time"
require "uri"

# The manifests and scripts are UTF-8 whatever the locale says: a bare
# container or a cron job runs with LANG unset, where Ruby reads files as
# US-ASCII and the first Japanese name breaks a regexp.
Encoding.default_external = Encoding::UTF_8

require_relative "msgpack"
require_relative "input"
require_relative "sig"

module FmrbDev
  ROOT = File.expand_path("../..", __dir__)

  class Error < StandardError; end

  class Config
    DEFAULTS = {
      "FMRB_APPS_PORT" => "15565",
      "FMRB_APPS_CONTAINER" => "fmrb-apps-runtime",
      "FMRB_KEYBOARD" => "us",
      "FMRB_LANGUAGE" => "en",
    }.freeze

    attr_reader :root

    def initialize(root = ROOT)
      @root = root
      @release = read_env(File.join(root, "runtime", "release.env"))
      @local = read_env(File.join(root, ".env"))
    end

    def [](key)
      v = ENV[key]
      return v unless v.nil? || v.empty?
      @local[key] || @release[key] || DEFAULTS[key]
    end

    def version = self["FMRB_VERSION"] || raise(Error, "runtime/release.env has no FMRB_VERSION")

    def arch
      a = self["FMRB_ARCH"]
      return a if a
      case RbConfig::CONFIG["host_cpu"]
      when /x86_64|amd64/ then "amd64"
      when /aarch64|arm64/ then "arm64"
      else raise Error, "no release .deb for #{RbConfig::CONFIG['host_cpu']} (amd64 and arm64 only)"
      end
    end

    def sha256 = self["FMRB_SHA256_#{arch.upcase}"] || raise(Error, "runtime/release.env has no checksum for #{arch}")
    def port = Integer(self["FMRB_APPS_PORT"])
    def container = self["FMRB_APPS_CONTAINER"]
    # A .deb of your own instead of the release's (FMRB_DEB in .env, a path
    # relative to the checkout or absolute): a Family mruby built from
    # source with `rake native:deb` in fmruby-core, to try what is not
    # released yet. Not checked against release.env; the image is tagged
    # with the start of its checksum, so a new .deb makes a new image.
    def local_deb
      p = self["FMRB_DEB"]
      p && File.expand_path(p, root)
    end

    def tag_version
      d = local_deb
      return version unless d
      raise Error, "FMRB_DEB: #{d} is not there" unless File.file?(d)
      @local_tag ||= {}
      @local_tag[d] ||= "local-#{Digest::SHA256.file(d).hexdigest[0, 12]}"
    end

    def image = "fmrb-apps-runtime:#{tag_version}-#{arch}"
    def work = File.expand_path(self["FMRB_APPS_WORK"] || File.join(root, ".work"), root)
    def deb_name = "family-mruby_#{tag_version}_#{arch}.deb"
    def deb_url = "https://github.com/family-mruby/family-mruby/releases/download/#{version}/#{deb_name}"

    private

    def read_env(path)
      return {} unless File.exist?(path)
      File.readlines(path, chomp: true).each_with_object({}) do |line, h|
        next if line.strip.empty? || line.lstrip.start_with?("#")
        k, v = line.split("=", 2)
        next unless v
        h[k.strip.sub(/\Aexport\s+/, "")] = v.strip.delete_prefix('"').delete_suffix('"')
      end
    end
  end

  # The debug server's protocol: frames of a u32 length and a msgpack body;
  # a request is [0, seq, cmd, payload], its answer [1, seq, err, payload].
  class DebugLink
    def initialize(port, timeout: 5)
      @port = port
      @timeout = timeout
      @seq = 0
      @buf = +"".b
      @sock = Socket.tcp("127.0.0.1", port, connect_timeout: timeout)
      request("version")
    rescue Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::ETIMEDOUT, SocketError, IOError => e
      @sock&.close
      raise Error, "no debug server on 127.0.0.1:#{port} (#{e.class.name.split('::').last}); is the runtime up?"
    end

    def self.open(port, **kw)
      link = new(port, **kw)
      yield link
    ensure
      link&.close
    end

    def close = @sock.close

    def request(cmd, payload = nil, timeout: @timeout)
      @seq = (@seq + 1) & 0xFFFF
      body = Msgpack.pack([0, @seq, cmd, payload])
      @sock.write([body.bytesize].pack("N") + body)
      deadline = Time.now + timeout
      loop do
        msg = read_frame(deadline) or raise Error, "#{cmd}: no answer from the debug server in #{timeout}s"
        next unless msg.is_a?(Array) && msg[0] == 1 && msg[1] == @seq
        raise Error, "#{cmd}: the debug server answered error #{msg[2]}" unless msg[2].zero?
        return msg[3]
      end
    end

    private

    def read_frame(deadline)
      loop do
        if @buf.bytesize >= 4
          n = @buf.unpack1("N")
          if @buf.bytesize >= 4 + n
            body = @buf.byteslice(4, n)
            @buf = @buf.byteslice(4 + n..)
            return Msgpack.unpack(body)
          end
        end
        left = deadline - Time.now
        return nil if left <= 0
        next unless IO.select([@sock], nil, nil, left)
        chunk = @sock.read_nonblock(65_536, exception: false)
        raise Error, "the debug server closed the connection" if chunk.nil?
        @buf << chunk.b unless chunk == :wait_readable
      end
    end
  end

  class Runtime
    BOOT_MARK = "Boot complete"
    # The screens the native program can be started at (--set
    # screen.form=WxH): Retro's, Modern's (the default) and P4-Nano's.
    # On 640x360 a fullscreen app without fullscreen_hires /
    # fullscreen_any_size runs at 426x240, as on a P4-Nano.
    SCREENS = %w[320x240 426x240 640x360].freeze
    DEFAULT_SCREEN = "426x240"
    # The first release whose native program takes the other two sizes.
    SCREEN_SINCE = "3.3.0"
    # The container's label that says which screen it was started at.
    SCREEN_LABEL = "fmrb.screen"
    # The kernel, the host and the desktop: stopping one of them leaves a
    # machine that takes no input.
    SYSTEM_PIDS = [0, 1, 2].freeze
    SYSTEM_NAMES = %w[fmrb_kernel system_desktop].freeze
    # Lines of the log that are worth showing after an app starts.
    TROUBLE = /error|exception|Error|undefined|NoMethod|abort|backtrace|failed|refused|panic|\(\w+Error\)/

    attr_reader :config

    def initialize(config = Config.new)
      @config = config
    end

    # The screen asked for, checked: nil stays nil (keep what runs, else the
    # default); anything else must be one of SCREENS, and a size other than
    # the default needs a release from SCREEN_SINCE on.
    def self.check_screen(screen, version)
      return nil if screen.nil? || screen.to_s.strip.empty?
      s = screen.to_s.strip.downcase.tr("*", "x")
      unless SCREENS.include?(s)
        raise Error, "screen #{screen.inspect}: one of #{SCREENS.join(', ')} (default #{DEFAULT_SCREEN})"
      end
      if s != DEFAULT_SCREEN && Gem::Version.new(version) < Gem::Version.new(SCREEN_SINCE)
        raise Error, "screen #{s} needs Family mruby #{SCREEN_SINCE} or later; runtime/release.env is " \
                     "#{version}, whose runtime shows #{DEFAULT_SCREEN} only"
      end
      s
    rescue ArgumentError
      raise Error, "runtime/release.env: FMRB_VERSION #{version.inspect} is not a version"
    end

    # The screen the running container was started at (one started before
    # the label existed is the default).
    def running_screen
      out, ok = docker("container", "inspect", "--format",
                       "{{index .Config.Labels \"#{SCREEN_LABEL}\"}}", config.container)
      v = ok ? out.strip : ""
      SCREENS.include?(v) ? v : DEFAULT_SCREEN
    end

    def run_dir = File.join(config.work, "run")
    def user_dir = File.join(config.work, "user")
    def deb_dir = File.join(config.work, "deb")
    def deb_path = File.join(deb_dir, config.deb_name)

    # --- docker ---------------------------------------------------------------

    def docker(*args)
      out, status = Open3.capture2e("docker", *args)
      [out, status.success?]
    rescue Errno::ENOENT
      raise Error, "docker is not installed (or not on PATH); see README.md, Requirements"
    end

    def check_docker
      out, ok = docker("version", "--format", "{{.Server.Version}}")
      raise Error, "docker does not answer: #{out.strip}" unless ok
      out.strip
    end

    def image_present?
      _, ok = docker("image", "inspect", "--format", "{{.Id}}", config.image)
      ok
    end

    # "running", "exited", ... or nil when there is no such container.
    def container_state
      out, ok = docker("container", "inspect", "--format", "{{.State.Status}}", config.container)
      ok ? out.strip : nil
    end

    def running? = container_state == "running"

    # --- preparing --------------------------------------------------------------

    # The release .deb in .work/deb, downloaded when missing, always checked.
    def fetch_deb(log = nil)
      if (own = config.local_deb)
        config.tag_version  # raises when the file is missing
        log&.call("using #{own} (FMRB_DEB), not the release's .deb")
        return own
      end
      FileUtils.mkdir_p(deb_dir)
      if File.exist?(deb_path)
        return deb_path if Digest::SHA256.file(deb_path).hexdigest == config.sha256
        log&.call("#{deb_path}: checksum differs from runtime/release.env; downloading it again")
        File.unlink(deb_path)
      end
      log&.call("downloading #{config.deb_url}")
      part = "#{deb_path}.part"
      download(config.deb_url, part)
      got = Digest::SHA256.file(part).hexdigest
      unless got == config.sha256
        File.unlink(part)
        raise Error, "#{config.deb_name}: sha256 #{got}, runtime/release.env says #{config.sha256}"
      end
      File.rename(part, deb_path)
      deb_path
    end

    def download(url, out, redirects = 5)
      uri = URI(url)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 20, read_timeout: 120) do |http|
        http.request(Net::HTTP::Get.new(uri)) do |res|
          case res
          when Net::HTTPRedirection
            raise Error, "#{url}: too many redirects" if redirects.zero?
            return download(URI.join(url, res["location"]).to_s, out, redirects - 1)
          when Net::HTTPSuccess
            File.open(out, "wb") { |f| res.read_body { |chunk| f.write(chunk) } }
          else
            raise Error, "#{url}: HTTP #{res.code}"
          end
        end
      end
    rescue SocketError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, Errno::ECONNREFUSED => e
      raise Error, "could not download #{url}: #{e.message}"
    end

    # The image, built when missing (or when rebuild). Returns what was done.
    def build_image(rebuild: false, log: nil)
      return "present" if !rebuild && image_present?
      deb = fetch_deb(log)
      ctx = File.join(config.work, "build")
      FileUtils.rm_rf(ctx)
      FileUtils.mkdir_p(ctx)
      FileUtils.cp(File.join(config.root, "runtime", "Dockerfile"), ctx)
      FileUtils.cp(File.join(config.root, "runtime", "entrypoint.sh"), ctx)
      FileUtils.cp(deb, File.join(ctx, config.deb_name))
      log&.call("building #{config.image}")
      out, ok = docker("build", "--platform", "linux/#{config.arch}", "-t", config.image,
                       "--build-arg", "FMRB_VERSION=#{config.tag_version}",
                       "--build-arg", "FMRB_ARCH=#{config.arch}", ctx)
      FileUtils.rm_rf(ctx)
      raise Error, "docker build failed:\n#{out.lines.last(30).join}" unless ok
      "built"
    end

    # --- up and down --------------------------------------------------------------

    # Starts the container (building the image first if needed) and waits for
    # the desktop and the debug server. A container already running is
    # reused as it is, unless a different screen is asked for: then it is
    # restarted at that size. With no screen a running one keeps its own
    # (also through rebuild) and a new one gets the default.
    def up(timeout: 90, rebuild: false, screen: nil, log: nil)
      screen = self.class.check_screen(screen, config.version)
      check_docker
      t0 = Time.now
      restarted = nil
      current = nil
      if running?
        check_ours
        current = running_screen
      end
      if current && !rebuild
        if screen.nil? || screen == current
          wait_ready(Time.now + timeout)
          return { reused: true, image: config.image, screen: current, seconds: (Time.now - t0).round(1),
                   sig: ensure_sig(log) }
        end
        restarted = "the runtime was up at #{current}; restarted it at #{screen}"
        log&.call(restarted)
      end
      screen ||= current || DEFAULT_SCREEN
      down if container_state
      built = build_image(rebuild: rebuild, log: log)
      t_built = Time.now
      FileUtils.mkdir_p([run_dir, user_dir])
      Dir.glob(File.join(run_dir, "*")).each { |f| FileUtils.rm_f(f) }
      args = ["run", "-d", "--init", "--name", config.container,
              "--user", "#{Process.uid}:#{Process.gid}",
              "-p", "127.0.0.1:#{config.port}:5566",
              "-e", "FMRB_KEYBOARD=#{config['FMRB_KEYBOARD']}",
              "-e", "FMRB_LANGUAGE=#{config['FMRB_LANGUAGE']}",
              "-v", "#{run_dir}:/run/fm", "-v", "#{user_dir}:/data",
              "--label", "#{SCREEN_LABEL}=#{screen}",
              config.image]
      # The default is not passed, so a release before SCREEN_SINCE starts
      # as it always did.
      args += ["--set", "screen.form=#{screen}"] unless screen == DEFAULT_SCREEN
      out, ok = docker(*args)
      raise Error, "docker run failed: #{out.strip}" unless ok
      wait_ready(Time.now + timeout)
      r = { reused: false, image: config.image, screen: screen, built: built,
            build_seconds: (t_built - t0).round(1), boot_seconds: (Time.now - t_built).round(1),
            sig: ensure_sig(log) }
      r[:restarted] = restarted if restarted
      r
    end

    # The release's API signatures in .work/sig, fetched when missing or of
    # another version. Not having them does not stop the runtime.
    def ensure_sig(log = nil)
      Sig.fetch(config, log: log)
      "#{rel(Sig.dir(config))} (#{Sig.version(config)})"
    rescue Error => e
      "not fetched (#{e.message}); `rake sig` tries again"
    end

    # A container of the same name started from another checkout mounts
    # that checkout's folders: reusing it would run this checkout's apps
    # nowhere it can see.
    def check_ours
      out, ok = docker("container", "inspect", "--format",
                       "{{range .Mounts}}{{.Source}}={{.Destination}};{{end}}", config.container)
      return unless ok
      mounted = out.strip.split(";").to_h { |m| m.split("=", 2).reverse }
      return if mounted["/run/fm"].nil? || File.expand_path(mounted["/run/fm"]) == File.expand_path(run_dir)
      raise Error, "the container #{config.container} is running from another checkout " \
                   "(#{File.dirname(mounted['/run/fm'], 2)}). Stop it there (runtime_down), or give this " \
                   "checkout its own FMRB_APPS_CONTAINER and FMRB_APPS_PORT in .env"
    end

    def wait_ready(deadline)
      loop do
        state = container_state
        if state != "running"
          raise Error, "the runtime container stopped (#{state || 'gone'}); its log:\n#{logs(tail: 40)}"
        end
        # the mark is far back in the log of a runtime up for long
        if [400, "all"].any? { |n| logs(tail: n).include?(BOOT_MARK) }
          begin
            DebugLink.open(config.port, timeout: 2) { |l| l.request("version") }
            return true
          rescue Error
            nil
          end
        end
        raise Error, "no \"#{BOOT_MARK}\" and debug server in time; the log:\n#{logs(tail: 40)}" if Time.now > deadline
        sleep 0.3
      end
    end

    def down
      state = container_state
      return { stopped: false, note: "no runtime container" } unless state
      check_ours
      if state == "running"
        begin
          ctl("quit", timeout: 3)
          20.times do
            break unless running?
            sleep 0.2
          end
        rescue StandardError
          nil
        end
      end
      docker("stop", "-t", "5", config.container) if running?
      docker("rm", "-f", config.container)
      { stopped: true, was: state }
    end

    def require_up
      raise Error, "the runtime is not running; runtime_up (or `ruby tools/fmrb_dev.rb up`) first" unless running?
      @checked ||= check_ours || true
    end

    def logs(tail: 200, since: nil)
      args = ["logs"]
      args += ["--since", since] if since
      args += ["--tail", tail.to_s] if tail
      out, = docker(*args, config.container)
      out
    end

    # --- screen -------------------------------------------------------------

    # One request on the control socket: [header line, rest of the bytes].
    def ctl(request, timeout: 10)
      path = File.join(run_dir, "ctl")
      raise Error, "no control socket in #{run_dir}; is the runtime up?" unless File.socket?(path)
      data = +"".b
      Dir.chdir(run_dir) do
        sock = UNIXSocket.new("ctl")
        sock.write("#{request}\n")
        deadline = Time.now + timeout
        loop do
          raise Error, "control socket: no answer in #{timeout}s" if Time.now > deadline
          next unless IO.select([sock], nil, nil, 0.5)
          chunk = sock.read_nonblock(65_536, exception: false)
          break if chunk.nil?
          data << chunk.b unless chunk == :wait_readable
        end
        sock.close
      end
      head, body = data.split("\n".b, 2)
      [head.to_s.force_encoding("UTF-8"), body.to_s.b]
    rescue Errno::ECONNREFUSED, Errno::ENOENT => e
      raise Error, "control socket: #{e.message}; is the runtime up?"
    end

    # The composited frame as PNG bytes and its size.
    def screenshot
      require_up
      head, body = ctl("shot")
      m = /\AOK (\d+) (\d+) (\d+)\z/.match(head) or raise Error, "shot: #{head}"
      n = m[1].to_i
      raise Error, "shot: short PNG (#{body.bytesize}/#{n} bytes)" if body.bytesize < n
      { png: body.byteslice(0, n), width: m[2].to_i, height: m[3].to_i }
    end

    # --- input --------------------------------------------------------------

    def input(words)
      require_up
      layout = keyboard_layout
      events = Input.parse(words, layout: layout)
      Input.send_events(File.join(run_dir, "inject"), events)
      { events: events.length, layout: layout }
    rescue Input::Error => e
      raise Error, e.message
    end

    # The layout the machine is set to: the user's /etc wins over the seed.
    def keyboard_layout
      conf = File.join(user_dir, "etc", "system_conf.toml")
      if File.exist?(conf)
        File.foreach(conf) do |line|
          m = /^\s*keyboard_layout\s*=\s*"([a-z]+)"/.match(line)
          return m[1] if m && %w[us jp].include?(m[1])
        end
      end
      config["FMRB_KEYBOARD"]
    end

    # --- apps ---------------------------------------------------------------

    def debug(&) = DebugLink.open(config.port, &)

    def ps
      require_up
      debug { |l| l.request("ps")["apps"] || [] }
    end

    def spawn(device_path)
      require_up
      r = debug { |l| l.request("spawn", { "path" => device_path }, timeout: 15) }
      r.is_a?(Hash) ? r["pid"] : r
    end

    def kill(pid)
      require_up
      pid = Integer(pid)
      name = ps.find { |a| a["pid"] == pid }&.fetch("name", nil)
      if SYSTEM_PIDS.include?(pid) || SYSTEM_NAMES.include?(name)
        raise Error, "pid #{pid}#{name ? " (#{name})" : ''} is part of the system, not an app; " \
                     "stopping it leaves a machine that takes no input (runtime_down stops everything)"
      end
      raise Error, "no app with pid #{pid} (see app_ps)" unless name
      debug { |l| l.request("kill", { "pid" => pid }, timeout: 10) }
      { pid: pid, name: name }
    end

    # The app directory a name or path means: an id under apps/, or a
    # directory (or an .app.rb in one) anywhere.
    def resolve_app(spec)
      raise Error, "which app? give an id under apps/ or a directory" if spec.to_s.strip.empty?
      spec = spec.to_s.strip
      candidates = [File.expand_path(spec, config.root), File.join(config.root, "apps", spec)]
      dir = candidates.find { |c| File.directory?(c) }
      dir ||= File.dirname(candidates[0]) if File.file?(candidates[0]) && spec.end_with?(".rb", ".toml")
      raise Error, "#{spec}: no such app directory (looked in #{candidates.map { |c| rel(c) }.join(', ')})" unless dir
      dir
    end

    # Copies an app directory to /app/usr/<id>/, where the store installs
    # apps on a device, and returns the script's device path.
    def install(dir)
      id = File.basename(dir)
      raise Error, "#{rel(dir)}: the directory name must be the app id ([a-z0-9_])" unless id.match?(/\A[a-z0-9_]{1,31}\z/)
      script = "#{id}.app.rb"
      unless File.exist?(File.join(dir, script))
        found = Dir.children(dir).grep(/\.app\.rb\z/)
        raise Error, "#{rel(dir)}: no #{script}#{found.empty? ? '' : " (found #{found.join(', ')}; name it after the directory)"}"
      end
      dest = File.join(user_dir, "app", "usr", id)
      FileUtils.rm_rf(dest)
      FileUtils.mkdir_p(dest)
      Dir.children(dir).each do |n|
        src = File.join(dir, n)
        FileUtils.cp_r(src, dest) unless File.symlink?(src)
      end
      "/app/usr/#{id}/#{script}"
    end

    # The app directories an app needs installed beside it (its app_requires,
    # and theirs), each before the apps that need it. An id is looked for
    # beside the app, then under apps/.
    def requires_of(dir, seen = [File.basename(dir)])
      require File.join(config.root, "tools", "manifest")
      ids = begin
        Array(Manifest.load(dir)["app_requires"])
      rescue Manifest::Error
        []
      end
      ids.flat_map do |id|
        next [] if seen.include?(id)

        seen << id
        dep = [File.join(File.dirname(dir), id), File.join(config.root, "apps", id)].find { |d| File.directory?(d) }
        raise Error, "#{rel(dir)} needs #{id} (app_requires), which is neither beside it nor under apps/" unless dep

        requires_of(dep, seen) + [dep]
      end
    end

    # install + spawn, then what the log said about it. What the app
    # requires is installed first, every time (a copy on this machine costs
    # nothing, and the engine being worked on is the one to run).
    def run_app(spec, settle_ms: 1500, replace: true)
      require_up
      dir = resolve_app(spec)
      id = File.basename(dir)
      deps = requires_of(dir)
      stopped = []
      if replace
        ps.each do |a|
          next unless app_names(dir).include?(a["name"].to_s)
          debug { |l| l.request("kill", { "pid" => a["pid"] }, timeout: 10) }
          stopped << a["pid"]
        end
        sleep 0.3 unless stopped.empty?
      end
      deps.each { |d| install(d) }
      device_path = install(dir)
      since = Time.now.utc.iso8601(3)
      pid = spawn(device_path)
      sleep(settle_ms / 1000.0)
      lines = logs(tail: nil, since: since).lines.map(&:chomp)
      alive = ps.any? { |a| a["pid"] == pid }
      r = { app: id, source: rel(dir), device_path: device_path, pid: pid, running: alive,
            stopped_before: stopped, log: app_lines(lines, app_names(dir)).last(40) }
      r[:installed_with] = deps.map { |d| File.basename(d) } unless deps.empty?
      r[:errors] = error_lines(lines)
      if r[:errors].any? { |l| l.include?("Compile error") }
        r[:syntax_check] = syntax_hint(File.join(dir, "#{id}.app.rb"))
      end
      r
    end

    # The names an app's lines carry in the log: its screen name, else its id.
    def app_names(dir)
      id = File.basename(dir)
      toml = File.join(dir, "#{id}.app.toml")
      names = [id]
      if File.exist?(toml)
        m = File.read(toml)[/^\s*app_screen_name\s*=\s*"([^"]*)"/, 1]
        names << m if m
      end
      names
    end

    # Errors and warnings, the backtrace lines that follow them, and the
    # app's own lines; the machine's routine chatter (display, debug server)
    # left out.
    def app_lines(lines, names)
      tags = names.flat_map { |n| ["[#{n}]", "[#{n} ", "App '#{n}'"] }
      lines.select do |l|
        l.match?(/\A[EW] \(/) || !l.match?(/\A[IDV] \(|\Anative: /) || tags.any? { |t| l.include?(t) }
      end
    end

    def error_lines(lines)
      out = []
      in_error = false
      lines.each do |l|
        if l.match?(/\AE \(/)
          in_error = true
          out << l
        elsif l.match?(/\A[IDVW] \(|\Anative: /)
          in_error = false
        elsif in_error || l.match?(TROUBLE)
          out << l
        end
      end
      out.last(30)
    end

    # The device's compiler says only "Compile error"; the PC's Ruby says
    # where. Its grammar is a superset of the device's, so a clean result
    # here does not prove the device will take it.
    def syntax_hint(file)
      out, status = Open3.capture2e(RbConfig.ruby, "-c", file)
      text = out.gsub(file, File.basename(file)).gsub(RbConfig.ruby, "ruby").strip
      status.success? ? "the PC's Ruby finds no syntax error (#{text}); look for something the device's mruby does not accept" : text
    rescue StandardError => e
      "could not run the PC's ruby -c: #{e.message}"
    end

    # rake validate's checks for one app (with its app_requires checked
    # against apps/).
    def validate(spec)
      dir = resolve_app(spec)
      require File.join(config.root, "tools", "validate")
      errors = Validate.run_app(config.root, dir)
      { app: File.basename(dir), source: rel(dir), ok: errors.empty?, problems: errors }
    end

    def rel(path)
      path.start_with?("#{config.root}/") ? path.delete_prefix("#{config.root}/") : path
    end
  end
end
