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
# The heavy part of the API is in the firmware, in C (the
# picoruby-fmrb-area512 gem of Family mruby, written from AREA512's own C):
# Widget, WidgetList, WidgetTextView, Dot, the drawing methods of the
# sprites (Area512::Draw), the colours and the faces. FmrbApp._area512_native
# defines them in this VM. The gem keeps one set of state, so one AREA512
# app runs at a time; a firmware without the gem, or a second AREA512 app,
# gets a window that says why.
#
# This file is the rest that every AREA512 app uses (Display, BandedSprite,
# the keys, reading the app's files). What some apps use lives in files of
# its own next to it (a512_*.rb), read when an app needs them: when it
# requires their AREA512 name, or on the first call to one of the classes
# without that require (on AREA512 they are always there; see the stubs
# below). a512_keys.rb has the parts that wait for keys (the modals, the
# dot editor), which cannot wait in C: the keys come to this VM's loop.
#
# Memory: every method written in Ruby costs about 2 KB of the VM pool
# (64-bit sim; the compiled method stays), and every file read about 6 KB
# more, so this file is kept short, and a method that only gives a value
# back is an attr_reader (no compiled code).
#
# Drawing: AREA512 draws on a 240x135 screen in RGB888. Here the screen is
# a 240x135 area centred in the window, and every colour is cut to RGB332.
# efont sizes are drawn in :ja faces (the firmware's Area512.font_key):
# 10 in 10, 12 in 12, 14 in 12, 16 in 16 and 24 in 12 at text size 2
# (efont 14 and 24 are not carried whole). A Sprite keeps its pixels
# in a sprite image on the graphics side.
#
# Files: AREA512's card is the root of its file system; here that root is
# /home/area512 (SD.write("/data/x") and File.open("/data/x", "w") both
# write /home/area512/data/x; a512_fs.rb does File and Dir).
#
# Where an app comes from: the directory of the .app.rb that names a
# subclass (a store entry), or, for the host app (area512_host.app.rb, which
# the launcher and the File Manager start), the folder handed to it.

