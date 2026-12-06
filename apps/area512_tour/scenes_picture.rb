# AREA512 tour -- scenes for pictures: a Sprite as a box of pixels, Dot
# (.a5d images and the dot editor) and QuaternarySprite.

require 'area512-dot'
require 'area512-quaternary-sprite'

class Tour
  # A 16x16 heart: one character per dot, the palette index ("." is 0,
  # transparent). The hitbox ("#" in HEART_HIT) is its middle.
  HEART = [
    "................",
    "..1111....1111..",
    ".111111..111111.",
    "1122211111111111",
    "1122111111111111",
    "1121111111111111",
    "1111111111111111",
    "1111111111111113",
    ".11111111111113.",
    "..111111111133..",
    "...1111111133...",
    "....11111133....",
    ".....111133.....",
    "......1133......",
    ".......33.......",
    "................"
  ] unless const_defined?(:HEART)
  HEART_PALETTE = [0x0000, 0xE8E4, 0xFFFF, 0x8000] unless const_defined?(:HEART_PALETTE)
  DOT_PATH = "/tour/heart.a5d" unless const_defined?(:DOT_PATH)
  EDIT_PATH = "/tour/edit.a5d" unless const_defined?(:EDIT_PATH)

  # The .a5d bytes of HEART, written with SD (the format of Dot.load:
  # "A5DI", version, width, height, palette count, RGB565 palette, two
  # indices a byte, then the hitbox bits).
  def heart_bytes
    out = "A5DI" + 1.chr + 16.chr + 16.chr + HEART_PALETTE.length.chr
    i = 0
    while i < HEART_PALETTE.length
      out << (HEART_PALETTE[i] & 0xFF).chr
      out << (HEART_PALETTE[i] >> 8).chr
      i += 1
    end
    y = 0
    while y < 16
      row = HEART[y]
      x = 0
      while x < 16
        out << ((dot_index(row, x) << 4) | dot_index(row, x + 1)).chr
        x += 2
      end
      y += 1
    end
    y = 0
    while y < 16
      bits = 0
      bits = 0x0FF0 if y >= 4 && y < 12
      out << (bits >> 8).chr
      out << (bits & 0xFF).chr
      y += 1
    end
    out
  end

  def dot_index(row, x)
    c = row[x]
    return 0 if c == "." || c == " "
    c.to_i
  end

  def make_dots
    SD.mount
    SD.write(DOT_PATH, heart_bytes)
    @heart = Dot.load(DOT_PATH)
    @dot_x = 120
    load_edited
  end

  def load_edited
    @edited = nil
    @edited = Dot.load(EDIT_PATH) if SD.exist?(EDIT_PATH) && SD.read(EDIT_PATH).length > 0
  end

  def edit_dot
    SD.write(EDIT_PATH, "") unless SD.exist?(EDIT_PATH)
    Dot.edit(EDIT_PATH)
    load_edited
    @message = @edited ? "saved image loaded" : "nothing saved"
  end

  # Sprite: a box of pixels, cut at its own edges when drawn into and at
  # the screen's when pushed; push(x, y, t) leaves out the dots of colour t.
  def draw_sprite_box
    Widget.header(@sp, "SPRITE BOX", "cut and see-through")
    i = 0
    while i < 12
      @sp.fill_rect(i * 20, 24, 10, 70, Widget.theme_box)
      i += 1
    end
    @sp.text(6, 98, "left/right: cut by the screen", Widget.theme_text)
    @sp.text(6, 110, "middle: black left out", Widget.theme_text)
    footer
  end

  def push_box_sprites
    sp = Sprite.new(80, 40, 12)
    sp.fill(0x000000)
    sp.fill_circle(40, 20, 30, 0x2060C0)
    sp.circle(40, 20, 30, 0xFFD966)
    sp.text(-12, 4, "cut text at the edges", 0xFFFFFF)
    sp.line(0, 39, 79, 0, 0xEC5E00)
    sp.push(-40, 30)
    sp.push(80, 30, 0x000000)
    sp.push(200, 30)
    sp.delete
    dots = Sprite.new(40, 24)
    dots.fill(0x203040)
    y = 2
    while y < 24
      x = 2
      while x < 40
        dots.pixel(x, y, 0xFFFFFF)
        x += 4
      end
      y += 4
    end
    dots.push(100, 72, 0x203040)
    dots.delete
  end

  def draw_dot_scene
    make_dots unless @heart
    h = @heart
    Widget.header(@sp, "DOT", "h/l move  e edit")
    h.push(@sp, 20, 30)
    h.push(@sp, @dot_x, 30)
    hit = Dot.overlap?(h, 20, 30, h, @dot_x, 30)
    box = Dot.overlap?(h, 20, 30, h, @dot_x, 30, true)
    @sp.text(6, 50, h.width.to_s + "x" + h.height.to_s + " painted " +
             h.painted_left.to_s + "," + h.painted_top.to_s + ".." +
             h.painted_right.to_s + "," + h.painted_bottom.to_s, Widget.theme_text)
    @sp.text(6, 64, "overlap? dots " + hit.to_s + "  hitbox " + box.to_s, Widget.theme_emphasis)
    @sp.text(6, 80, "e: Dot.edit " + EDIT_PATH, Widget.theme_text)
    if @edited
      @edited.push(@sp, 196, 78)
      @sp.rect(195, 77, 34, 34, Widget.theme_border)
    else
      @sp.text(6, 96, "(no saved image yet)", Widget.theme_text)
    end
    footer
  end

  def handle_dot(key)
    @dot_x -= 2 if key == "h" && @dot_x > 0
    @dot_x += 2 if key == "l" && @dot_x < Display.width - 16
    edit_dot if key == "e"
  end

  # QuaternarySprite: 4-bit indices in the theme's colours.
  def draw_quaternary
    Widget.header(@sp, "QUATERNARY", "theme colour indices")
    i = 0
    while i < 12
      @sp.fill_rect(i * 20, 24, 10, 58, 0x203040)
      i += 1
    end
    @sp.text(6, 86, "left: push   right: background left out", Widget.theme_text)
    @sp.text(6, 100, "BACKGROUND..BOX = " + QuaternarySprite::BACKGROUND_COLOR_INDEX.to_s +
             ".." + QuaternarySprite::BOX_COLOR_INDEX.to_s, Widget.theme_text)
    footer
  end

  def push_quaternary
    q = QuaternarySprite.new(100, 50, 12)
    q.fill(QuaternarySprite::BACKGROUND_COLOR_INDEX)
    q.rect(0, 0, q.width, q.height, QuaternarySprite::BORDER_COLOR_INDEX)
    q.fill_rect(4, 4, 24, 14, QuaternarySprite::BOX_COLOR_INDEX)
    q.text(32, 4, "4 bit", QuaternarySprite::TEXT_COLOR_INDEX)
    q.line(4, 46, 60, 22, QuaternarySprite::EMPHASIS_COLOR_INDEX)
    q.fill_circle(78, 32, 12, QuaternarySprite::SELECTED_COLOR_INDEX)
    q.circle(78, 32, 16, QuaternarySprite::TEXT_COLOR_INDEX)
    q.pixel(50, 40, QuaternarySprite::TEXT_COLOR_INDEX)
    q.push(8, 28)
    q.push(128, 28, QuaternarySprite::BACKGROUND_COLOR_INDEX)
    q.delete
  end
end
