#!/usr/bin/env ruby
# frozen_string_literal: true

# A smoke test of tools/mcp_server.rb over its real stdio: JSON-RPC in,
# JSON-RPC out, the way Claude Code talks to it.
#
#   ruby tools/mcp_smoke.rb [--keep]
#
# Runs initialize, tools/list, then runtime_up -> validate -> app_run
# (apps/hello_store) -> screenshot -> input (a click in its window) ->
# screenshot -> screenshot cut out to a file -> app_ps -> app_kill -> log ->
# runtime_up at the other screen sizes (3.3.0 and later) -> runtime_down. --keep leaves
# the runtime running at the end. Needs docker; the first run builds the
# image (a minute or two).
#
# With FMRB_SMOKE_DEVICE=<name> (a device registered with device_add) it
# also sends apps/hello_store to that board, starts it, looks, clicks,
# stops it and removes it again. Without it the device steps are skipped.

require "base64"
require "fileutils"
require "json"
require "open3"
require_relative "fmrb_dev/runtime"

ROOT = File.expand_path("..", __dir__)
keep = ARGV.include?("--keep")

class Client
  def initialize
    @in, @out, err, @wait = Open3.popen3("ruby", File.join(ROOT, "tools", "mcp_server.rb"), chdir: ROOT)
    @err_thr = Thread.new { err.each_line { |l| warn "  [server] #{l}" } }
    @id = 0
  end

  def request(method, params = {})
    @id += 1
    @in.write(JSON.generate(jsonrpc: "2.0", id: @id, method: method, params: params) + "\n")
    @in.flush
    line = @out.gets or raise "the server closed its stdout"
    msg = JSON.parse(line)
    raise "id #{msg['id']} != #{@id}" unless msg["id"] == @id
    raise "JSON-RPC error: #{msg['error']}" if msg["error"]
    msg["result"]
  end

  def notify(method)
    @in.write(JSON.generate(jsonrpc: "2.0", method: method) + "\n")
    @in.flush
  end

  def call(name, args = {})
    t = Time.now
    r = request("tools/call", name: name, arguments: args)
    texts = r["content"].select { |c| c["type"] == "text" }.map { |c| c["text"] }
    images = r["content"].select { |c| c["type"] == "image" }.map { |c| Base64.decode64(c["data"]) }
    [r["isError"], texts.join("\n"), images, Time.now - t]
  end

  def close
    @in.close
    @wait.value
  end
end

$failures = 0
def check(what, ok, detail = nil)
  puts "#{ok ? 'ok  ' : 'FAIL'} #{what}#{detail ? " -- #{detail}" : ''}"
  $failures += 1 unless ok
end

def json(text)
  JSON.parse(text)
rescue JSON::ParserError
  {}
end

def png_size(bytes)
  return nil unless bytes&.start_with?("\x89PNG".b)
  bytes.byteslice(16, 8).unpack("NN")
end

c = Client.new
init = c.request("initialize", protocolVersion: "2025-06-18", capabilities: {},
                               clientInfo: { name: "mcp_smoke", version: "0" })
c.notify("notifications/initialized")
check "initialize", init.dig("serverInfo", "name") == "fmrb-apps", init["protocolVersion"]
names = c.request("tools/list")["tools"].map { |t| t["name"] }
want = %w[runtime_up runtime_down app_run app_ps app_kill screenshot input log validate
          device_add device_list device_push device_run device_screenshot device_input]
check "tools/list", (want - names).empty?, names.join(" ")

err, text, imgs, dt = c.call("runtime_up")
check "runtime_up", !err && png_size(imgs[0]), format("%.1f s %s", dt, json(text).slice("reused", "built", "build_seconds", "boot_seconds"))

err, text, = c.call("validate", app: "hello_store")
check "validate hello_store", !err && json(text)["ok"] == true, (text[0, 300] unless json(text)["ok"])
err, text, = c.call("validate", app: "no_such_app")
check "validate refuses a missing app", err == true, json(text)["error"]

err, text, imgs, dt = c.call("app_run", app: "hello_store")
run = json(text)
pid = run["pid"]
check "app_run hello_store", !err && pid.is_a?(Integer) && run["running"] && png_size(imgs[0]),
      format("pid %s, %.1f s, errors %d", pid.inspect, dt, Array(run["errors"]).size)
before = imgs[0]

# The window opens near the top left of the desktop; its text area is about
# 40 px in and 40 px down from there. A click anywhere inside counts.
err, text, = c.call("input", commands: "click 100 110 sleep 200 click 100 110")
check "input", !err, text.lines.first.to_s.strip
sleep 0.5
err, _text, imgs, = c.call("screenshot")
check "screenshot after the clicks differs", !err && imgs[0] && imgs[0] != before
File.binwrite(File.join(ROOT, ".work", "smoke_after_click.png"), imgs[0]) if imgs[0]

# The store picture: a rectangle cut out to a file inside the checkout.
crop_out = File.join(".work", "smoke_crop.png")
File.delete(File.join(ROOT, crop_out)) if File.exist?(File.join(ROOT, crop_out))
err, text, imgs, = c.call("screenshot", x: 10, y: 20, w: 120, h: 80, out: crop_out)
written = File.join(ROOT, crop_out)
check "screenshot cuts out to a file", !err && png_size(imgs[0]) == [120, 80] && File.exist?(written) &&
                                       png_size(File.binread(written)) == [120, 80], text.gsub(/\s+/, " ")[0, 200]

