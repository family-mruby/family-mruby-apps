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
# This file is the core: what every AREA512 app uses (Display,
# BandedSprite, the theme colours of Widget, the keys). The rest of the API
# lives in files of its own next to it (a512_*.rb), read when an app needs
# them: when it requires their AREA512 name, or on the first call to one of
# the classes without that require (on AREA512 they are always there; see
# the stubs below). Widget is split further and reads a group of its
# methods on the first call to one of them.
#
# Memory: every method written in Ruby costs about 2 KB of the VM pool
# (64-bit sim; the compiled method stays), and every file read about 6 KB
# more, so what all apps load is kept in this one file and kept short, and
# a method that only gives a value back is an attr_reader (no compiled
# code).
#
# Drawing: AREA512 draws on a 240x135 screen in RGB888. Here the screen is
# a 240x135 area centred in the window, and every colour is cut to RGB332
# (FmrbGfx.rgb_to_332). efont sizes are mapped to the nearest :ja size.
# A Sprite keeps its pixels in a sprite image on the graphics side.
#
# Files: SD's root is /home/area512 on the device (SD.write("/data/x")
# writes /home/area512/data/x).

module Area512
  SCREEN_W = 240
  SCREEN_H = 135
  SD_ROOT = "/home/area512"
  LIB_DIR = "/app/usr/area512_runner"
  FONT_SIZES = [10, 12, 14, 16, 24]

  # The AREA512 names an app requires, and the file that answers each.
  # nil: nothing to read (in this file, in the firmware already, or a HW
  # class that is not carried over).
  FEATURES = {
    "area512-sdfat" => "a512_sdfat",
    "area512-dot" => "a512_dot",
    "area512-quaternary-sprite" => "a512_quaternary",
    "area512-sprite" => nil, "area512-display" => nil, "area512-widget" => nil,
    "area512" => nil, "io/console" => nil, "rng" => nil, "machine" => nil,
    "sandbox" => nil, "gpio" => nil, "i2c" => nil, "spi" => nil
  }
  # Files that need others first.
  NEEDS = { "a512_quaternary" => "a512_sprite" }

  # Raised in the game's task when the window has gone, so the game's own
  # loop unwinds. Not a StandardError: a bare `rescue` in a game must not
  # swallow it.
  class Quit < Exception
  end

  @app = nil
  @ox = 0   # where the 240x135 screen's (0, 0) is in the window
  @oy = 0
  @font = 0
  @colors = {}
  @font_keys = {}
  @loaded = {}

  def self._attach(app, ox, oy)
    @app = app
    @ox = ox
    @oy = oy
    @font = 0
  end

  class << self
    attr_reader :app, :ox, :oy
  end

  # Read one Ruby file into this VM: a Sandbox task on the same VM, waited
  # for. The file is closed before its code runs (Kernel#load would hold it
  # open until the code ends, and a game's last file runs the whole game).
  #
  # The layer's own files (lean = true) are compiled without their local
  # variable names and without a file name (no line numbers kept); an app's
  # files keep their name, for its error messages.
  def self.load_source(path, lean = false)
    src = ::File.open(path, "r") { |f| f.read }
    raise LoadError, "cannot load such file -- #{path}" unless src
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
    raise ArgumentError, "font size must be 10, 12, 14, 16, or 24" unless FONT_SIZES.index(size)
    s = 12
    s = 8 if size <= 10
    s = 16 if size >= 16
    k = FmrbGfx.resolve_font([:ja, s])
    @font_keys[size] = k
    k
  end

  # Set the canvas's face for an efont size (nil: ask for it again next
  # time; the window's frame and other drawing may change it in between).
  def self.font(size)
    if size.nil?
      @font = 0
      return
    end
    k = font_key(size)
    return if k.equal?(@font)
    gfx.set_font(k[0], k[1])
    @font = k
  end

  def self.text_width(str, size)
    k = font_key(size)
    a = @app
    return 0 unless a && a.gfx
    a.gfx.text_width(str, k[0], k[1])
  end

  # A key (a one-byte String). ms: wait at most that long and give nil
  # (0: do not wait).
  def self.getch(ms = nil)
    a = @app
    raise Quit, "no window" unless a
    a.a512_getch(ms)
  end

  # The part of str (drawn at x) that lies within x0...x1, whole characters
  # only: [str, x], or nil when nothing is left. The canvas would wrap a
  # line that runs past its edge, where AREA512 cuts it.
  def self.cut_text(str, x, size, x0, x1)
    s = 0
    n = str.bytesize
    while s < n && x < x0
      e = s + 1
      e += 1 while e < n && (str.getbyte(e) & 0xC0) == 0x80
      x += text_width(str.byteslice(s, e - s), size)
      s = e
    end
    e = s
    w = x
    while e < n
      f = e + 1
      f += 1 while f < n && (str.getbyte(f) & 0xC0) == 0x80
      cw = text_width(str.byteslice(e, f - e), size)
      break if w + cw > x1
      w += cw
      e = f
    end
    return nil if e <= s
    [str.byteslice(s, e - s), x]
  end

  # On AREA512 every class of the API is there without a require. Here the
  # ones not in this file are stubs until their file is read: the first
  # class method called (new for the sprites and the lists) reads the file,
  # which takes the stub's place, and the call is made again.
  # (Object.const_missing cannot do this: it is called from C, where the
  # Sandbox that reads the file never gets to run.)
  def self.stub(file, recv, name, args)
    raise NoMethodError, "undefined method '#{name}' for #{recv}" if loaded?(file)
    need(file)
    recv.__send__(name, *args)
  end

  # The drawing primitives of Sprite, BandedSprite and QuaternarySprite.
  # Each draws at once: _begin(colour) aims the canvas at the right place
  # and gives the RGB332 colour (nil: draw nothing), _end aims it back.
  # (@dx, @dy) is where the sprite's (0, 0) lies in the window.
  module Draw
    # width, height, and the efont size text is drawn in (Widget switches
    # to 24 and back).
    attr_reader :width, :height
    attr_accessor :_font_size

    def fill(color)
      fill_rect(0, 0, @width, @height, color)
    end

    def pixel(x, y, color)
      fill_rect(x, y, 1, 1, color)
    end

    def line(x0, y0, x1, y1, color)
      c = _begin(color)
      return self unless c
      Area512.gfx.draw_line(x0 + @dx, y0 + @dy, x1 + @dx, y1 + @dy, c)
      _end
    end

    def rect(x, y, w, h, color)
      c = _begin(color)
      return self unless c
      Area512.gfx.draw_rect(x + @dx, y + @dy, w, h, c)
      _end
    end

    def fill_rect(x, y, w, h, color)
      c = _begin(color)
      return self unless c
      Area512.gfx.fill_rect(x + @dx, y + @dy, w, h, c)
      _end
    end

    def circle(x, y, r, color)
      c = _begin(color)
      return self unless c
      Area512.gfx.draw_circle(x + @dx, y + @dy, r, c)
      _end
    end

    def fill_circle(x, y, r, color)
      c = _begin(color)
      return self unless c
      Area512.gfx.fill_circle(x + @dx, y + @dy, r, c)
      _end
    end

    # Text cut to the sprite's columns, in its efont size (the sprite
    # image or the canvas gets the face first, _face).
    def text(x, y, str, color)
      c = _begin(color)
      return self unless c
      str = str.to_s
      _face
      if x < 0 || x + Area512.text_width(str, @_font_size) > @width
        str, x = Area512.cut_text(str, x, @_font_size, 0, @width)
      end
      Area512.gfx.draw_text(x + @dx, y + @dy, str, c) if str
      _end
    end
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
  # full_screen and console do nothing here (nil); brightness= is taken.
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
# straight on the window.
class BandedSprite
  include Area512::Draw

  def initialize(font_size = 12)
    Area512.font_key(font_size)   # checks the size
    @width = Area512::SCREEN_W
    @height = Area512::SCREEN_H
    @dx = Area512.ox
    @dy = Area512.oy
    @_font_size = font_size
    @open = false
  end

  def _begin(color)
    Area512.color(color)
  end

  def _end
    self
  end

  def _face
    Area512.font(@_font_size)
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

