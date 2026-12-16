# frozen_string_literal: true

# "Try in the browser" in the browser version: the browser build of Family
# mruby (the studio) served from the same origin as this editor, in a tab of
# its own. The same steps as WebTry (lib/web_try.rb: the files changed since
# sent, the game before stopped by its pid, the game started); only the way
# to the page differs. The studio's page is opened with ?receive=NAME and
# takes the same commands as ?drive=1 on a BroadcastChannel of that name
# (fmruby-core wasm/web/main.js), which this VM reaches through
# FmrbWeb.host("channel", ..) (fmruby-web web/vm-worker.js).
#
# Before anything is sent the page is asked what it is (hello): a page with
# no such mouth (an older build) does not answer, and one older than this
# editor needs (WebTry::STUDIO_MIN, the apps' app_min_os) is refused, both
# with the versions said.
require "securerandom"

module RpgEditor
  class StudioTry < WebTry
    HELLO_S = 20    # a tab just opened: loading, and once more on its first visit (coi-serviceworker)
    PING_S = 0.7    # an open tab answers within this

    # studio: the studio's URL (FmrbWeb.config["studio"], made absolute by
    # the page).
    def initialize(root, studio)
      super(root, nil)
      @studio = studio.to_s
    end

    def find_bundle = @studio.empty? ? nil : @studio

    def state(token)
      s = token.to_s.empty? ? nil : session(token)
      { bundle: find_bundle, set: nil, how: "the site's fmrb-site.json (config.studio)",
        missing: find_bundle ? nil : "no browser build named in the site", open: !s.nil? && alive?(s) }
    end

    def new_session
      raise Refused, "no browser build named in this site" unless find_bundle

      tok = SecureRandom.hex(8)
      sep = @studio.include?("?") ? "&" : "?"
      { token: tok, url: "#{@studio}#{sep}receive=#{channel(tok)}&autostart=1" }
    end

    def static(*) = nil
    def poll(*) = nil
    def answer(*) = false

    # The apps the game requires, beside it or under the editor's apps/ (the
    # engine this site carries): FmrbDev::Runtime#requires_of without the
    # runtime's own requirements (net/http, sockets).
    def requires_of(dir, seen = [File.basename(dir)])
      ids = begin
        Array(Manifest.load(dir)["app_requires"])
      rescue Manifest::Error
        []
      end
      ids.flat_map do |id|
        next [] if seen.include?(id)

        seen << id
        dep = [File.join(File.dirname(dir), id), File.join(@root, "apps", id)].find { |d| File.directory?(d) }
        raise Refused, "#{File.basename(dir)} needs #{id} (app_requires), which is neither beside it nor in this editor" unless dep

        requires_of(dep, seen) + [dep]
      end
    end

    private

    def channel(token) = "fmrb-rpg-editor-#{token}"

    # Any token is a page that may be open (this VM may be newer than the
    # tab: the editor's page was read again).
    def session(token)
      tok = token.to_s
      return nil unless tok.match?(/\A\h{1,64}\z/)

      @m.synchronize do
        @sessions[tok] ||= Session.new(tok, Mutex.new, nil, 0, [], {}, nil, Mutex.new, nil)
      end
    end

    def alive?(s) = !hello(s, PING_S).nil?

    def hello(s, secs)
      request(s, { "op" => "hello" }, secs, soft: true)
    rescue Refused
      nil
    end

    # Asked until it answers (a tab just opened is still loading), then
    # checked; then the machine waited for as WebTry does.
    def ready(s, apps)
      deadline = Time.now + HELLO_S
      h = nil
      until (h = hello(s, 1)) || Time.now > deadline; end
      problem = studio_problem(h, apps)
      raise Refused, problem if problem

      wait_running(s)
    end

    def request(s, cmd, timeout, soft: false)
      r = begin
        FmrbWeb.host("channel", { "name" => channel(s.token), "msg" => cmd }, timeout: timeout)
      rescue FmrbWeb::HostError => e
        raise Refused, "the browser page: #{e.message}"
      end
      if r["timeout"]
        return nil if soft

        raise Refused, "the browser page did not answer (#{cmd['op']}) within #{timeout}s; is its tab still open?"
      end
      reply = r["reply"] || {}
      raise Refused, "the browser page: #{reply['error']}" if reply["error"]

      reply["result"] || {}
    end
  end
end
