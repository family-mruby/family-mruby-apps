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

      The screen is 426x240 (Modern); input coordinates are screen pixels.
      An app that raised shows errors in app_run's answer, or later in log.
      How to write an app, test it and get it ready for the store: the
      fmrb-app skill (.claude/skills/fmrb-app). The release's API
      signatures are in .work/sig after runtime_up.
    TXT

    def initialize(runtime = Runtime.new)
      @rt = runtime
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

            The machine is the Modern one (426x240 screen, the desktop with its
            launcher). Its /home, /etc and /app/usr are the folder .work/user
            of this checkout, so files survive runtime_down; its debug server
            is on 127.0.0.1 only. rebuild: true builds the image again (after
            runtime/release.env changed to a new release).
          DESC
          inputSchema: schema(rebuild: { type: "boolean", description: "build the image again first (default false)" }),
          run: lambda do |a|
            r = @rt.up(rebuild: a["rebuild"] == true, log: ->(s) { warn "fmrb-apps: #{s}" })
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
            The apps running in the runtime: pid, name, VM pool use (mem_used /
            mem_total bytes) and stack high-water. pid 0 (fmrb_kernel) and 2
            (system_desktop) are the system.
          DESC
          inputSchema: schema,
          run: ->(_a) { text_result(apps: @rt.ps) },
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
            The runtime's screen as a PNG at its own size (426x240; 640x360
            while a fullscreen high-resolution app is up). Drawing shows once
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
      ]
    end
  end
end

if __FILE__ == $PROGRAM_NAME
  $stdout.binmode
  FmrbDev::McpServer.new.serve
end