# Widget: the theme and the sizes the groups share. The drawing parts and
# the rest are in groups (a512_w_*.rb and a512_widget.rb), each read on the
# first call to one of its methods (method_missing), so an app that only
# takes the theme colours (Bomb, Solitair) does not carry them.
class Widget
  WIDTH = 240
  HEIGHT = 135
  FONT_H = 13
  ROW_H = 16
  HEADER_H = 17
  FOOTER_H = 14

  # The theme, from /etc/theme on the card (here /home/area512/etc/theme),
  # one key=0xRRGGBB per line; AREA512's defaults otherwise.
  class << self
    attr_reader :theme_background, :theme_text, :theme_emphasis,
                :theme_border, :theme_selected, :theme_box
  end
  @theme_background = 0x000000
  @theme_text = 0xCFA45F
  @theme_emphasis = 0xEC5E00
  @theme_border = 0xF5972D
  @theme_selected = 0xFFD966
  @theme_box = 0x241604
  path = Area512::SD_ROOT + "/etc/theme"
  if ::File.exist?(path)
    lines = (::File.open(path, "r") { |f| f.read } || "").split("\n")
    i = 0
    while i < lines.size
      line = lines[i].strip
      i += 1
      eq = line.index("=")
      next unless eq
      key = line[0, eq].strip
      val = line[eq + 1, line.length].strip
      next unless ["background", "text", "emphasis", "border", "selected", "box"].index(key)
      next unless val.start_with?("0x") || val.start_with?("0X")
      instance_variable_set(("@theme_" + key).to_sym, val[2, val.length].to_i(16) & 0xFFFFFF)
    end
  end

  # The methods each group file defines.
  GROUPS = {
    bg: "a512_widget", amber: "a512_widget", dim: "a512_widget",
    gold: "a512_widget", dark: "a512_widget", char_width: "a512_widget",
    row_height: "a512_widget", header_height: "a512_widget",
    body_top: "a512_widget", body_bottom: "a512_widget",
    body_height: "a512_widget",
    text_width: "a512_w_base", clip: "a512_w_base", read_key: "a512_w_base",
    _vc: "a512_w_base", _clamp: "a512_w_base", _focus_color: "a512_w_base",
    header: "a512_w_bar", footer: "a512_w_bar", hints: "a512_w_bar",
    separator: "a512_w_bar", vseparator: "a512_w_bar", tabs: "a512_w_bar",
    panel: "a512_w_panel", titled_panel: "a512_w_panel", toast: "a512_w_panel",
    splash: "a512_w_panel",
    text_center: "a512_w_text", text_right: "a512_w_text",
    center_lines: "a512_w_text", wrap_text: "a512_w_text",
    marquee: "a512_w_text", big_text: "a512_w_text",
    cell: "a512_w_table", table_header: "a512_w_table",
    table_row: "a512_w_table", field: "a512_w_table",
    gauge: "a512_w_indicator", slider: "a512_w_indicator",
    scrollbar: "a512_w_indicator", hscrollbar: "a512_w_indicator",
    badge: "a512_w_indicator", battery: "a512_w_indicator",
    busy: "a512_w_indicator", page_dots: "a512_w_indicator",
    bar_chart: "a512_w_chart", line_chart: "a512_w_chart",
    button: "a512_w_control", checkbox: "a512_w_control",
    radio: "a512_w_control", toggle: "a512_w_control",
    spinner: "a512_w_control",
    input: "a512_w_modal", input_number: "a512_w_modal",
    confirm: "a512_w_modal", dialog: "a512_w_modal", menu: "a512_w_modal",
    alert: "a512_w_modal"
  }

  def self.method_missing(name, *args)
    f = GROUPS[name]
    return super unless f && !Area512.loaded?(f)
    Area512.need(f)
    __send__(name, *args)
  end

  def self.respond_to_missing?(name, include_private = false)
    GROUPS.key?(name)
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

