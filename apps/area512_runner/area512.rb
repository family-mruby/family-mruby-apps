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
# This file is the core only. The classes of the API live in files of their
# own next to it (a512_*.rb) and are read when an app needs them: when it
# requires their AREA512 name ('area512-sprite', 'area512-widget',
# 'area512-sdfat'), or on the first call to one of the classes without
# that require (on AREA512 they are always there; see the stubs below).
# Widget is split further and reads a group of its methods on the first
# call to one of them.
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
  LIB_DIR = "/app/usr/area512_runner"

  # The AREA512 names an app requires, and the file that answers each.
  # nil: nothing to read (the class is in the firmware already, or it is a
  # HW class that is not carried over).
  FEATURES = {
    "area512-sprite" => "a512_sprite",
    "area512-display" => "a512_sprite",
    "area512-widget" => "a512_widget",
    "area512-sdfat" => "a512_sdfat",
    "area512" => nil, "area512-dot" => nil, "io/console" => nil,
    "rng" => nil, "machine" => nil, "sandbox" => nil,
    "gpio" => nil, "i2c" => nil, "spi" => nil
  }

  # Raised in the game's task when the window has gone, so the game's own
  # loop unwinds. Not a StandardError: a bare `rescue` in a game must not
  # swallow it.
  class Quit < Exception
  end

  @app = nil
  @font = 0
  @colors = {}
  @font_keys = {}
  @loaded = {}

  def self.app
    @app
  end

  def self._attach(app)
    @app = app
    @font = 0
  end

  # Read one Ruby file into this VM: a Sandbox task on the same VM, waited
  # for. The file is closed before its code runs (Kernel#load would hold it
  # open until the code ends, and a game's last file runs the whole game).
  def self.load_source(path, remove_lv = false)
    src = ::File.open(path, "r") { |f| f.read }
    raise LoadError, "cannot load such file -- #{path}" unless src
    sb = Sandbox.new("area512")
    begin
      raise RuntimeError, "#{path}: compile failed" unless sb.compile(src, remove_lv: remove_lv, filename: path)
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
    @loaded[name] = true
    load_source(LIB_DIR + "/" + name + ".rb", true)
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

  # efont 10/12/14/16/24 -> the :ja face this machine draws (8/12/16;
  # FmrbGfx.resolve_font picks the nearest one it carries).
  def self.font_key(size)
    k = @font_keys[size]
    return k if k
    s = 12
    s = 8 if size <= 10
    s = 16 if size >= 16
    k = FmrbGfx.resolve_font([:ja, s])
    @font_keys[size] = k
    k
  end

  def self.font(size)
    k = font_key(size)
    return if k.equal?(@font)
    gfx.set_font(k[0], k[1])
    @font = k
  end

  # The face is asked for again on the next text (the window's frame and
  # other drawing may change it in between).
  def self.forget_font
    @font = 0
  end

  def self.text_width(str, size)
    k = font_key(size)
    a = @app
    return 0 unless a && a.gfx
    a.gfx.text_width(str, k[0], k[1])
  end

  def self.getch
    a = @app
    raise Quit, "no window" unless a
    a.a512_getch
  end

  # A key within ms, or nil.
  def self.getch_timeout(ms)
    a = @app
    raise Quit, "no window" unless a
    a.a512_getch_timeout(ms)
  end

  def self.read_nonblock
    a = @app
    raise Quit, "no window" unless a
    a.a512_read_nonblock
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

# On AREA512 every class of the API is there without a require. Here each
# is a stub until its file is read: the first class method called (new for
# the sprites and the lists) reads the file, which takes the stub's place,
# and the call is made again. (Object.const_missing cannot do this: it is
# called from C, where the Sandbox that reads the file never gets to run.)
module Area512
  def self.stub_call(file, recv, name, args)
    raise NoMethodError, "undefined method '#{name}' for #{recv}" if loaded?(file)
    need(file)
    recv.__send__(name, *args)
  end

  def self.stub_new(file, klass, args)
    need(file)
    klass.new(*args)
  end
end

