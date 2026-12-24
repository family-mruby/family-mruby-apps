# Vector Wing: the title screen. The name in lines with some depth, swaying,
# the ship banking under it, the menu, and the page on how to play.
# The app gives it: se, start_game, stop, toggle_sound, sound_on? and center.

class VwTitle
  ITEMS = 3                  # START, HOW TO PLAY, SOUND
  # letters on a grid 4 wide and 6 high, line by line: x0 y0 x1 y1
  LETTERS = {
    "V" => [0, 6, 2, 0, 2, 0, 4, 6],
    "E" => [4, 6, 0, 6, 0, 6, 0, 0, 0, 0, 4, 0, 0, 3, 3, 3],
    "C" => [4, 6, 0, 6, 0, 6, 0, 0, 0, 0, 4, 0],
    "T" => [0, 6, 4, 6, 2, 6, 2, 0],
    "O" => [0, 0, 4, 0, 4, 0, 4, 6, 4, 6, 0, 6, 0, 6, 0, 0],
    "R" => [0, 0, 0, 6, 0, 6, 4, 6, 4, 6, 4, 3, 4, 3, 0, 3, 2, 3, 4, 0],
    "W" => [0, 6, 1, 0, 1, 0, 2, 4, 2, 4, 3, 0, 3, 0, 4, 6],
    "I" => [2, 0, 2, 6],
    "N" => [0, 0, 0, 6, 0, 6, 4, 0, 4, 0, 4, 6],
    "G" => [4, 6, 0, 6, 0, 6, 0, 0, 0, 0, 4, 0, 4, 0, 4, 3, 4, 3, 2, 3]
  }
  DEPTH = 7
  HOW = {
    "ja" => [["矢印", "自機を動かす"],
             ["Z / Space", "撃つ（押し続けで連射）"],
             ["X", "ボム（1機に2発、敵と弾を一掃）"],
             ["P / Esc", "一時停止"],
             ["パッド", "×＝撃つ  ○＝ボム  Start＝一時停止"],
             nil,
             "門をくぐるか、編隊を5機とも倒すと、",
             "シールドを戻すリングが出ます。",
             "ボスは弱点に当てると白く光ります。"],
    "en" => [["Arrows", "move the ship"],
             ["Z / Space", "shoot (hold for more)"],
             ["X", "bomb (2 a ship: clears the sky)"],
             ["P / Esc", "pause"],
             ["Gamepad", "CROSS shoot  CIRCLE bomb  START pause"],
             nil,
             "Fly through a gate, or down all five of a",
             "formation, for a ring that gives back a shield.",
             "A boss flashes white where a shot hurts it."]
  }

  def initialize(app, ship)
    @app = app
    @ship = ship
    @upper = word("VECTOR", 9, 0x1F)
    @lower = word("WING", 9, 0xFC)
    @ja = FmrbI18n.lang == "ja"
    @how = HOW[@ja ? "ja" : "en"]
    @item = 0
    @page = false
    @t = 0
  end

  # A word as a mesh, middle at 0: each letter twice, front and back, with
  # its corners joined.
  def word(text, size, color)
    pts = []
    edges = []
    x0 = -(text.size * 6 - 2) * size / 2
    i = 0
    while i < text.size
      l = LETTERS[text[i]]
      seen = {}
      k = 0
      while k < l.size
        a = corner(pts, edges, seen, l[k], l[k + 1], x0, size)
        b = corner(pts, edges, seen, l[k + 2], l[k + 3], x0, size)
        edges << a << b << a + 1 << b + 1
        k += 4
      end
      x0 += 6 * size
      i += 1
    end
    FmrbGfx::Mesh.new(pts, edges, color)
  end

  # The number of a corner's front point (the back one is the next).
  def corner(pts, edges, seen, x, y, x0, size)
    key = x * 8 + y
    n = seen[key]
    return n if n
    n = pts.size / 3
    seen[key] = n
    px = x0 + x * size
    py = (y - 3) * size
    pts << px << py << -DEPTH << px << py << DEPTH
    edges << n << n + 1
    n
  end

  def open
    @page = false
    @t = 0
  end

  def key(sc)
    if @page
      @page = false
      @app.se(:ok)
      return
    end
    case sc
    when FmrbConst::KEY_UP then move(ITEMS - 1)
    when FmrbConst::KEY_DOWN then move(1)
    when FmrbConst::KEY_ENTER, FmrbConst::KEY_Z, FmrbConst::KEY_SPACE
      case @item
      when 0
        @app.se(:ok)
        @app.start_game
      when 1
        @app.se(:ok)
        @page = true
      else
        @app.toggle_sound
        @app.se(:ok)
      end
    when FmrbConst::KEY_ESC then @app.stop
    end
  end

  def move(d)
    @item = (@item + d) % ITEMS
    @app.se(:move)
  end

  def draw(g, cam, sn, w, best, best_rank)
    @t += 1
    if @page
      draw_how(g, w)
      return
    end
    sway = sn[(@t * 2) & 255]
    # out of the distance at first, then it stays
    z = @t < 40 ? 300 + (40 - @t) * 40 : 300
    g.draw_mesh(@upper, cam, 0, 42, z, yaw: sway / 5, pitch: sn[(@t * 3) & 255] / 12)
    g.draw_mesh(@lower, cam, 0, -28, z, yaw: -sway / 5, pitch: sn[(@t * 3) & 255] / 12)
    bank = sn[(@t + 64) & 255]
    g.draw_mesh(@ship, cam, sn[@t & 255] * 90 / 256, -62 + sn[(@t * 3) & 255] * 6 / 256, 200, roll: -bank / 4)
    item(g, 0, 178, "START")
    item(g, 1, 191, "HOW TO PLAY")
    item(g, 2, 204, @app.sound_on? ? "SOUND: ON" : "SOUND: OFF")
    @app.center(g, 224, "BEST #{best}  #{best_rank}", 0xB6) if best > 0
  end

  def item(g, n, y, text)
    @app.center(g, y, n == @item ? "> #{text} <" : text, n == @item ? 0xFF : 0x92)
  end

  def draw_how(g, w)
    @app.center(g, 20, "HOW TO PLAY", 0x1F)
    g.set_font(:ja, 12) if @ja
    x = @ja ? 70 : 60
    i = 0
    while i < @how.size
      l = @how[i]
      if l.is_a?(Array)
        g.draw_text(x, 46 + i * 18, l[0], 0xFC)
        g.draw_text(x + 72, 46 + i * 18, l[1], 0xDB)
      elsif l
        g.draw_text(x, 46 + i * 18, l, 0xDB)
      end
      i += 1
    end
    g.set_font(:default) if @ja
    @app.center(g, 212, "#{@app.ok_name}: BACK", 0x9B)
  end
end