err, text, = c.call("app_ps")
apps = json(text)["apps"] || []
check "app_ps lists it", !err && apps.any? { |a| a["pid"] == pid }, apps.map { |a| "#{a['pid']}:#{a['name']}" }.join(" ")

err, text, = c.call("app_kill", pid: 0)
check "app_kill refuses the kernel", err == true
err, text, = c.call("app_kill", pid: pid)
check "app_kill", !err, text.gsub(/\s+/, " ")

err, text, = c.call("log", lines: 20, grep: "Hello Store")
check "log", !err && text.include?("Hello Store")

device = ENV["FMRB_SMOKE_DEVICE"].to_s
if device.empty?
  puts "skip device steps (set FMRB_SMOKE_DEVICE to a device registered with device_add)"
else
  # A throwaway copy of hello_store under its own id, so a hello_store the
  # user installed from the store is never touched.
  sdir = File.join(ROOT, ".work", "smoke_device", "fmrb_smoke")
  FileUtils.rm_rf(sdir)
  FileUtils.mkdir_p(sdir)
  hs = File.join(ROOT, "apps", "hello_store")
  File.write(File.join(sdir, "fmrb_smoke.app.rb"), File.read(File.join(hs, "hello_store.app.rb")))
  File.write(File.join(sdir, "fmrb_smoke.app.toml"),
             File.read(File.join(hs, "hello_store.app.toml")).sub(/^app_id\s*=.*$/, 'app_id = "fmrb_smoke"')
                 .sub(/^app_screen_name\s*=.*$/, 'app_screen_name = "fmrb smoke"'))
  FileUtils.cp(File.join(hs, "hello_store.png"), File.join(sdir, "fmrb_smoke.png"))
  sapp = ".work/smoke_device/fmrb_smoke"
  err, text, = c.call("device_push", app: sapp, device: device)
  check "device_push (a copy of hello_store)", !err, text.gsub(/\s+/, " ")[0, 200]
  err, text, = c.call("device_run", action: "launch", app: sapp, device: device)
  dpid = json(text)["pid"]
  check "device_run launch", !err && dpid.is_a?(Integer), text.gsub(/\s+/, " ")[0, 200]
  sleep 1.5
  err, text, imgs, = c.call("device_screenshot", device: device)
  check "device_screenshot", !err && imgs[0]&.start_with?("\xFF\xD8".b), json(text)["screen"]
  err, text, = c.call("device_input", commands: "move 200 120", device: device)
  check "device_input", !err, text.gsub(/\s+/, " ")[0, 120]
  err, text, = c.call("device_run", action: "ps", device: device)
  check "device_run ps lists it", !err && (json(text)["apps"] || []).any? { |a| a["pid"] == dpid }
  err, text, = c.call("device_run", action: "remove", app: sapp, device: device)
  check "device_run remove", !err && json(text)["removed"] == true, text.gsub(/\s+/, " ")[0, 200]
end

# The screen sizes: 320x240 restarts the runtime at that size, and asking
# again without a size keeps it. Releases before 3.3.0 show 426x240 only
# and must refuse; the leg is skipped there after checking the refusal.
version = FmrbDev::Config.new(ROOT).version
if Gem::Version.new(version) < Gem::Version.new("3.3.0")
  err, text, = c.call("runtime_up", screen: "320x240")
  check "runtime_up refuses 320x240 on #{version}", err == true && text.include?("3.3.0"), json(text)["error"]
  puts "skip the screen size leg (runtime/release.env is #{version}; sizes need 3.3.0)"
else
  err, text, imgs, dt = c.call("runtime_up", screen: "320x240")
  r = json(text)
  check "runtime_up screen 320x240 restarts", !err && r["screen"] == "320x240" && r["restarted"] &&
                                              png_size(imgs[0]) == [320, 240], format("%.1f s %s", dt, r["restarted"])
  err, text, imgs, = c.call("runtime_up")
  r = json(text)
  check "runtime_up without screen keeps 320x240", !err && r["reused"] && r["screen"] == "320x240" &&
                                                   png_size(imgs[0]) == [320, 240]
  err, text, imgs, dt = c.call("runtime_up", screen: "640x360")
  r = json(text)
  check "runtime_up screen 640x360", !err && r["screen"] == "640x360" && png_size(imgs[0]) == [640, 360],
        format("%.1f s", dt)
  err, text, imgs, = c.call("runtime_up", screen: "426x240")
  check "runtime_up back to 426x240", !err && json(text)["screen"] == "426x240" && png_size(imgs[0]) == [426, 240]
end
err, text, = c.call("runtime_up", screen: "800x480")
check "runtime_up refuses 800x480", err == true, json(text)["error"]

if keep
  puts "kept the runtime running (--keep)"
else
  err, text, = c.call("runtime_down")
  check "runtime_down", !err && json(text)["stopped"] == true
end
c.close
puts $failures.zero? ? "mcp_smoke: all passed" : "mcp_smoke: #{$failures} failed"
exit($failures.zero? ? 0 : 1)