module Area512
  SCREEN_W = 240
  SCREEN_H = 135
  SD_ROOT = "/home/area512"
  # where area512_runner is (FmrbApp.app_dir_of; firmware before it has none: /app/usr)
  LIB_DIR = (FmrbApp.respond_to?(:app_dir_of) && FmrbApp.app_dir_of("area512_runner")) || "/app/usr/area512_runner"
  FIRMWARE = "Family mruby 3.3.0"

  # The AREA512 names an app requires, and the file that answers each.
  # nil: nothing to read (in this file, in the firmware already, or a HW
  # class that is not carried over).
  FEATURES = {
    "area512-sdfat" => "a512_sdfat",
    "area512-quaternary-sprite" => "a512_quaternary",
    "area512-dot" => nil, "area512-sprite" => nil, "area512-display" => nil,
    "area512-widget" => nil, "area512" => nil, "io/console" => nil,
    "rng" => nil, "machine" => nil, "sandbox" => nil, "gpio" => nil,
    "i2c" => nil, "spi" => nil
  }
  # What a512_keys.rb defines on Widget and Dot.
  KEY_METHODS = ["read_key", "input", "confirm", "dialog", "menu", "alert", "edit"]
  # Files that need others first.
  NEEDS = { "a512_quaternary" => "a512_sprite" }

  # Raised in the game's task when the window has gone, so the game's own
  # loop unwinds. Not a StandardError: a bare `rescue` in a game must not
  # swallow it.
  class Quit < Exception
  end

  @loaded = {}

  # The firmware's part (see above), taken for this VM. nil when it is
  # there; otherwise what to tell the user.
  @native_error = begin
    if FmrbApp.respond_to?(:_area512_native)
      FmrbApp._area512_native
      nil
    else
      "This AREA512 app needs #{FIRMWARE} or later (its firmware has no AREA512 gem)."
    end
  rescue => e
    e.message
  end

  # app, ox, oy: the window and where the 240x135 screen's (0, 0) is in
  # it (set by _attach, in the firmware).
  class << self
    attr_reader :app, :ox, :oy, :native_error
  end

  # Read one Ruby file into this VM: a Sandbox task on the same VM, waited
  # for. The file is closed before its code runs (Kernel#load would hold it
  # open until the code ends, and a game's last file runs the whole game).
  #
  # The layer's own files (lean = true) are compiled without their local
  # variable names and without a file name (no line numbers kept); an app's
  # files keep their name, for its error messages.
  def self.load_source(path, lean = false)
    raise LoadError, "cannot load such file -- #{path}" unless exist?(path)
    src = read(path)
    # An app that uses File or Dir gets AREA512's paths for them.
    unless lean
      need("a512_fs") if src.include?("File.") || src.include?("Dir.")
      # A method the app defines at the top level is Object's, so Widget and
      # Dot have it too and their stub (method_missing) is never asked:
      # Widget.read_key would run the app's own read_key. Such an app gets
      # the key-waiting methods now. (AREA512's apps define read_key so.)
      unless loaded?("a512_keys")
        i = 0
        while i < KEY_METHODS.size
          if src.include?("def " + KEY_METHODS[i])
            need("a512_keys")
            break
          end
          i += 1
        end
      end
    end
    sb = Sandbox.new("area512")
    begin
      ok = lean ? sb.compile(src, remove_lv: true) : sb.compile(src, filename: path)
      raise RuntimeError, "#{path}: compile failed" unless ok
      src = nil
      sb.execute
      sb.wait(timeout: nil)
      err = sb.error
      raise err if err
    ensure
      sb.terminate
    end
    true
  end

  # Read one file of this layer (a512_*.rb) once. True when it was read now.
  def self.need(name)
    return false if @loaded[name]
    d = NEEDS[name]
    need(d) if d
    @loaded[name] = true
    load_source(LIB_DIR + "/" + name + ".rb", true)
  end

  # The FM path for an AREA512 path: an absolute path is on AREA512's card,
  # so it goes under SD_ROOT. A path already there, one under /app/, /sd/ or
  # /mnt/sd/ (AREA512 has none of them; a store app may be on the SD card,
  # /mnt/sd/app/usr/<id>) and a relative one stay as they are.
  def self.path(p)
    s = p.to_s
    return s unless s.start_with?("/")
    r = SD_ROOT
    return s if s == r || s.start_with?(r + "/") || s.start_with?("/app/") || s.start_with?("/sd/") || s.start_with?("/mnt/sd/")
    s == "/" ? r : r + s
  end

  # A whole file, read past a512_fs.rb's mapping (the layer's own paths are
  # this machine's).
  def self.read(path)
    f = ::File.respond_to?(:_fm_new) ? ::File._fm_new(path, "r") : ::File.new(path, "r")
    begin
      f.read || ""
    ensure
      f.close
    end
  end

  def self.exist?(path)
    ::File.respond_to?(:_fm_exist?) ? ::File._fm_exist?(path) : ::File.exist?(path)
  end

  def self.directory?(path)
    ::File.respond_to?(:_fm_directory?) ? ::File._fm_directory?(path) : ::File.directory?(path)
  end

  # Area512.run_next(path): run this app (a folder or a .rb/.mrb, AREA512's
  # path) when the current one returns, in the same window and VM, as
  # AREA512 does; "" cancels.
  def self.run_next(path)
    s = path.to_s
    @next = s.empty? ? nil : self.path(s)
    nil
  end

  def self.take_next
    n = @next
    @next = nil
    n
  end

  def self.loaded?(name)
    @loaded[name] ? true : false
  end

  # The window's canvas, or Quit when the window is gone.
  def self.gfx
    a = @app
    raise Quit, "window closed" unless a && a.running?
    g = a.gfx
    raise Quit, "window closed" unless g
    g
  end

  # A key (a one-byte String). ms: wait at most that long and give nil
  # (0: do not wait).
  def self.getch(ms = nil)
    a = @app
    raise Quit, "no window" unless a
    a.a512_getch(ms)
  end

  # On AREA512 every class of the API is there without a require. Here the
  # ones not in this file or the firmware are stubs until their file is
  # read: the first class method called (new for the sprites) reads the
  # file, which takes the stub's place, and the call is made again.
  # (Object.const_missing cannot do this: it is called from C, where the
  # Sandbox that reads the file never gets to run.)
  def self.stub(file, recv, name, args)
    raise NoMethodError, "undefined method '#{name}' for #{recv}" if loaded?(file)
    need(file)
    recv.__send__(name, *args)
  end
end

# The AREA512 names an app requires are answered by this layer; any other
# name goes to the usual require.
module Kernel
  alias_method :_a512_require, :require

  def require(name)
    if Area512::FEATURES.key?(name)
      f = Area512::FEATURES[name]
      return f ? Area512.need(f) : false
    end
    _a512_require(name)
  end
end

class Display
  # There is no text console and the app is always in a window, so
  # full_screen and console do nothing (nil); brightness= is taken and
  # dropped (the backlight is the system's).
  class << self
    attr_reader :width, :height, :screen_width, :screen_height,
                :full_screen, :console
    attr_writer :brightness
  end
  @width = @screen_width = Area512::SCREEN_W
  @height = @screen_height = Area512::SCREEN_H

  def self.fill_screen(color)
    a = Area512.app
    return nil unless a && a.running? && a.gfx
    g = a.gfx
    g.fill_rect(Area512.ox, Area512.oy, Area512::SCREEN_W, Area512::SCREEN_H, Area512.color(color))
    g.present
    nil
  end
end

