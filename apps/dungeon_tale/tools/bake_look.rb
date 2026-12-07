# Bake a look: textures -> the view's panels, in perspective, into one PNG.
#
#   ruby apps/dungeon_tale/tools/bake_look.rb stone
#
# Reads apps/dungeon_tale/art/<look>/look.json and its textures; writes
# apps/dungeon_tale/scenario/gfx/look_<look>.png, laid out as DtLayout says. Runs on
# the PC only (chunky_png); the app is never given this file.
#
# Every pixel is darkened with its distance (fog) and rounded to RGB332,
# the screen's colours, with an ordered dither so the fog has no bands.
# Pixels outside a panel's shape, and see-through pixels of a texture
# (the gate's), stay transparent.
require "json"
require "chunky_png"

APP = File.expand_path("..", __dir__)
load File.join(APP, "engine", "layout.rb")

# One texture, sampled by (u, v) in cells; it repeats `repeat` times a cell.
class Texture
  def initialize(path, repeat)
    @img = ChunkyPNG::Image.from_file(path)
    @repeat = repeat
  end

  # The colour at (u, v), as [r, g, b, a] (0..255), wrapping around.
  def at(u, v)
    x = ((u * @repeat) % 1.0 * @img.width).floor
    y = ((v * @repeat) % 1.0 * @img.height).floor
    c = @img[x, y]
    [ChunkyPNG::Color.r(c), ChunkyPNG::Color.g(c), ChunkyPNG::Color.b(c), ChunkyPNG::Color.a(c)]
  end
end

class Baker
  BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
  KIND_NAMES = { 1 => "wall", 2 => "door", 3 => "gate" }

  def initialize(look_dir)
    spec = JSON.parse(File.read(File.join(look_dir, "look.json")))
    @fog = spec["fog"] || 0.45
    @tex = {}
    spec["textures"].each do |name, t|
      @tex[name] = Texture.new(File.join(look_dir, t["file"]), t["repeat"] || 1)
    end
    @lay = DtLayout.new
    @out = ChunkyPNG::Image.new(DtLayout::ATLAS_W, @lay.atlas_height, ChunkyPNG::Color::TRANSPARENT)
  end

  def bake(path)
    background
    (1..DtLayout::KINDS).each do |kind|
      tex = @tex.fetch(KIND_NAMES[kind])
      (1..DtLayout::DEPTH).each { |f| front(kind, f, tex) }
      (0...DtLayout::DEPTH).each do |d|
        side(kind, d, true, tex)
        side(kind, d, false, tex)
      end
    end
    @out.save(path, :best_compression)
  end

  private

  # Ceiling and floor of the whole view. A row between frames d and d + 1
  # is at depth d + s; across it, u counts cells from the corridor's edge.
  def background
    l = @lay
    i = l.background
    cy = l.height / 2
    (0...l.height).each do |y|
      floor = y >= cy
      d, s = depth_of_row(y, floor)
      (0...l.width).each do |x|
        next put(i, x, y, nil, 0) unless d
        xl = lerp(l.x0[d], l.x0[d + 1], s)
        xr = lerp(l.x1[d], l.x1[d + 1], s)
        u = (x + 0.5 - xl) / (xr - xl + 1)
        put(i, x, y, @tex[floor ? "floor" : "ceiling"].at(u, s), d + s)
      end
    end
  end

  # [d, s] for a row of the floor (or ceiling), or nil beyond the last frame.
  def depth_of_row(y, floor)
    l = @lay
    (0...DtLayout::DEPTH).each do |d|
      if floor
        near = l.y1[d]
        far = l.y1[d + 1]
        return [d, (near - y + 0.5) / (near - far)] if y <= near && y > far
      else
        near = l.y0[d]
        far = l.y0[d + 1]
        return [d, (y - near + 0.5) / (far - near)] if y >= near && y < far
      end
    end
    nil
  end

  # A wall facing us at frame f.
  def front(kind, f, tex)
    i = @lay.front(kind, f)
    w = @lay.panel_w(i)
    h = @lay.panel_h(i)
    (0...h).each do |py|
      (0...w).each do |px|
        put(i, px, py, tex.at((px + 0.5) / w, (py + 0.5) / h), f)
      end
    end
  end

  # A wall along the corridor at depth d: a trapezoid from frame d (near)
  # to frame d + 1 (far). s runs 0 (near) .. 1 (far) across it.
  def side(kind, d, left, tex)
    l = @lay
    i = l.side(kind, d, left)
    w = l.panel_w(i)
    h = l.panel_h(i)
    (0...w).each do |px|
      s = left ? (px + 0.5) / w : (w - px - 0.5) / w
      top = lerp(l.y0[d], l.y0[d + 1], s)
      bottom = lerp(l.y1[d], l.y1[d + 1], s)
      u = left ? s : 1.0 - s
      (0...h).each do |py|
        y = l.y0[d] + py
        if y + 0.5 < top || y + 0.5 > bottom + 1
          put(i, px, py, nil, 0)
        else
          put(i, px, py, tex.at(u, (y + 0.5 - top) / (bottom - top + 1)), d + s)
        end
      end
    end
  end

  def lerp(a, b, s)
    a + (b - a) * s
  end

  # Write pixel (px, py) of panel i: colour rgba at depth t (nil: see-through).
  def put(i, px, py, rgba, t)
    ax = @lay.atlas_x(i) + px
    ay = @lay.atlas_y(i) + py
    if rgba.nil? || rgba[3] < 128
      @out[ax, ay] = ChunkyPNG::Color::TRANSPARENT
      return
    end
    k = 1.0 / (1.0 + @fog * t)
    dither = (BAYER[ay & 3][ax & 3] + 0.5) / 16.0 - 0.5
    r = level(rgba[0] * k, 7, dither)
    g = level(rgba[1] * k, 7, dither)
    b = level(rgba[2] * k, 3, dither)
    b = 0 if r == 0 && g == 0 && b == 1          # 0x01 is the see-through colour
    @out[ax, ay] = ChunkyPNG::Color.rgb(r * 255 / 7, g * 255 / 7, b * 255 / 3)
  end

  # 0..255 -> 0..max, rounded with a dither offset in -0.5..0.5.
  def level(v, max, dither)
    n = (v * max / 255.0 + dither).round
    n.clamp(0, max)
  end
end

look = ARGV[0] or abort "usage: bake_look.rb <look>"
dir = File.join(APP, "art", look)
abort "no #{dir}/look.json" unless File.exist?(File.join(dir, "look.json"))
out = File.join(APP, "scenario", "gfx", "look_#{look}.png")
Baker.new(dir).bake(out)
puts "wrote #{out} (#{DtLayout::ATLAS_W}x#{DtLayout.new.atlas_height}, #{File.size(out)} bytes)"
