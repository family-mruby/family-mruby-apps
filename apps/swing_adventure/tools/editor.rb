#!/usr/bin/env ruby
# frozen_string_literal: true

# Swing Adventure: a page in the browser to draw a stage in.
#
#   ruby apps/swing_adventure/tools/editor.rb [--port N]
#
# then open http://localhost:8760/ . It reads and writes the stages' own text
# files (data/*.txt). What a square looks like, what can be reached and
# whether a stage can be got through are asked of the game's own code
# (lib/rr_map.rb, lib/rr_player.rb), so the page never disagrees with it.
# "Try from here" runs the game in the docker runtime (tools/fmrb_dev) with
# the stage as it is on the page, and shows its screen there.
#
# It listens on 127.0.0.1 only; a request that changes something must carry
# the header X-Stage-Editor, which another site's page cannot send.

require "digest"
require "json"
APP = File.expand_path("..", __dir__)
ROOT = File.expand_path("../..", APP)
require_relative "stage_try"
require "#{ROOT}/tools/rpg_editor/lib/http"
require "#{ROOT}/tools/fmrb_dev/runtime"

class StageEditor
  class Refused < StandardError; end
  NAME = /\A[a-z0-9_]{1,20}\z/

  def initialize
    @rt = FmrbDev::Runtime.new
    @rt_lock = Mutex.new
  end

  def call(req)
    host = req.headers["host"].to_s.sub(/:\d+\z/, "")
    return text(403, "localhost only") unless %w[localhost 127.0.0.1].include?(host)
    return text(403, "no X-Stage-Editor header") if req.method != "GET" && !req.headers["x-stage-editor"]
    case [req.method, req.path]
    in ["GET", "/"] then file("#{__dir__}/editor/index.html", "text/html; charset=utf-8")
    in ["GET", "/editor.js"] then file("#{__dir__}/editor/editor.js", "text/javascript; charset=utf-8")
    in ["GET", %r{\A/gfx/((?:tiles|things)_(?:day|cave|dusk)|items|spikes|boss)\.png\z}] then file("#{APP}/data#{req.path}", "image/png")
    in ["GET", "/api/start"] then json(stages: names, stand: RrArt::STAND, art: RrArt.constants.to_h { |c| [c, RrArt.const_get(c)] })
    in ["GET", %r{\A/api/stage/(\w+)\z}] then json(read($1))
    in ["PUT", %r{\A/api/stage/(\w+)\z}] then json(write($1, body(req)))
    in ["POST", "/api/render"] then json(render(body(req)["text"]))
    in ["POST", "/api/reach"]
      b = body(req)
      json(StageTry.reach(RrMap.new(b["text"], false), b["x"], b["y"]))
    in ["POST", "/api/check"] then json(sections: StageTry.sections(RrMap.new(body(req)["text"])))
    in ["POST", "/api/try"] then json(try(body(req)))
    in ["POST", "/api/keys"]
      @rt_lock.synchronize { @rt.input(body(req)["words"]) }
      json(ok: true)
    in ["GET", "/api/screen"] then [200, { "Content-Type" => "image/png" }, @rt_lock.synchronize { @rt.screenshot[:png] }]
    else text(404, "no such thing")
    end
  rescue Refused, RuntimeError, FmrbDev::Error => e
    json({ error: e.message }, 422)
  end

  private

  def text(status, s) = [status, { "Content-Type" => "text/plain; charset=utf-8" }, s]
  def json(o, status = 200) = [status, { "Content-Type" => "application/json" }, JSON.generate(o)]
  def file(path, type) = [200, { "Content-Type" => type }, File.binread(path)]
  def body(req) = JSON.parse(req.body)
  def names = Dir["#{APP}/data/*.txt"].map { |f| File.basename(f, ".txt") }.reject { |n| n == "start" }.sort

  def path(name)
    raise Refused, "a stage's name is a-z, 0-9 and _" unless name.match?(NAME) && name != "start"
    "#{APP}/data/#{name}.txt"
  end

  def version(text) = Digest::SHA256.hexdigest(text)

  # The remarks and settings (; lines) come apart from the rows; they are kept
  # on top.
  def read(name)
    t = File.exist?(path(name)) ? File.read(path(name)) : raise(Refused, "no stage #{name}")
    lines = t.split("\n").map { |l| l.chomp("\r") }
    remarks, rows = lines.partition { |l| l.start_with?(";") }
    w = rows.map(&:size).max || 0
    { name: name, version: version(t), remarks: remarks, rows: rows.map { |r| r.tr(" ", ".").ljust(w, ".") } }
  end

  # version: that of the file the page read (nil: a new stage).
  def write(name, b)
    f = path(name)
    now = File.exist?(f) ? version(File.read(f)) : nil
    raise Refused, now ? "ファイルがほかで書き換えられています。読み直してください" : "ファイルがありません" if now != b["version"]
    t = (b["remarks"] + b["rows"]).join("\n") + "\n"
    RrMap.new(t)
    File.write(f, t)
    { version: version(t), stages: names }
  end

  def render(t)
    m = RrMap.new(t, false)
    pics = Array.new(m.h) { |y| Array.new(m.w) { |x| m.picture(x, y) } }
    problem = begin
      RrMap.new(t)
      nil
    rescue RuntimeError => e
      e.message
    end
    { pics: pics, problem: problem, theme: m.theme }
  end

  # The game in the runtime, on the page's own text of the stage.
  def try(b)
    RrMap.new(b["text"])
    path(b["name"])
    @rt_lock.synchronize do
      @rt.up
      fresh = @rt.ps.none? { |a| a["name"] == "Swing Adventure" }
      @rt.run_app("swing_adventure", settle_ms: 1200) if fresh
      dir = File.join(@rt.user_dir, "app", "usr", "swing_adventure", "data")
      File.write("#{dir}/#{b['name']}.txt", b["text"])
      File.write("#{dir}/start.txt", "#{b['name']} #{Integer(b['x'])} #{Integer(b['y'])}\n")
      @rt.input(%w[move 425 239 key k])
    end
    { ok: true }
  end
end

port = (i = ARGV.index("--port")) ? Integer(ARGV[i + 1]) : 8760
editor = StageEditor.new
begin
  server = RpgEditor::Http.new("127.0.0.1", port) { |r| editor.call(r) }
rescue Errno::EADDRINUSE
  abort "port #{port} is in use: is the editor running already? (http://localhost:#{port}/, or --port N)"
end
puts "stage editor: http://localhost:#{server.port}/ (Ctrl-C ends)"
begin
  server.run
rescue Interrupt
  puts
end