class Dot
  def self.method_missing(name, *args)
    Area512.stub("a512_dot", self, name, args)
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

class WidgetList
  def self.new(*args)
    Area512.stub("a512_widget_list", self, :new, args)
  end
end

class WidgetTextView
  def self.new(*args)
    Area512.stub("a512_widget_text_view", self, :new, args)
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
    Area512._attach(self, ox < 0 ? 0 : ox, oy < 0 ? 0 : oy)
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

  # Read the files main.manifest lists (one a line, .mrb read as .rb) from
  # the directory of this app's .app.rb, in order; the last one runs the
  # app. A file that fails is shown in the window until a key.
  def a512_run
    path = FmrbApp.script_path.to_s
    i = path.rindex("/")
    dir = i ? path[0, i] : "."
    begin
      src = ::File.open(dir + "/main.manifest", "r") { |f| f.read } || ""
      lines = src.split("\n")
      i = 0
      while i < lines.size
        name = lines[i].strip
        i += 1
        next if name.empty? || name.start_with?("#")
        name = name[0, name.length - 4] + ".rb" if name.end_with?(".mrb")
        Log.info("area512: load #{dir}/#{name}")
        Area512.load_source(dir + "/" + name)
      end
    rescue Area512::Quit
      return
    rescue Exception => e   # NotImplementedError and other ScriptErrors too
      Log.error("area512: #{e.class}: #{e.message}")
      begin
        if running? && @gfx
          clear_user_area(BG)
          @gfx.set_font(:ja, 12)
          Area512.font(nil)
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
          a512_getch(nil)
        end
      rescue Area512::Quit
        nil
      end
    end
    stop if running?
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
    Area512._attach(nil, 0, 0)
  end
end
