# AREA512 compatibility layer for Family mruby (mruby engine only).
#
# AREA512 (https://github.com/engneer-hamachan/area512, MIT) is a PicoRuby
# OS for the M5Stack Cardputer. Its apps run their own loop: draw, then
# block in STDIN.getch until a key comes. This file gives such an app the
# AREA512 Ruby API on top of an FmrbApp window, so the app's sources run
# as they are.
#
# A game ships as a directory with the original .rb files, the original
# main.manifest and a tiny <id>.app.rb:
#
#   require "/app/usr/area512_runner/area512"
#   class Area512Bomb < Area512App
#   end
#
# Area512App reads main.manifest next to that .app.rb and loads the listed
# files in order (".mrb" names are read as ".rb": compiled files are not
# shipped). The last file ends with `Game.new.run`, which never returns
# until the game quits, so the loading runs in a Task of its own; the
# app's main loop keeps turning, takes keys and hands them to getch.
#
# Drawing: AREA512 draws on a 240x135 screen in RGB888. Here the screen is
# a 240x135 area centred in the window, and every colour is cut to RGB332
# (FmrbGfx.rgb_to_332). efont sizes are mapped to the nearest :ja size.
#
# Files: SD's root is /home/area512 on the device (SD.write("/data/x")
# writes /home/area512/data/x).

