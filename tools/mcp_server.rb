#!/usr/bin/env ruby
# frozen_string_literal: true

# fmrb-apps: an MCP server (stdio, JSON-RPC 2.0) that lets Claude Code run
# the app it is writing on the released Family mruby -- start the runtime,
# install and start an app, look at the screen, click and type, read the
# log, check the manifest. Standard library only; registered in .mcp.json.
#
# The stdio rule: stdout carries JSON-RPC and nothing else. Diagnostics go
# to stderr.

require "base64"
require "json"
require "shellwords"
require_relative "fmrb_dev/runtime"
require_relative "fmrb_dev/crop"
require_relative "fmrb_dev/device"

module FmrbDev
  class McpServer
    PROTOCOL_VERSIONS = %w[2025-06-18 2025-11-25 2025-03-26 2024-11-05].freeze
    SERVER_INFO = { name: "fmrb-apps", title: "Family mruby app runtime", version: "0.1.0" }.freeze

    INSTRUCTIONS = <<~TXT
      Run Family mruby apps while you write them, on the released Family
      mruby (the native Linux build in a docker container). No firmware is
      built.

      Order: runtime_up once (builds the image the first time, ~1-2 min;
      later starts take seconds) -> write apps/<id>/<id>.app.rb and
      <id>.app.toml -> app_run with the id (it copies the directory to
      /app/usr/<id>/, starts it and shows the screen and the log lines it
      caused) -> screenshot / input to try it -> fix and app_run again (the
      old copy is stopped first) -> validate before a pull request ->
      runtime_down when finished.

      The screen is 426x240 (Modern) unless runtime_up was given another
      (screen: 320x240 for Retro, 640x360 for a P4-Nano); input coordinates
      are screen pixels.
      An app that raised shows errors in app_run's answer, or later in log.
      How to write an app, test it and get it ready for the store: the
      fmrb-app skill (.claude/skills/fmrb-app). The release's API
      signatures are in .work/sig after runtime_up.

      A real board (Modern: Tab5, P4-Nano) over Wi-Fi: device_add once with
      its name and ip (and the pair code for a release build) -> device_push
      the app -> device_run launch -> device_screenshot / device_input ->
      device_run kill. Only when the user asks to try it on their device.
    TXT

    def initialize(runtime = Runtime.new)
      @rt = runtime
      @dev = Devices.new(runtime)
      @tools = build_tools
    end

    def serve(input = $stdin, output = $stdout)
      output.sync = true
      input.each_line do |line|
        next if line.strip.empty?
        begin
          msg = JSON.parse(line)
        rescue JSON::ParserError => e
          write(output, { jsonrpc: "2.0", id: nil, error: { code: -32_700, message: "parse error: #{e.message}" } })
          next
        end
        Array(msg.is_a?(Array) ? msg : [msg]).each do |m|
          reply = handle(m)
          write(output, reply) if reply
        end
      end
    end

    def handle(msg)
      id = msg["id"]
      method = msg["method"]
      return nil if method.nil? # a response to something we never send
      result =
        case method
        when "initialize"
          asked = msg.dig("params", "protocolVersion")
          { protocolVersion: PROTOCOL_VERSIONS.include?(asked) ? asked : PROTOCOL_VERSIONS.first,
            capabilities: { tools: { listChanged: false } },
            serverInfo: SERVER_INFO, instructions: INSTRUCTIONS }
        when "ping" then {}
        when "tools/list"
          { tools: @tools.map { |t| t.reject { |k, _| k == :run } } }
        when "tools/call"
          call_tool(msg.dig("params", "name"), msg.dig("params", "arguments") || {})
        else
          return nil if id.nil? # notifications (initialized, cancelled, ...)
          return { jsonrpc: "2.0", id: id, error: { code: -32_601, message: "unknown method #{method}" } }
        end
      return nil if id.nil?
      { jsonrpc: "2.0", id: id, result: result }
    rescue StandardError => e
      warn "fmrb-apps: #{e.class}: #{e.message}\n#{e.backtrace&.first(5)&.join("\n")}"
      { jsonrpc: "2.0", id: id, error: { code: -32_603, message: "#{e.class}: #{e.message}" } }
    end

    private

    def write(out, obj)
      out.write(JSON.generate(obj) + "\n")
    end

    def call_tool(name, args)
      tool = @tools.find { |t| t[:name] == name }
      return error_result("unknown tool #{name.inspect}") unless tool
      tool[:run].call(args.transform_keys(&:to_s))
    rescue Error => e
      error_result(e.message)
    rescue StandardError => e
      warn "fmrb-apps: #{e.class}: #{e.message}\n#{e.backtrace&.first(8)&.join("\n")}"
      error_result("#{e.class}: #{e.message}")
    end

    def text_result(obj)
      { content: [{ type: "text", text: obj.is_a?(String) ? obj : JSON.pretty_generate(obj) }], isError: false }
    end

    def error_result(message)
      { content: [{ type: "text", text: JSON.pretty_generate(error: message) }], isError: true }
    end

    # The screen as an image part, plus a text part.
    def with_shot(obj)
      shot = @rt.screenshot
      file = File.join(@rt.config.work, "screen.png")
      File.binwrite(file, shot[:png])
      obj = obj.merge(screen: "#{shot[:width]}x#{shot[:height]}", screen_file: @rt.rel(file))
      { content: [{ type: "image", data: Base64.strict_encode64(shot[:png]), mimeType: "image/png" },
                  { type: "text", text: JSON.pretty_generate(obj) }],
        isError: false }
    end

    # screenshot, cut out and written to a file when x, y, w, h are given.
    def screenshot(args)
      keys = %w[x y w h]
      given = keys.select { |k| args.key?(k) }
      return with_shot({}) if given.empty? && !args.key?("out")
      raise Error, "crop needs all of x, y, w, h and out" unless given.size == 4 && args["out"].is_a?(String)
      out = File.expand_path(args["out"], @rt.config.root)
      unless out.start_with?("#{@rt.config.root}/") && out.end_with?(".png")
        raise Error, "out must be a .png path inside this checkout (it is #{args['out']})"
      end
      shot = @rt.screenshot
      file = File.join(@rt.config.work, "screen.png")
      File.binwrite(file, shot[:png])
      x, y, w, h = keys.map { |k| Integer(args[k]) }
      Crop.write(file, x, y, w, h, out)
      { content: [{ type: "image", data: Base64.strict_encode64(File.binread(out)), mimeType: "image/png" },
                  { type: "text", text: JSON.pretty_generate(screen: "#{shot[:width]}x#{shot[:height]}",
                                                             screen_file: @rt.rel(file),
                                                             crop: "#{x},#{y} #{w}x#{h}", written: @rt.rel(out)) }],
        isError: false }
    end

    DEVICE_NOTE = <<~TXT
      A device is a Family mruby board with a remote desktop (Modern: Tab5,
      P4-Nano) on the same network, registered once with device_add. Every
      device_* tool takes an optional device (the name given to device_add);
      without it the default one is used. Use a device only when the user
      asks to try the app on their board; the runtime is for everything else.
    TXT

    def device_shot(name)
      r = @dev.screenshot(device: name)
      file = File.join(@rt.config.work, "device_screen.jpg")
      FileUtils.mkdir_p(File.dirname(file))
      File.binwrite(file, r[:jpeg])
      { content: [{ type: "image", data: Base64.strict_encode64(r[:jpeg]), mimeType: "image/jpeg" },
                  { type: "text", text: JSON.pretty_generate(device: r[:device], screen: r[:size],
                                                             screen_file: @rt.rel(file)) }],
        isError: false }
    end

    def device_tools
      dev = { type: "string", description: "the device's name from device_add (default: the default device)" }
      [
        {
          name: "device_add",
          title: "Register a device",
          description: <<~DESC,
            #{DEVICE_NOTE}
            Register a board under a name you choose (e.g. "tab5") at its ip
            address (the user reads it from the board: Config shows it). It
            asks the board who it is (/status) and keeps name, ip, the board's
            own network name and its keyboard layout in ~/.config/fmrb/
            devices.json on this PC -- not in the repository. Calling it again
            with the same name updates the entry (a new ip after the router
            gave the board another address).

            A development build answers anyone: nothing more is needed. A
            release build answers a paired PC only. Ask the user to open
            Config > Remote control on the board, step it to "Pair a PC" and
            read you the six-digit number shown there; pass it as pair_code
            while it still shows. The token is kept in
            ~/.config/fmrb/remote_tokens.json (shared with the family-mruby
            tools) and sent from then on. Never put an ip or a token in a
            file of the repository.
          DESC
          inputSchema: schema({ name: { type: "string", description: "a short name for the board, e.g. tab5" },
                                ip: { type: "string", description: "its address on the network" },
                                pair_code: { type: "string", description: "release build: the number in Config > Remote control > Pair a PC" },
                                keyboard: { type: "string", enum: %w[us jp], description: "its keyboard layout (default: read from the board)" } },
                              %w[name ip]),
          run: lambda do |a|
            text_result(@dev.add(name: a["name"], ip: a["ip"], pair_code: a["pair_code"], keyboard: a["keyboard"]))
          end,
        },
        {
          name: "device_list",
          title: "List registered devices",
          description: <<~DESC,
            The devices registered on this PC (device_add): name, ip, board,
            keyboard, whether a token is stored, and which is the default.
          DESC
          inputSchema: schema,
          run: ->(_a) { text_result(devices: @dev.list, file: DeviceStore.devices_path) },
        },
        {
          name: "device_push",
          title: "Send an app to a device",
          description: <<~DESC,
            #{DEVICE_NOTE}
            Send apps/<id>/ to /app/usr/<id>/ on the board -- the files the App
            Store installs (the manifest, the script, app_files, stamps; not the
            picture). Only files that differ are sent (compared by MD5), and
            each one sent is checked on the board afterwards. When the board
            has too little room it refuses before sending anything. The
            launcher is asked to list the app again. Then device_run launch.
            An app the board already has from the App Store (or put there
            any way other than device_push) is refused with the reason and
            nothing is sent: device_push leaves a mark (.fmrb_dev_push) in
            the folders it fills, and a folder with <id>.app.toml but no
            mark is not its own. Ask the user before passing overwrite: true,
            which replaces the store's copy with this checkout's. An app
            device_push sent earlier is updated without it.
          DESC
          inputSchema: schema({ app: { type: "string", description: "app id under apps/, or a directory" }, device: dev,
                                overwrite: { type: "boolean",
                                             description: "send even over a copy device_push did not put there " \
                                                          "(e.g. installed from the App Store)" } },
                              ["app"]),
          run: ->(a) { text_result(@dev.push(a["app"], device: a["device"], overwrite: a["overwrite"] == true)) },
        },
        {
          name: "device_run",
          title: "Start, list, stop or remove apps on a device; read its memory",
          description: <<~DESC,
            #{DEVICE_NOTE}
              action "launch", app: "<id>"   start /app/usr/<id>/<id>.app.rb (a running
                                             copy is stopped first) -> pid
              action "ps"                    the running apps: pid, name, state, engine,
                                             VM pool (mem_used / mem_peak / mem_total
                                             bytes) and stack_free (the lowest the
                                             app's stack has had free, bytes); "table"
                                             is the same as text. An older firmware
                                             gives pid, name and state only
              action "info"                  the board: internal RAM and PSRAM (free,
                                             lowest free, largest block), storage and
                                             SD free, versions, apps running of the
                                             slots, the display's tables, Wi-Fi rssi;
                                             took_us says how long the board took.
                                             info is null on a firmware without it
              action "kill", pid: N          stop an app (or app: "<id>" stops its copies);
                                             the board refuses the system's own
              action "remove", app: "<id>"   stop it and delete /app/usr/<id>/ from the
                                             board (only that directory; for a test copy
                                             the user does not want to keep). A copy
                                             installed from the App Store (no
                                             .fmrb_dev_push mark) is refused unless
                                             force: true -- ask the user first

            The board's log does not come over Wi-Fi: an app that raised shows
            its error window on the screen -- take device_screenshot. Find the
            line in the runtime (app_run) where the log is readable.
          DESC
          inputSchema: schema({ action: { type: "string", enum: %w[launch ps info kill remove] },
                                app: { type: "string", description: "app id (launch, kill, remove)" },
                                pid: { type: "integer", description: "pid (kill)" },
                                force: { type: "boolean",
                                         description: "remove even a copy device_push did not put there " \
                                                      "(e.g. installed from the App Store)" },
                                device: dev },
                              ["action"]),
          run: lambda do |a|
            r = case a["action"]
                when "launch" then @dev.launch(a["app"], device: a["device"])
                when "ps" then @dev.ps(device: a["device"])
                when "info" then @dev.info(device: a["device"])
                when "kill" then @dev.kill(pid: a["pid"], app: a["app"], device: a["device"])
                when "remove" then @dev.remove_app(a["app"], device: a["device"], force: a["force"] == true)
                else raise Error, "action is launch, ps, info, kill or remove"
                end
            text_result(r)
          end,
        },
        {
          name: "device_screenshot",
          title: "See a device's screen",
          description: <<~DESC,
            #{DEVICE_NOTE}
            One frame of the board's screen as a JPEG (426x240 on most boards;
            640x360 on a board whose desktop is that size or while a
            fullscreen high-resolution app is up -- screen says which; it is
            also the coordinate system of device_input). Also written to
            .work/device_screen.jpg. Drawing shows when the app presents; take
            another shot before deciding an input did nothing.
          DESC
          inputSchema: schema(device: dev),
          run: ->(a) { device_shot(a["device"]) },
        },
        {
          name: "device_input",
          title: "Click and type on a device",
          description: <<~DESC,
            #{DEVICE_NOTE}
            The runtime's input words, sent to the board's remote desktop:

              click X Y | move X Y | down X Y | up X Y | click X Y --button 3
              key NAME | key shift+NAME | key ctrl+NAME | key alt+NAME
              keydown NAME | keyup NAME | wheel N | text "ASCII" | sleep MS

            Coordinates are the screen pixels of device_screenshot. text types
            ASCII with the board's keyboard layout (from device_add). ime is
            not available on a device. Take device_screenshot afterwards.
          DESC
          inputSchema: schema({ commands: { type: "string", description: "e.g. \"click 40 60 sleep 300 key enter\"" },
                                device: dev },
                              ["commands"]),
          run: lambda do |a|
            words = begin
              Shellwords.split(a["commands"].to_s)
            rescue ArgumentError => e
              raise Error, "could not split the commands (#{e.message}); quote a string with spaces: text \"a b\""
            end
            raise Error, "no commands" if words.empty?
            text_result(@dev.input(words, device: a["device"]).merge(sent: words))
          end,
        },
      ]
    end

    def schema(props = {}, required = [])
      { type: "object", properties: props, required: required }
    end

    def build_tools
      [
        {
          name: "runtime_up",
          title: "Start the Family mruby runtime",
          description: <<~DESC,
            Start the released Family mruby headless in a docker container and
            show its first screen. Call this first; the other tools need it.

            The first call prepares everything: it downloads the release .deb
            named in runtime/release.env from GitHub (checked by sha256) and
            builds the image fmrb-apps-runtime:<version>-<arch> -- about one to
            two minutes. Later calls start the container in a few seconds. A
            container that is already running is reused as it is.

            It also fetches the release's API type signatures (RBS) into
            .work/sig -- read them to check a method exists.

            The machine is the Modern desktop with its launcher. screen picks
            its size: 426x240 (Modern, the default), 320x240 (Retro's size) or
            640x360 (a P4-Nano's; there a fullscreen app without
            fullscreen_hires / fullscreen_any_size runs at 426x240, as on the
            board). Sizes other than 426x240 need Family mruby 3.3.0 or later
            in runtime/release.env; an older release refuses them. A runtime
            already up at another size is restarted at the asked one (the
            answer says so in "restarted"); without screen a running runtime
            keeps its size. "screen" in the answer is the size it runs at.
            Only the screen changes: memory and speed stay the PC's, not
            Retro's.

            Its /home, /etc and /app/usr are the folder .work/user of this
            checkout, so files survive runtime_down; its debug server is on
            127.0.0.1 only. rebuild: true builds the image again (after
            runtime/release.env changed to a new release).
          DESC
          inputSchema: schema(rebuild: { type: "boolean", description: "build the image again first (default false)" },
                              screen: { type: "string", enum: Runtime::SCREENS,
                                         description: "screen size: 426x240 (default), 320x240 or 640x360 (3.3.0 and later)" }),
          run: lambda do |a|
            r = @rt.up(rebuild: a["rebuild"] == true, screen: a["screen"], log: ->(s) { warn "fmrb-apps: #{s}" })
            with_shot(r)
          end,
        },
        {
          name: "runtime_down",
          title: "Stop the Family mruby runtime",
          description: <<~DESC,
            Stop and remove the runtime container (the image stays, so the next
            runtime_up is quick; .work/user stays too). Call it when you are done.
          DESC
          inputSchema: schema,
          run: ->(_a) { text_result(@rt.down) },
        },
        {
          name: "app_run",
          title: "Install and start an app",
          description: <<~DESC,
            Copy an app's directory to /app/usr/<id>/ in the runtime -- where the
            App Store installs apps on a device -- start it, wait settle_ms, and
            return the screen with what the log said.

              app: "hello_store"          an id under apps/
                   "apps/my_game"         or a directory (relative to the checkout,
                                          or absolute); its name is the app id and
                                          it holds <id>.app.rb (and <id>.app.toml)

            A copy of the same app that is already running is stopped first, so
            calling this again after an edit is the way to reload.

            The answer: pid, running (false when the app already ended),
            log (the app's lines, and every error and warning), errors (error
            lines and their backtraces: an exception names the file and line),
            and for "Compile error" syntax_check, the PC's `ruby -c` on the
            script (the device's compiler does not say where). The window
            appears where the desktop puts it; take another screenshot after a
            moment if it is still drawing.
          DESC
          inputSchema: schema({ app: { type: "string", description: "app id under apps/, or a directory" },
                                settle_ms: { type: "integer", description: "wait before the screenshot, ms (default 1500)" } },
                              ["app"]),
          run: lambda do |a|
            settle = (a["settle_ms"] || 1500).to_i.clamp(0, 20_000)
            r = @rt.run_app(a["app"], settle_ms: settle)
            r[:hint] = "the app ended; see errors and log" unless r[:running]
            with_shot(r)
          end,
        },
        {
          name: "app_ps",
          title: "List running apps",
          description: <<~DESC,
            The apps running in the runtime: pid, name, engine, VM pool use
            (mem_used / mem_total bytes, and mem_peak from a runtime that gives
            it); "table" is the same as text. stack_hw is not a stack figure
            here (a Linux thread). pid 0 (fmrb_kernel) and 2 (system_desktop)
            are the system.
          DESC
          inputSchema: schema,
          run: lambda do |_a|
            apps = @rt.ps
            text_result(apps: apps, table: FmrbDev::Table.ps(apps))
          end,
        },
        {
          name: "app_kill",
          title: "Stop an app",
          description: <<~DESC,
            Stop the app with this pid (from app_ps or app_run). The kernel and
            the desktop are refused: without them the machine takes no input.
          DESC
          inputSchema: schema({ pid: { type: "integer", description: "the app's pid" } }, ["pid"]),
          run: ->(a) { text_result(stopped: @rt.kill(a["pid"])) },
        },
        {
          name: "screenshot",
          title: "See the screen",
          description: <<~DESC,
            The runtime's screen as a PNG at its own size (the size runtime_up
            started it at; 640x360 while a fullscreen high-resolution app is
            up, 426x240 while a plain fullscreen app is up on 640x360). Drawing shows once
            the app presents; take another shot before deciding an input did
            nothing. Also written to .work/screen.png.

            With x, y, w, h it also cuts that rectangle out (screen pixels)
            and writes it to out, a .png path inside this checkout -- the
            store picture is the app's window: out "apps/<id>/<id>.png" with
            the window's own rectangle, frame included. The answer's image is
            then the cut-out, so you see what was written.
          DESC
          inputSchema: schema({ x: { type: "integer", description: "crop: left edge, screen pixels" },
                                y: { type: "integer", description: "crop: top edge" },
                                w: { type: "integer", description: "crop: width" },
                                h: { type: "integer", description: "crop: height" },
                                out: { type: "string", description: "crop: where to write it, e.g. apps/<id>/<id>.png" } }),
          run: ->(a) { screenshot(a) },
        },
        {
          name: "input",
          title: "Click and type",
          description: <<~DESC,
            Mouse and keyboard events, one string run left to right:

              click X Y | move X Y | down X Y | up X Y | click X Y --button 3
              key NAME | key shift+NAME | key ctrl+NAME | keydown NAME | keyup NAME
              wheel N (+ scrolls up) | text "ASCII" | ime "UTF-8 TEXT" | sleep MS

            e.g. "click 80 90 sleep 300 text \\"hello\\" key enter".
            Coordinates are screen pixels (the screenshot's). Keys: a-z 0-9
            enter esc tab space backspace up down left right home end pageup
            pagedown insert delete f1-f12. text types ASCII with the machine's
            keyboard layout (us unless FMRB_KEYBOARD says jp); ime hands the
            app a committed string as a PC's input method would, for Japanese.
            Alt cannot be sent. Take a screenshot afterwards to see the effect.
          DESC
          inputSchema: schema({ commands: { type: "string", description: "e.g. \"click 40 60 sleep 300 key enter\"" } },
                              ["commands"]),
          run: lambda do |a|
            words = begin
              Shellwords.split(a["commands"].to_s)
            rescue ArgumentError => e
              raise Error, "could not split the commands (#{e.message}); quote a string with spaces: text \"a b\""
            end
            raise Error, "no commands" if words.empty?
            text_result(@rt.input(words).merge(sent: words))
          end,
        },
        {
          name: "log",
          title: "Read the runtime's log",
          description: <<~DESC,
            The last lines of the runtime's log (docker logs). errors_only: true
            keeps the error lines and the backtraces after them -- where an
            exception raised in on_event or on_update shows up. grep keeps the
            lines containing a string (e.g. the app's name).
          DESC
          inputSchema: schema(lines: { type: "integer", description: "how many lines to read (default 80, at most 2000)" },
                              errors_only: { type: "boolean", description: "only errors and backtraces" },
                              grep: { type: "string", description: "only lines containing this" }),
          run: lambda do |a|
            n = (a["lines"] || 80).to_i.clamp(1, 2000)
            lines = @rt.logs(tail: a["errors_only"] ? [n * 10, 5000].min : n).lines.map(&:chomp)
            lines = @rt.error_lines(lines) if a["errors_only"]
            lines = lines.select { |l| l.include?(a["grep"]) } if a["grep"].to_s != ""
            text_result(lines.last(n).join("\n").then { |t| t.empty? ? "(nothing)" : t })
          end,
        },
        {
          name: "validate",
          title: "Check an app for the App Store",
          description: <<~DESC,
            The checks `rake validate` makes (the ones CI runs on a pull request)
            for one app: the manifest's required keys, app_id matching the
            directory, version, category, environments, picture, stamp rules,
            install paths. Does not need the runtime. Before a pull request also
            run `rake` (adds the registry) and commit what it regenerates.
          DESC
          inputSchema: schema({ app: { type: "string", description: "app id under apps/, or a directory" } }, ["app"]),
          run: ->(a) { text_result(@rt.validate(a["app"])) },
        },
        *device_tools,
      ]
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  $stdout.binmode
  FmrbDev::McpServer.new.serve
end
