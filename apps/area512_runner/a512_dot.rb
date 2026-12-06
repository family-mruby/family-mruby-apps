# AREA512 'area512-dot': Dot, the .a5d dot images and their editor
# (a C gem on AREA512, components/area512/mrbgems/picoruby-area512-dot,
# written again here in Ruby with the same file format, rules and screen).
#
# .a5d: "A5DI", version 1, width, height, palette count (1..16); then the
# palette as RGB565 little endian; then the pixels, two 4-bit indices a
# byte (left one in the high nibble), width / 2 bytes a row; then the
# hitbox bits, (width + 7) / 8 bytes a row, leftmost dot in the top bit
# (a file without them reads as no hitbox). Index 0 is transparent.
#
# Paths are on the card, rooted at Area512::SD_ROOT as SD's.

Dot.singleton_class.__send__(:remove_method, :method_missing)

class Dot
  # Index 0 is transparent and never drawn.
  DEFAULT_PALETTE = [
    0x0000, 0xFFFF, 0xFAA8, 0xFE66, 0x3FE0, 0x367F, 0xC61F, 0xFB3F,
    0x0000, 0x8410, 0xFC40, 0x0400, 0x0010, 0x8010, 0x8A22, 0xC618
  ]

  attr_reader :width, :height, :painted_left, :painted_top, :painted_right,
              :painted_bottom

  def self._path(path)
    p = path.to_s
    p = p[1, p.length - 1] while p.start_with?("/")
    raise RuntimeError, "cannot open dot image" if p.index("..")
    p.empty? ? Area512::SD_ROOT : Area512::SD_ROOT + "/" + p
  end

  def self.rgb565_to_888(v)
    r = ((v >> 11) & 0x1F) * 255
    g = ((v >> 5) & 0x3F) * 255
    b = (v & 0x1F) * 255
    (((r + 15) / 31) << 16) | (((g + 31) / 63) << 8) | ((b + 15) / 31)
  end

  # The file's bytes, or the reason it cannot be a dot image.
  def self._read(path)
    p = _path(path)
    raise RuntimeError, "cannot open dot image" unless ::File.exist?(p)
    data = ::File.open(p, "r") { |f| f.read } || ""
    raise RuntimeError, "empty dot image" if data.bytesize == 0
    if data.bytesize < 8 || data.byteslice(0, 4) != "A5DI"
      raise RuntimeError, "not a dot image"
    end
    raise RuntimeError, "unsupported dot image version" if data.getbyte(4) != 1
    data
  end

  def self.load(path)
    new._parse(_read(path))
  end

  def self.blank(w, h)
    new._blank(w, h)
  end

  def _parse(data)
    w = data.getbyte(5)
    h = data.getbyte(6)
    n = data.getbyte(7)
    raise RuntimeError, "invalid palette color count" if n < 1 || n > 16
    pb = (w / 2) * h
    hb = (w + 7) / 8 * h
    raise RuntimeError, "dot image is truncated" if pb <= 0
    pal = []
    at = 8
    i = 0
    while i < n
      raise RuntimeError, "dot image is truncated" if at + 2 > data.bytesize
      pal << (data.getbyte(at) | (data.getbyte(at + 1) << 8))
      at += 2
      i += 1
    end
    raise RuntimeError, "dot image is truncated" if at + pb > data.bytesize
    px = data.byteslice(at, pb)
    hit = data.byteslice(at + pb, hb) || ""
    hit = "\0" * hb if hit.bytesize != hb
    _setup(w, h, pal, px + hit)
  end

  def _blank(w, h)
    pb = (w / 2) * h
    raise RuntimeError, "dot image is truncated" if pb <= 0
    _setup(w, h, DEFAULT_PALETTE.dup, "\0" * (pb + (w + 7) / 8 * h))
  end

  def _setup(w, h, pal, bytes)
    @width = w
    @height = h
    @pal = pal
    @bytes = bytes
    @pb = (w / 2) * h
    @hrow = (w + 7) / 8
    @rgb = []
    i = 0
    while i < pal.size
      @rgb << Dot.rgb565_to_888(pal[i])
      i += 1
    end
    _bounds
    self
  end

  def _palette_count
    @pal.size
  end

  def _rgb(i)
    @rgb[i]
  end

  def _index(x, y)
    return 0 if x < 0 || x >= @width || y < 0 || y >= @height
    b = @bytes.getbyte(y * (@width / 2) + x / 2)
    x % 2 == 0 ? (b >> 4) & 0x0F : b & 0x0F
  end

  def _set_index(x, y, c)
    return if x < 0 || x >= @width || y < 0 || y >= @height
    i = y * (@width / 2) + x / 2
    b = @bytes.getbyte(i)
    b = x % 2 == 0 ? (b & 0x0F) | ((c & 0x0F) << 4) : (b & 0xF0) | (c & 0x0F)
    @bytes.setbyte(i, b)
  end

  def _hit?(x, y)
    return false if x < 0 || x >= @width || y < 0 || y >= @height
    ((@bytes.getbyte(@pb + y * @hrow + x / 8) >> (7 - x % 8)) & 1) == 1
  end

  def _set_hit(x, y, on)
    return if x < 0 || x >= @width || y < 0 || y >= @height
    i = @pb + y * @hrow + x / 8
    m = 1 << (7 - x % 8)
    b = @bytes.getbyte(i)
    @bytes.setbyte(i, on ? b | m : b & (0xFF ^ m))
  end

  # painted_* and the hitbox's bounds, as the file is read.
  def _bounds
    pl = @width
    pt = @height
    pr = -1
    pbm = -1
    hl = @width
    ht = @height
    hr = -1
    hbm = -1
    y = 0
    while y < @height
      x = 0
      while x < @width
        if _index(x, y) != 0
          pl = x if x < pl
          pr = x if x > pr
          pt = y if y < pt
          pbm = y if y > pbm
        end
        if _hit?(x, y)
          hl = x if x < hl
          hr = x if x > hr
          ht = y if y < ht
          hbm = y if y > hbm
        end
        x += 1
      end
      y += 1
    end
    if pr < 0
      pl = 0
      pt = 0
    end
    if hr < 0
      hl = 0
      ht = 0
    end
    @painted_left = pl
    @painted_top = pt
    @painted_right = pr
    @painted_bottom = pbm
    @hit_box = [hl, ht, hr, hbm]
  end

  def _save(path)
    p = Dot._path(path)
    out = "A5DI" + 1.chr + @width.chr + @height.chr + @pal.size.chr
    i = 0
    while i < @pal.size
      out << (@pal[i] & 0xFF).chr << (@pal[i] >> 8).chr
      i += 1
    end
    out << @bytes
    ::File.open(p, "w") { |f| f.write(out) }
  rescue IOError, RuntimeError
    raise RuntimeError, "cannot write dot image"
  end

  # Draw on a sprite at (x, y); index 0 is left out. A run of one colour in
  # a row is one fill_rect (AREA512 draws dot by dot; the result is the same).
  def push(sprite, x, y)
    unless sprite.respond_to?(:fill_rect) && sprite.respond_to?(:_font_size)
      raise TypeError, "expected Sprite"
    end
    return nil unless @bytes
    dy = 0
    while dy < @height
      dx = 0
      while dx < @width
        c = _index(dx, dy)
        n = 1
        n += 1 while dx + n < @width && _index(dx + n, dy) == c
        sprite.fill_rect(x + dx, y + dy, n, 1, @rgb[c] || 0) if c != 0
        dx += n
      end
      dy += 1
    end
    nil
  end

  def delete
    @bytes = nil
    nil
  end

  def _dot?(x, y, use_hitbox)
    use_hitbox ? _hit?(x, y) : _index(x, y) != 0
  end

  def _box(use_hitbox)
    use_hitbox ? @hit_box : [@painted_left, @painted_top, @painted_right, @painted_bottom]
  end

  def self.overlap?(first, first_x, first_y, second, second_x, second_y, use_hitbox = false)
    raise TypeError, "expected Dot" unless first.is_a?(Dot) && second.is_a?(Dot)
    hb = use_hitbox ? true : false
    b = first._box(hb)
    y = b[1]
    while y <= b[3]
      x = b[0]
      while x <= b[2]
        if first._dot?(x, y, hb) && second._dot?(first_x + x - second_x, first_y + y - second_y, hb)
          return true
        end
        x += 1
      end
      y += 1
    end
    false
  end

  # The dot editor (core/dot_editor.c, dot_draw.c; a512_dot_edit.rb, read
  # on the first edit): a 32x32 image only; an empty file starts blank. It
  # keeps the keys until q; s saves.
  def self.edit(path)
    begin
      dot = load(path)
    rescue RuntimeError => e
      raise e unless e.message == "empty dot image"
      dot = blank(32, 32)
    end
    raise RuntimeError, "Unsupported size" unless dot.width == 32 && dot.height == 32
    Area512.need("a512_dot_edit")
    Area512::DotEditor.new(dot, path).run
    nil
  end
end