module Area512
  SCREEN_W = 240
  SCREEN_H = 135
  SD_ROOT = "/home/area512"

  # Raised in the game's task when the window has gone, so the game's own
  # loop unwinds. Not a StandardError: a bare `rescue` in a game must not
  # swallow it.
  class Quit < Exception
  end

  @app = nil
  @font = 0
  @colors = {}

  def self.app
    @app
  end

  def self._attach(app)
    @app = app
    @font = 0
  end

  # The window's canvas, or Quit when the window is gone.
  def self.gfx
    a = @app
    raise Quit, "window closed" unless a && a.running?
    g = a.gfx
    raise Quit, "window closed" unless g
    g
  end

  def self.ox
    @app ? @app.a512_ox : 0
  end

  def self.oy
    @app ? @app.a512_oy : 0
  end

  # RGB888 -> RGB332, cached. 0x01 is the colour key that is drawn as
  # see-through, so it is pushed to black.
  def self.color(rgb)
    c = @colors[rgb]
    return c if c
    c = FmrbGfx.rgb_to_332((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF)
    c = 0 if c == 1
    @colors[rgb] = c
    c
  end

  # efont 10/12/14/16/24 -> :ja 8/12/16 (Retro stops at 12; set_font picks
  # the nearest face the machine has).
  def self.font(size)
    s = 12
    s = 8 if size <= 10
    s = 16 if size >= 16
    return if s == @font
    gfx.set_font(:ja, s)
    @font = s
  end

  def self.getch
    a = @app
    raise Quit, "no window" unless a
    a.a512_getch
  end

  def self.read_nonblock
    a = @app
    raise Quit, "no window" unless a
    a.a512_read_nonblock
  end

  # Drawing primitives shared by Sprite and BandedSprite. (dx, dy) is where
  # the sprite's (0, 0) lands on the 240x135 screen.
  module Draw
    def fill(color)
      fill_rect(0, 0, @w, @h, color)
    end

    def pixel(x, y, color)
      _op([:fill_rect, x, y, 1, 1, color])
    end

    def line(x0, y0, x1, y1, color)
      _op([:draw_line, x0, y0, x1, y1, color])
    end

    def rect(x, y, w, h, color)
      _op([:draw_rect, x, y, w, h, color])
    end

    def fill_rect(x, y, w, h, color)
      _op([:fill_rect, x, y, w, h, color])
    end

    def circle(x, y, r, color)
      _op([:draw_circle, x, y, r, color])
    end

    def fill_circle(x, y, r, color)
      _op([:fill_circle, x, y, r, color])
    end

    def text(x, y, str, color)
      _op([:text, x, y, str.to_s, color])
    end

    def width
      @w
    end

    def height
      @h
    end

    def delete
      @ops = nil
      nil
    end

    # Run one drawing command on the screen with its origin at (dx, dy).
    def _run(op, dx, dy)
      g = Area512.gfx
      kind = op[0]
      if kind == :text
        Area512.font(@font_size)
        g.draw_text(op[1] + dx, op[2] + dy, op[3], Area512.color(op[4]))
      elsif kind == :fill_rect
        g.fill_rect(op[1] + dx, op[2] + dy, op[3], op[4], Area512.color(op[5]))
      elsif kind == :draw_rect
        g.draw_rect(op[1] + dx, op[2] + dy, op[3], op[4], Area512.color(op[5]))
      elsif kind == :draw_line
        g.draw_line(op[1] + dx, op[2] + dy, op[3] + dx, op[4] + dy, Area512.color(op[5]))
      elsif kind == :draw_circle
        g.draw_circle(op[1] + dx, op[2] + dy, op[3], Area512.color(op[4]))
      elsif kind == :fill_circle
        g.fill_circle(op[1] + dx, op[2] + dy, op[3], Area512.color(op[4]))
      end
    end
  end
end

# Every name an AREA512 app requires is already here; mark them loaded so
# `require` returns false instead of searching the file system.
["area512-sprite", "area512-widget", "area512-sdfat", "area512-display",
 "area512-dot", "area512", "rng", "io/console", "machine", "sandbox",
 "gpio", "i2c", "spi"].each do |n|
  $LOADED_FEATURES << n unless $LOADED_FEATURES.include?(n)
end

class Display
  def self.width
    Area512::SCREEN_W
  end

  def self.height
    Area512::SCREEN_H
  end

  def self.screen_width
    Area512::SCREEN_W
  end

  def self.screen_height
    Area512::SCREEN_H
  end

  def self.full_screen
    nil
  end

  def self.fill_screen(color)
    a = Area512.app
    return nil unless a && a.running? && a.gfx
    g = a.gfx
    g.fill_rect(Area512.ox, Area512.oy, Area512::SCREEN_W, Area512::SCREEN_H, Area512.color(color))
    g.present
    nil
  end

  def self.brightness=(v)
    v
  end

  def self.console
    nil
  end
end

# An off-screen sprite. The commands are kept and drawn at push time, at
# the place push names (no pixel buffer: the canvas is the window's).
class Sprite
  include Area512::Draw

  def initialize(w, h, font_size = 12)
    @w = w
    @h = h
    @font_size = font_size
    @ops = []
  end

  def _op(op)
    if op[0] == :fill_rect && op[1] <= 0 && op[2] <= 0 &&
       op[1] + op[3] >= @w && op[2] + op[4] >= @h
      @ops = []   # a fill of the whole sprite hides everything before it
    end
    @ops << op if @ops
    self
  end

  def push(x, y, transparent = nil)
    return self unless @ops
    tc = transparent
    dx = Area512.ox + x
    dy = Area512.oy + y
    i = 0
    n = @ops.size
    while i < n
      op = @ops[i]
      # The transparent colour is not drawn (approximation: per command,
      # not per pixel).
      col = op[op.size - 1]
      _run(op, dx, dy) unless tc && col == tc
      i += 1
    end
    Area512.gfx.present
    self
  end
end

# AREA512 draws the screen one band of rows at a time to save RAM:
#   while sp.draw; render; end
# Here the canvas holds the whole screen, so there is a single band: the
# first draw opens it (true), the second presents it (false).
class BandedSprite
  include Area512::Draw

  def initialize(font_size = 12)
    @w = Area512::SCREEN_W
    @h = Area512::SCREEN_H
    @font_size = font_size
    @open = false
  end

  def _op(op)
    _run(op, Area512.ox, Area512.oy)
    self
  end

  def draw
    if @open
      @open = false
      Area512.gfx.present
      return false
    end
    @open = true
    true
  end

  def region_top
    0
  end

  def region_bottom
    @h
  end

  def delete
    nil
  end
end

# The theme and the fixed colours of AREA512's widgets, with AREA512's
# default values (its /etc/theme). The rest of Widget comes later.
class Widget
  def self.bg; 0x000000; end
  def self.amber; 0xF5972D; end
  def self.dim; 0xCFA45F; end
  def self.gold; 0xFFD966; end
  def self.dark; 0x241604; end

  def self.theme_background; 0x000000; end
  def self.theme_text; 0xCFA45F; end
  def self.theme_emphasis; 0xEC5E00; end
  def self.theme_border; 0xF5972D; end
  def self.theme_selected; 0xFFD966; end
  def self.theme_box; 0x241604; end

  def self.char_width; 6; end
  def self.row_height; 16; end
end

# The keyboard, as AREA512's io/console has it.
class Area512Console
  def getch
    Area512.getch
  end

  def raw
    yield self
  end

  def raw!
    self
  end

  def cooked
    yield self
  end

  def cooked!
    self
  end

  def echo?
    false
  end

  def echo=(mode)
    mode
  end

  def read_nonblock(maxlen, outbuf = nil)
    s = String.new
    while s.length < maxlen
      c = Area512.read_nonblock
      break unless c
      s << c
    end
    if outbuf
      outbuf.replace(s)
      return outbuf
    end
    s.empty? ? nil : s
  end
end

if Object.const_defined?(:STDIN)
  # Keep the object, give it the console methods.
  stdin = ::STDIN
  def stdin.getch; Area512.getch; end
  def stdin.raw; yield self; end
  def stdin.raw!; self; end
  def stdin.cooked; yield self; end
  def stdin.cooked!; self; end
  def stdin.echo?; false; end
  def stdin.echo=(mode); mode; end
  def stdin.read_nonblock(maxlen, outbuf = nil)
    Area512Console.new.read_nonblock(maxlen, outbuf)
  end
else
  STDIN = Area512Console.new
end
$stdin = ::STDIN

module RNG
  unless respond_to?(:uuid)
    def self.uuid
      h = "0123456789abcdef"
      s = String.new
      i = 0
      while i < 32
        s << "-" if i == 8 || i == 12 || i == 16 || i == 20
        v = RNG.random_int & 15
        v = 4 if i == 12
        v = (v & 3) | 8 if i == 16
        s << h[v]
        i += 1
      end
      s
    end
  end
end

# The microSD card, rooted at Area512::SD_ROOT.
module SD
  def self._path(path)
    p = path.to_s
    p = "/" + p unless p.start_with?("/")
    Area512::SD_ROOT + p
  end

  def self._mkdirs(dir)
    parts = dir.split("/")
    cur = ""
    i = 0
    while i < parts.size
      part = parts[i]
      i += 1
      next if part.empty?
      cur = cur + "/" + part
      ::Dir.mkdir(cur) unless ::Dir.exist?(cur)
    end
  end

  def self.mount
    _mkdirs(Area512::SD_ROOT)
    true
  end

  def self.unmount
    nil
  end

  def self.exist?(path)
    ::File.exist?(_path(path))
  end

  def self.read(path)
    p = _path(path)
    raise RuntimeError, "SD.read: #{path} not found" unless ::File.exist?(p)
    ::File.open(p, "r") { |f| f.read } || ""
  end

  def self.write(path, content)
    p = _path(path)
    i = p.rindex("/")
    _mkdirs(p[0, i]) if i && i > 0
    s = content.to_s
    ::File.open(p, "w") { |f| f.write(s) }
    s.bytesize
  end
end

# The window an AREA512 app runs in. A game's .app.rb only names a subclass.
class Area512App < FmrbApp
  attr_reader :a512_ox, :a512_oy

  BG = 0x00

  def on_create
    Area512._attach(self)
    @a512_keys = []
    @a512_waiting = false
    @a512_ox = (@user_area_width - Area512::SCREEN_W) / 2
    @a512_oy = (@user_area_height - Area512::SCREEN_H) / 2
    @a512_ox = 0 if @a512_ox < 0
    @a512_oy = 0 if @a512_oy < 0
    clear_user_area(BG)
    @gfx.set_font(:ja, 12)
    @gfx.present
    me = self
    @a512_task = Task.new(name: "area512", priority: 100) do
      me.a512_run
    end
  end

  # The directory of this app's .app.rb, where the game's files are.
  def a512_dir
    path = FmrbApp.script_path.to_s
    i = path.rindex("/")
    i ? path[0, i] : "."
  end

  # main.manifest, one file per line; .mrb read as .rb.
  def a512_files(dir)
    files = []
    src = ::File.open(dir + "/main.manifest", "r") { |f| f.read } || ""
    lines = src.split("\n")
    i = 0
    while i < lines.size
      name = lines[i].strip
      i += 1
      next if name.empty? || name.start_with?("#")
      name = name[0, name.length - 4] + ".rb" if name.end_with?(".mrb")
      files << dir + "/" + name
    end
    files
  end

  # What Kernel#load does (a Sandbox task on the same VM, waited for), but
  # with the file closed before the code runs: the last file runs the whole
  # game, and Kernel#load would hold it open until the game ends.
  def a512_load(path)
    src = ::File.open(path, "r") { |f| f.read }
    raise LoadError, "cannot load such file -- #{path}" unless src
    sb = Sandbox.new("area512")
    begin
      raise RuntimeError, "#{path}: compile failed" unless sb.compile(src, filename: path)
      sb.execute
      sb.wait(timeout: nil)
      err = sb.error
      raise err if err
    ensure
      sb.terminate
    end
  end

  def a512_run
    dir = a512_dir
    begin
      files = a512_files(dir)
      i = 0
      while i < files.size
        Log.info("area512: load #{files[i]}")
        a512_load(files[i])
        i += 1
      end
    rescue Area512::Quit
      return
    rescue => e
      Log.error("area512: #{e.class}: #{e.message}")
      a512_show_error(e)
    end
    stop if running?
  end

  def a512_show_error(e)
    return unless running? && @gfx
    clear_user_area(BG)
    @gfx.set_font(:ja, 12)
    @gfx.draw_text(4, 4, "AREA512 app stopped:", FmrbGfx::RED)
    msg = "#{e.class}: #{e.message}"
    y = 20
    while !msg.empty? && y < @user_area_height - 24
      @gfx.draw_text(4, y, msg[0, 38], FmrbGfx::WHITE)
      msg = msg[38, msg.length] || ""
      y += 14
    end
    @gfx.draw_text(4, @user_area_height - 16, "Press a key to close.", FmrbGfx::WHITE)
    @gfx.present
    a512_getch
  rescue Area512::Quit
    nil
  end

  # Wait for a key. The game's task sleeps in steps of one scheduler tick;
  # on_update comes round again soon after a key arrives.
  def a512_getch
    while @a512_keys.empty?
      raise Area512::Quit, "window closed" unless running?
      @a512_waiting = true
      sleep_ms 5
    end
    @a512_waiting = false
    @a512_keys.shift
  end

  def a512_read_nonblock
    @a512_keys.shift
  end

  def a512_queue(s)
    @a512_keys << s
    request_early_update
  end

  def on_event(ev)
    return unless ev[:type] == :key_down
    c = ev[:character] || 0
    if c > 0 && c < 0x80
      c = 13 if c == 10
      a512_queue(c.chr)
    elsif c >= 0x80
      a512_queue(c.chr)   # one byte of a UTF-8 character
    end
  end

  def on_update
    # The game's task only runs when this loop yields. While it is busy
    # (drawing, thinking), come back at once; while it waits for a key,
    # check every frame.
    return 1 unless @a512_waiting
    return 5 unless @a512_keys.empty?
    50
  end

  def on_destroy
    Area512._attach(nil)
  end
end
