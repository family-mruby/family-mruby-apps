# frozen_string_literal: true

# "Try in the browser": the browser build of Family mruby (the bundle
# `rake wasm:dist` makes in fmruby-core) served by the editor's own server,
# with the game and what it requires written into it and the game started.
#
# Nothing new is asked of the page. It is opened with ?drive=1, so it comes
# and asks this server for commands (drive/cmd, beside the page) and posts
# the answers (drive/res): the relay `rake wasm:serve` keeps for
# tools/fmrb_web.rb, here with this server as the tool's end too. The
# commands are the page's own: status, fs put/ls/rm, launch, kill, reload.
#
# Each page opened gets a token in its path (/web/TOKEN/index.html), and with
# it a queue of its own, so a second tab never takes another's commands.
# Files go where the App Store puts an app (/app/usr/ID/, the page's
# /flash/app/usr/ID/): what Manifest.install_files lists for the game and for
# each app it requires (FmrbDev::Runtime#requires_of), the same rule
# device_push follows.
#
# A file is sent only when it changed since this server last put it there
# (its SHA-256 then, and the size the page lists now): the page keeps
# /app/usr in IndexedDB across reloads. That is trusted only while the
# page says its store is "persistent"; otherwise (a second tab's copy, no
# storage) everything is sent. A page still running the game has the game
# stopped by the pid its launch answered (kill) and opened again; a bundle
# older than the kill command, or a pid not known, boots the page again.
#
# With a save (run's save:, mksave.rb's text), it is put at
# /flash/home/ID.save.json first and the game continues from it; the save
# the page had there is kept in .work/rpg_editor/saves/ (keep:).
require "base64"
require "digest"
require "json"
require "fileutils"
require "securerandom"
require_relative "../../manifest"
require_relative "../../validate"