class Display
  def self.method_missing(name, *args)
    Area512.stub_call("a512_sprite", self, name, args)
  end
end

class Sprite
  def self.new(*args)
    Area512.stub_new("a512_sprite", self, args)
  end
end

class BandedSprite
  def self.new(*args)
    Area512.stub_new("a512_sprite", self, args)
  end
end

module SD
  def self.method_missing(name, *args)
    Area512.stub_call("a512_sdfat", self, name, args)
  end
end

class Widget
  def self.method_missing(name, *args)
    Area512.stub_call("a512_widget", self, name, args)
  end
end

class WidgetList
  def self.new(*args)
    Area512.stub_new("a512_widget_list", self, args)
  end
end

class WidgetTextView
  def self.new(*args)
    Area512.stub_new("a512_widget_text_view", self, args)
  end
end

# The keyboard, as AREA512's io/console has it: STDIN (an IO already) gets
# the console methods.
module Area512
  def self.read_nonblock_str(maxlen, outbuf)
    s = String.new
    while s.length < maxlen
      c = read_nonblock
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

stdin = ::STDIN
def stdin.getch; Area512.getch; end
def stdin.raw; yield self; end
def stdin.raw!; self; end
def stdin.cooked; yield self; end
def stdin.cooked!; self; end
def stdin.echo?; false; end
def stdin.echo=(mode); mode; end
def stdin.read_nonblock(maxlen, outbuf = nil)
  Area512.read_nonblock_str(maxlen, outbuf)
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

  def a512_run
    dir = a512_dir
    begin
      files = a512_files(dir)
      i = 0
      while i < files.size
        Log.info("area512: load #{files[i]}")
        Area512.load_source(files[i])
        i += 1
      end
    rescue Area512::Quit
      return
    rescue Exception => e   # NotImplementedError and other ScriptErrors too
      Log.error("area512: #{e.class}: #{e.message}")
      a512_show_error(e)
    end
    stop if running?
  end

  def a512_show_error(e)
    return unless running? && @gfx
    clear_user_area(BG)
    @gfx.set_font(:ja, 12)
    Area512.forget_font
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

  # The rest of an escape sequence is already queued when its first byte
  # is (one key event queues the whole sequence), so a short wait is enough.
  def a512_getch_timeout(ms)
    left = ms
    while @a512_keys.empty?
      raise Area512::Quit, "window closed" unless running?
      return nil if left <= 0
      sleep_ms 5
      left -= 5
    end
    @a512_keys.shift
  end

  def a512_read_nonblock
    @a512_keys.shift
  end

  def a512_queue(s)
    @a512_keys << s
    request_early_update
  end

  # Keys as AREA512's keyboards push them into stdin, one byte per getch:
  # arrows are "\e[A" .. "\e[D" (three getch), Esc "\e", Enter "\r",
  # Backspace "\b", Ctrl+letter the control byte, Alt+key "\e" and the key.
  # Keys AREA512 has no byte for (Delete, Home, F1 ...) are dropped, as there.
  def on_event(ev)
    return unless ev[:type] == :key_down
    sc = ev[:scancode]
    arrow = nil
    arrow = "A" if sc == FmrbConst::KEY_UP
    arrow = "B" if sc == FmrbConst::KEY_DOWN
    arrow = "C" if sc == FmrbConst::KEY_RIGHT
    arrow = "D" if sc == FmrbConst::KEY_LEFT
    if arrow
      @a512_keys << "\e"
      @a512_keys << "["
      a512_queue(arrow)
      return
    end
    if sc == FmrbConst::KEY_ESC
      a512_queue("\e")
      return
    end
    c = ev[:character] || 0
    return if c <= 0
    c = 13 if c == 10
    mod = ev[:modifier] || 0
    if (mod & FmrbConst::MOD_CTRL) != 0
      l = c | 0x20
      a512_queue((l & 0x1F).chr) if l >= 0x61 && l <= 0x7A
      return
    end
    @a512_keys << "\e" if (mod & FmrbConst::MOD_ALT) != 0 && c < 0x80
    a512_queue(c.chr)   # c >= 0x80: one byte of a UTF-8 character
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
