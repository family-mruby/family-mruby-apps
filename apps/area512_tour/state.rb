# AREA512 tour -- a walk through the AREA512 Ruby API, one scene per part.
# Written with the AREA512 API only, so the same files run on AREA512
# itself (Cardputer) and on Family mruby's area512_runner.

require 'area512-sprite'
require 'area512-widget'
require 'area512-sdfat'
require 'io/console'
require 'machine'
require 'rng'

class Tour
  SCENES = [
    "TITLE", "DISPLAY", "SPRITE", "BANDED", "KEYS", "RNG+MACHINE", "SD",
    "THEME", "BARS", "TEXT", "PANELS", "TABLE", "INDICATORS", "CHARTS",
    "CONTROLS", "LIST", "TEXT VIEW", "MODALS", "SPRITE BOX", "DOT",
    "QUATERNARY", "FILE + DIR", "IO + DISPLAY", "SANDBOX", "RUN NEXT", "END"
  ] unless const_defined?(:SCENES)
  FILL_COLORS = [0x203040, 0x402010, 0x104020] unless const_defined?(:FILL_COLORS)
  SPINNER_VALUES = ["LOW", "MID", "HIGH"] unless const_defined?(:SPINNER_VALUES)

  def initialize
    @scene = 0
    @quit = false
    @frame = 0
    @message = ""
    @fill_index = 0
    @keys = []
    @rng_int = 0
    @rng_string = ""
    @uuid = ""
    @sd_text = ""
    @sd_bytes = 0
    @sd_exist = false
    @marquee = 0
    @value = 3
    @focus = 0
    @checked = true
    @radio = false
    @toggle = false
    @spinner = 1
    @list = nil
    @view = nil
    @heart = nil
    @edited = nil
    @dot_x = 120
    @files = []
    @next_set = false
  end

  def make_list
    @list = WidgetList.new
    @list.area(4, 36, Display.width - 8, 64)
    @list.empty_text = "The list is empty"
    @list.show_marks = true
    names = ["Display", "Sprite", "BandedSprite", "STDIN", "RNG", "Machine",
             "SD", "Widget", "WidgetList", "WidgetTextView"]
    i = 0
    while i < names.length
      @list.add(names[i], (i + 1).to_s)
      i += 1
    end
    @list.mark(2, true)
  end

  def make_view
    @view = WidgetTextView.new
    @view.area(4, 22, Display.width - 8, 96)
    @view.text = "WidgetTextView keeps a long text and wraps it at spaces, " \
                 "using the measured width of each glyph.\n" \
                 "j/k or UP/DOWN scroll it one line at a time; the bar on " \
                 "the right shows where you are.\n" \
                 "日本語の文も幅を測って折り返す。"
  end

  def regenerate
    @rng_int = RNG.random_int
    # random_string gives raw bytes; shown as hex
    raw = RNG.random_string(6)
    hex = ""
    i = 0
    while i < raw.bytesize
      h = raw.getbyte(i).to_s(16)
      h = "0" + h if h.length < 2
      hex = hex + h
      i += 1
    end
    @rng_string = hex
    @uuid = RNG.uuid
  end

  def visit_sd
    SD.mount
    note = "tour visited at " + Machine.board_millis.to_s + " ms"
    @sd_bytes = SD.write("/tour/note.txt", note)
    @sd_exist = SD.exist?("/tour/note.txt")
    @sd_text = SD.read("/tour/note.txt")
  end
end
