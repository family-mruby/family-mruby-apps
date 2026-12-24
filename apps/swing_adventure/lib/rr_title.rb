# Swing Adventure: the title: its picture, the fox swinging, and the stages to
# begin at. It lives on the far scenery's canvas; the app hides the others.

class RrTitle
  OFF = -600
  HOOK_X = 346
  HOOK_Y = 97
  LONG = 62                  # the rope
  DOTS = 12
  MENU_W = 284
  MENU_H = 92
  NAMES = [["海辺の森", "Seaside woods"], ["地下の水路", "Sunken channel"], ["空の神殿", "Sky temple"]]

  attr_reader :at

  # app: for its words (write) and pictures (picture)
  def initialize(app, canvas, records, ja)
    @app = app
    @c = canvas
    @r = records
    @ja = ja
    hero = SpriteImage.new(canvas, width: 544, height: 64, transparent_color: SwingAdventureApp::KEY, use_transparent: true)
    hero.load_bmp(app.picture("hero"))
    @fox = SpriteInstance.new(canvas, hero, x: OFF, y: OFF, z: 5)
    dot = SpriteImage.new(canvas, width: 3, height: 3)
    dot.draw { |g| g.fill_rect(0, 0, 3, 3, 0x64); g.fill_rect(0, 0, 2, 2, 0xF5) }
    @dots = Array.new(DOTS) { SpriteInstance.new(canvas, dot, x: OFF, y: OFF, z: 4) }
    @menu = SpriteImage.new(canvas, width: MENU_W, height: MENU_H)
    @menu_s = SpriteInstance.new(canvas, @menu, x: OFF, y: OFF, z: 6)
    @t = 0
    @at = 0                    # the stage pointed at
    @face = 0
  end

  # The picture is on the canvas: the rest of it comes.
  def open(at, sound)
    @at = at
    @menu_s.move(10, 142)
    words(sound)
    tick
  end

  def close
    @fox.move(OFF, OFF)
    @menu_s.move(OFF, OFF)
    @dots.each { |d| d.move(OFF, OFF) }
  end

  # Up or down the list. True when it moved.
  def move(by, sound)
    n = (@at + by).clamp(0, @r.reached - 1)
    return false if n == @at
    @at = n
    words(sound)
    true
  end

  # A frame: the fox to and fro.
  def tick
    @t += 1
    a = Math.sin(@t * 0.085) * 0.75
    x = Math.sin(a)
    y = Math.cos(a)
    face = Math.cos(@t * 0.085) > 0 ? 1 : -1
    if face != @face
      @face = face
      @fox.source_rect = [RrArt::SWING * RrArt::HERO_W, face > 0 ? 0 : RrArt::HERO_H, RrArt::HERO_W, RrArt::HERO_H]
    end
    hx = HOOK_X + (x * LONG).to_i
    hy = HOOK_Y + (y * LONG).to_i
    @fox.move(hx - RrArt::HERO_W / 2 - face * 9, hy - 4)
    i = 0
    while i < DOTS
      @dots[i].move(HOOK_X + (hx - HOOK_X) * i / (DOTS - 1) - 1, HOOK_Y + (hy - HOOK_Y) * i / (DOTS - 1) - 1)
      i += 1
    end
  end

  def words(sound)
    @menu.draw do |g|
      g.fill_rect(0, 0, MENU_W, MENU_H, 0x44)
      g.draw_rect(0, 0, MENU_W, MENU_H, 0xD1)
      g.draw_rect(2, 2, MENU_W - 4, MENU_H - 4, 0x88)
      put(g, 158, 6, "時間", "Time", 0xB6)
      put(g, 196, 6, "コイン", "Coins", 0xB6)
      put(g, 248, 6, "宝", "Gems", 0xB6)
      i = 0
      while i < NAMES.size
        row(g, i, 22 + i * 16)
        i += 1
      end
      put(g, 10, 74, "#{@app.ok_name} 始める   #{@app.sound_name} 音 #{sound ? "あり" : "なし"}   #{@app.back_name} やめる", "#{@app.ok_name} play  #{@app.sound_name} sound #{sound ? "on" : "off"}  #{@app.back_name} quit", 0xDB)
    end
  end

  private

  def row(g, i, y)
    g.fill_rect(5, y - 1, MENU_W - 10, 15, 0x88) if i == @at
    return put(g, 18, y, "ステージ#{i + 1}  ？？？", "#{i + 1}  ???", 0x92) if i >= @r.reached
    put(g, 18, y, "ステージ#{i + 1} #{NAMES[i][0]}", "#{i + 1}  #{NAMES[i][1]}", i == @at ? 0xFC : 0xFF)
    return if @r.time(i) == 0
    say(g, 158, y, @app.clock(@r.time(i)), 0xFF)
    say(g, 196, y, "#{@r.coins(i)}/#{@r.all_coins(i)}", 0xFF)
    say(g, 248, y, "#{@r.found(i)}/3", @r.found(i) == 3 ? 0xFC : 0xFF)
  end

  def put(g, x, y, ja, en, color) = say(g, x, y, @ja ? ja : en, color)

  def say(g, x, y, text, color)
    if @ja
      g.set_font(:ja, 12)
    else
      g.set_font(:default)
      y += 2
    end
    g.draw_text(x, y, text, color)
    g.set_font(:default)
  end
end
