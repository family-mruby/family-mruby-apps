# AREA512 'area512-widget': Widget, the themed UI parts (a C gem on
# AREA512, written again here in Ruby from components/area512/mrbgems/
# picoruby-area512-widget, keeping its colours, sizes and text positions).
#
# This file holds the theme and the metrics. Text measuring, read_key and
# the drawing parts are in groups (a512_w_*.rb), each read on the first
# call to one of its methods (method_missing below), so an app that only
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
  @theme = {
    "background" => 0x000000, "text" => 0xCFA45F, "emphasis" => 0xEC5E00,
    "border" => 0xF5972D, "selected" => 0xFFD966, "box" => 0x241604
  }

  def self._load_theme
    path = Area512::SD_ROOT + "/etc/theme"
    return unless ::File.exist?(path)
    src = ::File.open(path, "r") { |f| f.read } || ""
    lines = src.split("\n")
    i = 0
    while i < lines.size
      line = lines[i].strip
      i += 1
      eq = line.index("=")
      next unless eq
      key = line[0, eq].strip
      val = line[eq + 1, line.length].strip
      next unless @theme.key?(key)
      next unless val.start_with?("0x") || val.start_with?("0X")
      @theme[key] = val[2, val.length].to_i(16) & 0xFFFFFF
    end
  end
  _load_theme

  # The methods each group file defines.
  GROUPS = {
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

  # Fixed colours (the palette from before the theme).
  def self.bg; 0x000000; end
  def self.amber; 0xF5972D; end
  def self.dim; 0xCFA45F; end
  def self.gold; 0xFFD966; end
  def self.dark; 0x241604; end

  def self.theme_background; @theme["background"]; end
  def self.theme_text; @theme["text"]; end
  def self.theme_emphasis; @theme["emphasis"]; end
  def self.theme_border; @theme["border"]; end
  def self.theme_selected; @theme["selected"]; end
  def self.theme_box; @theme["box"]; end

  def self.char_width; 6; end
  def self.row_height; ROW_H; end
  def self.header_height; HEADER_H; end
  def self.body_top; HEADER_H + 3; end
  def self.body_bottom; HEIGHT - 16; end
  def self.body_height; body_bottom - body_top + 1; end

end