module RpgEditor
  class WebTry
    class Refused < StandardError; end

    # The files of a made bundle (wasm:dist puts them side by side).
    FILES = %w[index.html core_web.js core_web.wasm core_web.data main.js crt.js audio-worklet.js keymap.js
               coi-serviceworker.js].freeze
    TYPES = { ".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8",
              ".wasm" => "application/wasm", ".data" => "application/octet-stream" }.freeze
    # Where the bundle is looked for when nothing is set: fmruby-core's
    # wasm:dist output in the usual place, and beside this checkout.
    DEFAULT_CORES = ["~/fmrb/family-mruby/fmruby-core"].freeze
    HOW = "cd ~/fmrb/family-mruby/fmruby-core && rake wasm:dist"
    ALIVE_S = 3      # a page that asked within this is still open
    FORGET_S = 600   # a page that has not asked for this long is gone
    BOOT_S = 90      # how long the machine may take to come up

    Session = Struct.new(:token, :m, :cv, :seq, :pending, :results, :polled_at, :run_lock, :pid)

    # What the browser build must be to run a game sent from here: the OS
    # version (the game's and its engine's app_min_os, when higher, win) and
    # the version of the page's mouth that takes it (?receive=, hello). The
    # one place this editor says it; the browser version of this class
    # (web/studio_try.rb) asks the page and checks with #studio_problem.
    STUDIO_MIN = { os: "3.5.3", receive: 1 }.freeze

    attr_reader :bundle

    # set: a directory given to the server (--web, RPG_EDITOR_WEB): the bundle
    # itself, or a fmruby-core checkout whose wasm/build/dist holds it.
    def initialize(root, set = nil)
      @root = root
      @set = set && !set.to_s.empty? ? File.expand_path(set) : nil
      @sessions = {}
      @m = Mutex.new
      @sent = {}       # page path -> SHA-256 of what this server put there
    end

    # The bundle's directory, or nil; looked for again each time (it may be
    # made while the editor runs).
    def find_bundle
      cands = if @set
                [@set, File.join(@set, "wasm", "build", "dist")]
              else
                (DEFAULT_CORES.map { |c| File.expand_path(c) } +
                 [File.expand_path("../family-mruby/fmruby-core", @root)]).map { |c| File.join(c, "wasm", "build", "dist") }
              end
      cands.find { |d| bundle?(d) }
    end

    def bundle?(dir) = %w[index.html core_web.js core_web.wasm core_web.data main.js].all? { |f| File.file?(File.join(dir, f)) }

    # GET /api/web: the bundle, how to make one, whether that page is open.
    def state(token)
      b = find_bundle
      s = session(token)
      { bundle: b && short(b), set: @set && short(@set), how: HOW,
        missing: b ? nil : "no browser build (index.html, core_web.*) in #{@set ? short(@set) : 'fmruby-core/wasm/build/dist'}",
        open: !s.nil? && alive?(s) }
    end

    # POST /api/web/session: a new page; its address.
    def new_session
      raise Refused, "no browser build; make one with: #{HOW}" unless find_bundle

      tok = SecureRandom.hex(8)
      @m.synchronize do
        now = Time.now
        @sessions.delete_if { |_k, s| s.polled_at && now - s.polled_at > FORGET_S }
        @sessions[tok] = Session.new(tok, Mutex.new, ConditionVariable.new, 0, [], {}, nil, Mutex.new, nil)
      end
      { token: tok, url: "/web/#{tok}/index.html?drive=1&autostart=1" }
    end

    # GET /web/TOKEN/NAME: the bundle's files, cross-origin isolated (the
    # machine's memory is a SharedArrayBuffer).
    def static(token, name)
      return nil unless session(token) && FILES.include?(name) && (b = find_bundle)

      path = File.join(b, name)
      return nil unless File.file?(path)

      [200, { "Content-Type" => TYPES[File.extname(name)] || "application/octet-stream",
              "Cross-Origin-Opener-Policy" => "same-origin", "Cross-Origin-Embedder-Policy" => "require-corp" },
       File.binread(path)]
    end

    # GET /web/TOKEN/drive/cmd: the page asks for its next command (nil: none
    # within a second, or no such page).
    def poll(token)
      s = session(token) or return nil
      s.m.synchronize do
        s.polled_at = Time.now
        s.cv.wait(s.m, 1.0) if s.pending.empty?
        s.polled_at = Time.now
        s.pending.shift
      end
    end

    # POST /web/TOKEN/drive/res: the page's answer to a command.
    def answer(token, body)
      s = session(token) or return false
      d = JSON.parse(body)
      s.m.synchronize do
        s.results[d["id"]] = d
        s.cv.broadcast
      end
      true
    end

    # What is wrong with a browser build that said hello (its os_version and
    # receive) for these apps (plan's), or nil. hello nil: it did not answer.
    def studio_problem(hello, apps)
      need = ([STUDIO_MIN[:os]] + apps.map { |_id, dir, _n| Manifest.load(dir)["app_min_os"].to_s }.reject(&:empty?))
             .max { |a, b| Validate.version_cmp(a, b) }
      want = "Family mruby #{need} 以上で、ゲームの受信機能 (バージョン #{STUDIO_MIN[:receive]} 以上) のあるもの"
      return "このブラウザ版にはゲームを受け取る機能が無いので試せません (古いブラウザ版です。必要なもの: #{want})" unless hello

      os = hello["os_version"].to_s
      rv = hello["receive"].to_i
      if os.empty? || Validate.version_cmp(os, need).negative? || rv < STUDIO_MIN[:receive]
        return "このブラウザ版は古いので試せません (このブラウザ版: Family mruby #{os.empty? ? '(バージョン不明)' : os}、" \
               "受信機能のバージョン #{rv}。必要なもの: #{want})"
      end
      nil
    end

    # The files to send, the apps the game requires first: [[id, dir, [names]]].
    def plan(app)
      (requires_of(app) + [app]).map do |dir|
        id = File.basename(dir)
        names = Manifest.install_files(Manifest.load(dir))
        missing = names.reject { |n| File.file?(File.join(dir, n)) }
        raise Refused, "#{id}: listed in the manifest but missing: #{missing.join(', ')}" unless missing.empty?

        [id, dir, names]
      end
    rescue Manifest::Error => e
      raise Refused, e.message.sub("#{@root}/", "")
    end

    # The apps the game requires (app_requires), the deepest first.
    def requires_of(app)
      require File.join(@root, "tools", "fmrb_dev", "runtime")
      FmrbDev::Runtime.new(FmrbDev::Config.new(@root)).requires_of(app)
    rescue FmrbDev::Error => e
      raise Refused, e.message.sub("#{@root}/", "")
    end

    # POST /api/web/run: the page (booted again first when reload), then
    # every file of the game and what it requires, then the game started.
    # save: a save's text to start from, put at /flash/home/ID.save.json;
    # keep: a path where the page's save there before is written.
    def run(token, app, reload: false, save: nil, keep: nil)
      s = session(token) or raise Refused, "that browser page is not known (press the button again)"
      apps = plan(app)
      s.run_lock.synchronize do
        t0 = Time.now
        killed = nil
        if reload
          raise Refused, "the browser page is closed" unless alive?(s)

          killed = stop_game(s)
          if killed
            reload = false
          else
            request(s, { "op" => "reload" }, 10)
            sleep 1 # the old page is still asking until it goes
          end
        end
        ready(s, apps)
        store = request(s, { "op" => "status" }, 5)["home"]
        trust = store == "persistent"
        @sent.clear unless trust
        sent = 0
        same = 0
        bytes = 0
        removed = []
        apps.each do |id, dir, names|
          base = "/flash/app/usr/#{id}"
          there = tree(s, base)
          (there.keys - names).each do |n|
            request(s, { "op" => "fs", "action" => "rm", "path" => "#{base}/#{n}" }, 10)
            @sent.delete("#{base}/#{n}")
            removed << "#{id}/#{n}"
          end
          names.each do |n|
            data = File.binread(File.join(dir, n))
            path = "#{base}/#{n}"
            sha = Digest::SHA256.hexdigest(data)
            if trust && @sent[path] == sha && there[n] == data.bytesize
              same += 1
              next
            end
            @sent.delete(path)
            request(s, { "op" => "fs", "action" => "put", "path" => path,
                         "base64" => Base64.strict_encode64(data) }, 20)
            @sent[path] = sha if trust
            sent += 1
            bytes += data.bytesize
          end
        end
        id = File.basename(app)
        kept = save && put_save(s, id, save, keep)
        path = "/app/usr/#{id}/#{id}.app.rb"
        pid = request(s, { "op" => "launch", "path" => path }, 60)["pid"]
        s.pid = pid
        { killed: killed, apps: apps.map(&:first), files: sent, same: same, store: store, bytes: bytes, removed: removed, launched: path,
          pid: pid, reloaded: reload, save: save ? "/home/#{id}.save.json" : nil, previous_save: kept,
          seconds: (Time.now - t0).round(1) }
      end
    end

    private

    def session(token) = @m.synchronize { @sessions[token.to_s] }

    # The game this page last opened, stopped by its pid. Its pid when the
    # page has no such app any more (closed by hand) is as good: the way is
    # clear. nil when there is no pid to ask about or the bundle has no kill
    # command (the caller boots the page again instead).
    def stop_game(s)
      pid = s.pid or return nil
      s.pid = nil
      request(s, { "op" => "kill", "pid" => pid }, 30)
      pid
    rescue Refused => e
      e.message.include?("no such app") ? pid : nil
    end
    def alive?(s) = s.polled_at && Time.now - s.polled_at < ALIVE_S

    def short(path)
      home = File.expand_path("~")
      path.start_with?("#{home}/") ? "~/#{path.delete_prefix("#{home}/")}" : path
    end

    # One command to the page and its answer (the result); raises on the
    # page's error or no answer. soft: nil instead of raising for no answer.
    def request(s, cmd, timeout, soft: false)
      id = nil
      got = nil
      s.m.synchronize do
        s.seq += 1
        id = s.seq
        s.pending << cmd.merge("id" => id, "timeout" => timeout)
        s.cv.broadcast
        deadline = Time.now + timeout
        s.cv.wait(s.m, 0.2) until s.results.key?(id) || Time.now > deadline
        got = s.results.delete(id)
        # Not taken in time: it must not run later, after the caller gave up.
        s.pending.reject! { |c| c["id"] == id } unless got
      end
      unless got
        return nil if soft

        raise Refused, "the browser page did not answer (#{cmd['op']}) within #{timeout}s; is its tab still open?"
      end
      raise Refused, "the browser page: #{got['error']}" if got["error"]

      got["result"] || {}
    end

    # The page can take the files (the browser version also checks what it is).
    def ready(s, _apps) = wait_running(s)

    # Until the machine runs and has drawn (a page just opened is still
    # loading the bundle; one reloaded comes back).
    def wait_running(s)
      deadline = Time.now + BOOT_S
      loop do
        st = request(s, { "op" => "status" }, 3, soft: true)
        return if st && st["running"] && st["frame"].to_i.positive?
        raise Refused, "the browser page did not start the machine within #{BOOT_S}s" if Time.now > deadline

        sleep 0.3 if st
      end
    end

    # The files under dir on the page, relative to it, with their sizes
    # ({} when it is not there).
    def tree(s, dir, rel = "")
      entries = begin
        request(s, { "op" => "fs", "action" => "ls", "path" => dir }, 10)["entries"]
      rescue Refused
        return {}
      end
      Array(entries).each_with_object({}) do |e, h|
        if e["dir"]
          h.merge!(tree(s, "#{dir}/#{e['name']}", "#{rel}#{e['name']}/"))
        else
          h["#{rel}#{e['name']}"] = e["size"]
        end
      end
    end

    # The save put where the game reads it (/home is the page's /flash/home);
    # the one there before written to keep first (true when there was one).
    def put_save(s, id, text, keep)
      path = "/flash/home/#{id}.save.json"
      old = begin
        request(s, { "op" => "fs", "action" => "cat", "path" => path }, 10)
      rescue Refused
        nil
      end
      if old && keep
        FileUtils.mkdir_p(File.dirname(keep))
        File.binwrite(keep, Base64.decode64(old["base64"].to_s))
      end
      request(s, { "op" => "fs", "action" => "put", "path" => path, "base64" => Base64.strict_encode64(text) }, 10)
      !old.nil?
    end
  end
end