# AREA512 draws the screen one band of rows at a time to save RAM:
#   while sp.draw; render; end
# Here the canvas holds the whole screen, so there is a single band: the
# first draw opens it (true), the second presents it (false). It draws
# straight on the window; the drawing methods are the firmware's
# (Area512::Draw).
class BandedSprite
  def initialize(font_size = 12)
    Area512.font_key(font_size)   # checks the size
    @width = Area512::SCREEN_W
    @height = Area512::SCREEN_H
    @dx = Area512.ox
    @dy = Area512.oy
    @_font_size = font_size
    @open = false
  end

  def draw
    if @open
      @open = false
      Area512.gfx.present
      return false
    end
    Area512.font(nil)
    @open = true
    true
  end

  def region_top
    0
  end

  def region_bottom
    @height
  end

  def delete
    nil
  end
end

# Widget and Dot are the firmware's; what of them waits for keys is in
# a512_keys.rb, read on the first call to one of those.
class Widget
  def self.method_missing(name, *args)
    Area512.stub("a512_keys", self, name, args)
  end
end

class Dot
  def self.method_missing(name, *args)
    Area512.stub("a512_keys", self, name, args)
  end
end

class Sprite
  def self.new(*args)
    Area512.stub("a512_sprite", self, :new, args)
  end
end

module SD
  def self.method_missing(name, *args)
    Area512.stub("a512_sdfat", self, name, args)
  end
end

# IO's class methods of AREA512's io-console (get_cursor_position,
# wait_terminal, clear_screen) and the Sandbox methods AREA512 adds are in
# files of their own, read on the first call.
class IO
  def self.method_missing(name, *args)
    Area512.stub("a512_io", self, name, args)
  end
end

class Sandbox
  def method_missing(name, *args)
    Area512.stub("a512_sandbox", self, name, args)
  end
end

# The palette index constants are asked for before any call, so they are
# here rather than in the file.
class QuaternarySprite
  BACKGROUND_COLOR_INDEX = 0
  TEXT_COLOR_INDEX = 1
  EMPHASIS_COLOR_INDEX = 2
  BORDER_COLOR_INDEX = 3
  SELECTED_COLOR_INDEX = 4
  BOX_COLOR_INDEX = 5

  def self.new(*args)
    Area512.stub("a512_quaternary", self, :new, args)
  end
end

# The keyboard, as AREA512's io/console has it: STDIN (an IO already) gets
# the console methods.
stdin = ::STDIN
def stdin.getch; Area512.getch; end
def stdin.raw; yield self; end
def stdin.raw!; self; end
def stdin.cooked; yield self; end
def stdin.cooked!; self; end
def stdin.echo?; false; end
class << stdin
  attr_writer :echo   # taken; echo? stays false
end
def stdin.read_nonblock(maxlen, outbuf = nil)
  s = String.new
  while s.length < maxlen
    c = Area512.getch(0)
    break unless c
    s << c
  end
  if outbuf
    outbuf.replace(s)
    return outbuf
  end
  s.empty? ? nil : s
end
$stdin = ::STDIN

# Machine: the firmware has all of AREA512's but debug_puts, which writes
# to the debug console there and to the log here.
module Machine
  unless respond_to?(:debug_puts)
    def self.debug_puts(*objects)
      i = 0
      while i < objects.size
        Log.info(objects[i].to_s)
        i += 1
      end
      nil
    end
  end
end

# Machine.get_hwclock raises NotImplementedError on a POSIX build (the sim);
# there the clock is the host's.
if Machine.posix?
  module Machine
    class << self
      alias_method :_a512_get_hwclock, :get_hwclock
    end

    def self.get_hwclock
      _a512_get_hwclock
    rescue NotImplementedError
      [Time.now.to_i, 0]
    end
  end
end

# RNG.uuid is in the firmware; this is for a build without it.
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

