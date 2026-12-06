# AREA512 tour -- scenes for Widget, WidgetList and WidgetTextView.

class Tour
  def draw_theme
    Widget.header(@sp, "THEME", "Widget.theme_*")
    names = ["background", "text", "emphasis", "border", "selected", "box"]
    colors = [Widget.theme_background, Widget.theme_text, Widget.theme_emphasis,
              Widget.theme_border, Widget.theme_selected, Widget.theme_box]
    fixed = [Widget.bg, Widget.amber, Widget.dim, Widget.gold, Widget.dark]
    i = 0
    while i < names.length
      y = 22 + i * 13
      @sp.fill_rect(6, y + 2, 10, 9, colors[i])
      @sp.rect(6, y + 2, 10, 9, Widget.theme_border)
      @sp.text(20, y, names[i], Widget.theme_text)
      i += 1
    end
    i = 0
    while i < fixed.length
      @sp.fill_rect(110 + i * 12, 24, 10, 9, fixed[i])
      i += 1
    end
    @sp.text(110, 36, "bg amber dim", Widget.theme_text)
    @sp.text(110, 48, "gold dark", Widget.theme_text)
    m = "char " + Widget.char_width.to_s + " row " + Widget.row_height.to_s +
        " header " + Widget.header_height.to_s
    @sp.text(110, 66, m, Widget.theme_text)
    b = "body " + Widget.body_top.to_s + ".." + Widget.body_bottom.to_s +
        " (" + Widget.body_height.to_s + ")"
    @sp.text(110, 82, b, Widget.theme_text)
    footer
  end

  def draw_bars
    Widget.header(@sp, "BARS", "header right")
    Widget.tabs(@sp, 20, ["ONE", "TWO", "THREE"], @frame % 3)
    Widget.separator(@sp, 44)
    Widget.vseparator(@sp, 120, 48, 50)
    @sp.text(6, 52, "separator", Widget.theme_text)
    @sp.text(126, 52, "vseparator", Widget.theme_text)
    Widget.hints(@sp, [["n", "next"], ["p", "back"], ["q", "quit"]])
  end

  def draw_text
    Widget.header(@sp, "TEXT", "m: marquee")
    Widget.text_center(@sp, 20, "text_center")
    Widget.text_right(@sp, Display.width - 6, 34, "text_right", Widget.theme_emphasis)
    Widget.big_text(@sp, 6, 30, "Big")
    w = Widget.marquee(@sp, 6, 58, 120, "marquee: the text moves left a little on each m", @marquee)
    @sp.text(132, 58, "w=" + w.to_s, Widget.theme_text)
    n = Widget.wrap_text(@sp, 6, 74, 150, 32, "wrap_text breaks a long line at spaces inside its box.")
    @sp.text(162, 74, n.to_s + " lines", Widget.theme_text)
    footer
  end

  def draw_panels
    Widget.header(@sp, "PANELS")
    Widget.panel(@sp, 6, 22, 70, 40)
    @sp.text(12, 36, "panel", Widget.theme_text)
    Widget.titled_panel(@sp, 84, 22, 150, 40, "titled_panel")
    s = Widget.clip(@sp, "clip cuts this to 60 px", 60)
    @sp.text(90, 42, s + " " + Widget.text_width(@sp, s).to_s + "px", Widget.theme_text)
    Widget.badge(@sp, 6, 68, "badge")
    Widget.busy(@sp, 60, 68, @frame)
    Widget.toast(@sp, "toast: a short message")
    footer
  end

  def draw_table
    Widget.header(@sp, "TABLE")
    widths = [30, 120, 60]
    Widget.table_header(@sp, 6, 22, widths, ["#", "PART", "COUNT"])
    Widget.table_row(@sp, 6, 38, widths, ["1", "Widget", "61"], false)
    Widget.table_row(@sp, 6, 54, widths, ["2", "WidgetList", "16"], true)
    Widget.cell(@sp, 6, 74, 100, 16, "a single cell", false)
    Widget.field(@sp, 6, 94, 226, "FIELD", "value", @frame % 2 == 0)
    footer
  end

  def draw_indicators
    Widget.header(@sp, "INDICATORS", "h/l: value " + @value.to_s)
    Widget.gauge(@sp, 6, 24, 100, @value, 10)
    Widget.slider(@sp, 120, 22, 100, @value, 10, true)
    Widget.scrollbar(@sp, 226, 40, 60, @value, 3, 13)
    Widget.hscrollbar(@sp, 6, 44, 200, @value, 3, 13)
    @sp.text(6, 56, "gauge  slider  scrollbars", Widget.theme_text)
    Widget.page_dots(@sp, 90, 5, @value % 5)
    footer
  end

  def chart_values
    base = [3, 7, 5, 9, 4, 6, 8, 2]
    v = []
    i = 0
    while i < base.length
      v.push((base[i] + @value) % 11)
      i += 1
    end
    v
  end

  def draw_charts
    Widget.header(@sp, "CHARTS", "h/l: shift")
    v = chart_values
    Widget.bar_chart(@sp, 6, 24, 110, 70, v, 10)
    Widget.line_chart(@sp, 124, 24, 110, 70, v, 0)
    footer
  end

  def draw_controls
    Widget.header(@sp, "CONTROLS", "j/k focus  space")
    Widget.button(@sp, 6, 24, 70, "BUTTON", @focus == 0)
    Widget.checkbox(@sp, 90, 26, "check", @checked, @focus == 1)
    Widget.radio(@sp, 160, 26, "radio", @radio, @focus == 2)
    Widget.toggle(@sp, 6, 50, @toggle, @focus == 3)
    Widget.spinner(@sp, 40, 50, 80, SPINNER_VALUES[@spinner], @focus == 4)
    footer
  end

  def draw_list
    make_list unless @list
    Widget.header(@sp, "WIDGETLIST", "row " + @list.index.to_s + " top " + @list.top.to_s)
    @list.draw(@sp)
    @sp.text(6, 102, "j/k move  m mark  x clear  " + @list.count.to_s + " rows", Widget.theme_text)
    footer
  end

  def draw_view
    make_view unless @view
    Widget.header(@sp, "WIDGETTEXTVIEW", "line " + @view.scroll.to_s)
    @view.draw(@sp)
    footer
  end

  def draw_modals
    Widget.header(@sp, "MODALS")
    Widget.titled_panel(@sp, 18, 30, Display.width - 36, 54, "space: open the menu")
    Widget.text_center(@sp, 52, "input / number / confirm", Widget.theme_emphasis)
    Widget.text_center(@sp, 68, "dialog / menu / alert")
    footer
  end

  def run_modal(i)
    if i == 0
      r = Widget.input(@sp, "NAME:", "tour")
      @message = r ? "input " + r : "input cancelled"
    elsif i == 1
      r = Widget.input_number(@sp, "VALUE (0-10):", @value, 0, 10)
      @value = r if r
      @message = r ? "number " + r.to_s : "number cancelled"
    elsif i == 2
      @message = Widget.confirm(@sp, "Really?") ? "yes" : "no"
    elsif i == 3
      r = Widget.dialog(@sp, "PICK ONE", ["OK", "Cancel"])
      @message = r ? "button " + r.to_s : "dialog cancelled"
    elsif i == 4
      r = Widget.menu(@sp, "FRUIT", ["apple", "banana", "cherry"], 1)
      @message = r ? "item " + r.to_s : "menu cancelled"
    elsif i == 5
      Widget.alert(@sp, "This is an alert")
      @message = "alert closed"
    end
  end

  def draw_end
    Widget.center_lines(@sp, [["The end of the tour", Widget.theme_emphasis], [""], ["p: back   q: quit"]])
  end
end
