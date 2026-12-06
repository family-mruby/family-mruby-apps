# AREA512 tour -- scenes for the screen, the keys, RNG, Machine and SD.

class Tour
  def footer
    Widget.footer(@sp, (@scene + 1).to_s + "/" + SCENES.length.to_s + "  n next  p back  q quit  " + @message)
  end

  def draw_title
    Widget.splash(@sp, "AREA512 TOUR", "the AREA512 Ruby API, part by part")
    Widget.battery(@sp, Display.width - 24, 4)
    Widget.text_center(@sp, 100, "n: next   p: back   q: quit")
  end

  def draw_display
    Widget.header(@sp, "DISPLAY", "f: fill_screen")
    y = 24
    rows = [
      "width x height: " + Display.width.to_s + " x " + Display.height.to_s,
      "screen: " + Display.screen_width.to_s + " x " + Display.screen_height.to_s,
      "fill_screen paints the whole screen,",
      "then the next frame is drawn over it."
    ]
    i = 0
    while i < rows.length
      @sp.text(6, y, rows[i], Widget.theme_text)
      y += 16
      i += 1
    end
    footer
  end

  def fill_once
    @fill_index = (@fill_index + 1) % FILL_COLORS.length
    Display.fill_screen(FILL_COLORS[@fill_index])
    Machine.delay_ms(400)
    @message = "filled"
  end

  # Sprite: drawn off screen, pushed twice; the second push leaves out the
  # sprite's background colour.
  def make_sprite
    sp = Sprite.new(100, 54, 12)
    sp.fill(0x102040)
    sp.rect(0, 0, sp.width, sp.height, 0xF5972D)
    sp.line(4, 50, 40, 20, 0xFFFFFF)
    sp.fill_rect(46, 8, 20, 14, 0xEC5E00)
    sp.circle(80, 16, 10, 0xFFD966)
    sp.fill_circle(80, 38, 8, 0x40C040)
    i = 0
    while i < 30
      sp.pixel(4 + i * 3, 4, 0xFFFFFF)
      i += 1
    end
    sp.text(6, 36, "Sprite", 0xFFFFFF)
    sp
  end

  def draw_sprite
    Widget.header(@sp, "SPRITE", "push(x, y, transparent)")
    @sp.text(6, 100, "left: push   right: push without bg", Widget.theme_text)
    footer
  end

  def push_sprites
    sp = make_sprite
    sp.push(10, 30)
    sp.push(126, 30, 0x102040)
    sp.delete
  end

  def draw_banded
    Widget.header(@sp, "BANDEDSPRITE", "region " + @sp.region_top.to_s + ".." + @sp.region_bottom.to_s)
    @sp.text(6, 22, "size " + @sp.width.to_s + " x " + @sp.height.to_s + ", drawn band by band", Widget.theme_text)
    i = 0
    while i < 8
      @sp.circle(30 + i * 26, 70, 4 + i, Widget.theme_border)
      @sp.line(30 + i * 26, 44, 30 + i * 26, 96, Widget.theme_box)
      i += 1
    end
    @sp.fill_circle(120, 70, 6, Widget.theme_selected)
    @sp.pixel(120, 70, 0x000000)
    footer
  end

  def draw_keys
    Widget.header(@sp, "KEYS", "STDIN.getch")
    @sp.text(6, 22, "Each getch returns one byte.", Widget.theme_text)
    @sp.text(6, 38, "Arrows come as ESC [ A..D.", Widget.theme_text)
    hex = ""
    i = 0
    while i < @keys.length
      b = @keys[i].getbyte(0)
      h = b.to_s(16)
      h = "0" + h if h.length < 2
      hex = hex + h + " "
      i += 1
    end
    hex = "(type something)" if hex.empty?
    @sp.text(6, 60, "last bytes:", Widget.theme_text)
    @sp.text(6, 76, hex, Widget.theme_emphasis)
    @sp.text(6, 96, "echo? " + STDIN.echo?.to_s, Widget.theme_text)
    footer
  end

  # The bytes of one key: getch for the first, read_nonblock for the rest
  # of a sequence that is already waiting.
  def read_raw_key
    first = ""
    rest = nil
    STDIN.raw do
      first = STDIN.getch
      rest = STDIN.read_nonblock(8) if first == "\e"
    end
    keys = [first]
    if rest
      i = 0
      while i < rest.length
        keys.push(rest[i])
        i += 1
      end
    end
    keys
  end

  def draw_rng_machine
    Widget.header(@sp, "RNG + MACHINE", "r: again")
    rows = [
      "RNG.random_int  " + @rng_int.to_s,
      "random_string   " + @rng_string,
      @uuid,
      "board_millis    " + Machine.board_millis.to_s,
      "uptime " + Machine.uptime_formatted + "  posix? " + Machine.posix?.to_s
    ]
    y = 22
    i = 0
    while i < rows.length
      @sp.text(6, y, rows[i], Widget.theme_text)
      y += 16
      i += 1
    end
    footer
  end

  def machine_calls
    Machine.busy_wait_ms(1)
    t = Machine.uptime_us
    Machine.debug_puts("tour: uptime_us " + t.to_s)
    Machine.debug_puts("tour: unique_id " + Machine.unique_id.to_s)
    begin
      Machine.debug_puts("tour: hwclock " + Machine.get_hwclock.to_s)
    rescue NotImplementedError
      Machine.debug_puts("tour: no hwclock here")
    end
    Machine.debug_puts("tour: wifi_available? " + Machine.wifi_available?.to_s)
  end

  def draw_sd
    Widget.header(@sp, "SD", "/tour/note.txt")
    @sp.text(6, 24, "SD.write -> " + @sd_bytes.to_s + " bytes", Widget.theme_text)
    @sp.text(6, 40, "SD.exist? -> " + @sd_exist.to_s, Widget.theme_text)
    @sp.text(6, 56, "SD.read:", Widget.theme_text)
    Widget.wrap_text(@sp, 6, 72, Display.width - 12, 32, @sd_text, Widget.theme_emphasis)
    footer
  end
end