# The window an AREA512 app runs in. A game's .app.rb only names a subclass.
class Area512App < FmrbApp
  BG = 0x00

  def on_create
    ox = (@user_area_width - Area512::SCREEN_W) / 2
    oy = (@user_area_height - Area512::SCREEN_H) / 2
    if Area512.native_error
      Area512.instance_variable_set(:@app, self)   # for getch; nothing is drawn
    else
      Area512._attach(self, ox < 0 ? 0 : ox, oy < 0 ? 0 : oy)
    end
    @a512_keys = []
    @a512_waiting = false
    clear_user_area(BG)
    @gfx.set_font(:ja, 12)
    @gfx.present
    me = self
    @a512_task = Task.new(name: "area512", priority: 100) do
      me.a512_run
    end
  end

  # Where this app's files are: a folder, a main.manifest or a .rb (this
  # machine's path). A store entry runs from its own directory; the host
  # app waits for the folder it is handed (Area512Host).
  def a512_source
    path = FmrbApp.script_path.to_s
    i = path.rindex("/")
    i ? path[0, i] : "."
  end

  # Run the app, then what it asked for with Area512.run_next, until there
  # is nothing more. A file that fails is shown in the window until a key,
  # and so is why the firmware's part is not there (Area512.native_error).
  def a512_run
    begin
      raise RuntimeError, Area512.native_error if Area512.native_error
      src = a512_source
      while src
        a512_run_path(src)
        src = Area512.take_next
      end
    rescue Area512::Quit
      return
    rescue Exception => e   # NotImplementedError and other ScriptErrors too
      Log.error("area512: #{e.class}: #{e.message}")
      a512_show_error(Area512.native_error || "#{e.class}: #{e.message}")
    end
    stop if running?
  end

  # Read the files main.manifest lists (one a line, .mrb read as .rb), in
  # order; the last one runs the app. path: a folder, its main.manifest, or
  # one .rb (.mrb) file.
  def a512_run_path(path)
    if path.end_with?(".rb") || path.end_with?(".mrb")
      i = path.rindex("/")
      dir = i ? path[0, i] : "."
      names = [path[i ? i + 1 : 0, path.length]]
    else
      dir = path
      if path.end_with?(".manifest")
        i = path.rindex("/")
        dir = i ? path[0, i] : "."
      end
      mf = dir + "/main.manifest"
      raise RuntimeError, "#{dir}: no main.manifest" unless Area512.exist?(mf)
      names = Area512.read(mf).split("\n")
    end
    i = 0
    while i < names.size
      name = names[i].strip
      i += 1
      next if name.empty? || name.start_with?("#")
      name = name[0, name.length - 4] + ".rb" if name.end_with?(".mrb")
      Log.info("area512: load #{dir}/#{name}")
      Area512.load_source(dir + "/" + name)
    end
  end

  def a512_show_error(msg)
    return unless running? && @gfx
    clear_user_area(BG)
    @gfx.set_text_size(1)
    @gfx.set_font(:ja, 12)
    Area512.font(nil) unless Area512.native_error
    @gfx.draw_text(4, 4, "AREA512 app stopped:", FmrbGfx::RED)
    y = 20
    while !msg.empty? && y < @user_area_height - 24
      @gfx.draw_text(4, y, msg[0, 38], FmrbGfx::WHITE)
      msg = msg[38, msg.length] || ""
      y += 14
    end
    @gfx.draw_text(4, @user_area_height - 16, "Press a key to close.", FmrbGfx::WHITE)
    @gfx.present
    a512_getch(nil)
  rescue Area512::Quit
    nil
  end

  # A key. The game's task sleeps in steps of one scheduler tick; on_update
  # comes round again soon after a key arrives. ms: give nil after that
  # long. The rest of an escape sequence is already queued when its first
  # byte is (one key event queues the whole sequence), so a short wait is
  # enough there.
  def a512_getch(ms)
    left = ms
    while @a512_keys.empty?
      raise Area512::Quit, "window closed" unless running?
      if left
        return nil if left <= 0
        left -= 5
      else
        @a512_waiting = true
      end
      sleep_ms 5
    end
    @a512_waiting = false
    @a512_keys.shift
  end

  # Keys as AREA512's keyboards push them into stdin, one byte per getch:
  # arrows are "\e[A" .. "\e[D" (three getch), Esc "\e", Enter "\r",
  # Backspace "\b", Ctrl+letter the control byte, Alt+key "\e" and the key.
  # Keys AREA512 has no byte for (Delete, Home, F1 ...) are dropped, as there.
  def on_event(ev)
    return unless ev[:type] == :key_down
    sc = ev[:scancode]
    k = @a512_keys
    arrow = nil
    arrow = "A" if sc == FmrbConst::KEY_UP
    arrow = "B" if sc == FmrbConst::KEY_DOWN
    arrow = "C" if sc == FmrbConst::KEY_RIGHT
    arrow = "D" if sc == FmrbConst::KEY_LEFT
    if arrow
      k << "\e" << "[" << arrow
    elsif sc == FmrbConst::KEY_ESC
      k << "\e"
    elsif sc == FmrbConst::KEY_KP_ENTER   # no character of its own: Enter's byte
      k << "\r"
    else
      c = ev[:character] || 0
      return if c <= 0
      c = 13 if c == 10
      mod = ev[:modifier] || 0
      if (mod & FmrbConst::MOD_CTRL) != 0
        l = c | 0x20
        return unless l >= 0x61 && l <= 0x7A
        k << (l & 0x1F).chr
      else
        k << "\e" if (mod & FmrbConst::MOD_ALT) != 0 && c < 0x80
        k << c.chr   # c >= 0x80: one byte of a UTF-8 character
      end
    end
    request_early_update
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
    Area512._attach(nil, 0, 0) unless Area512.native_error
  end
end
