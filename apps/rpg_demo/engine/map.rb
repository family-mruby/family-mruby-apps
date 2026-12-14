# rpg_demo engine: RdMap, one made map (scenario/maps/<name>.rdb).
#
# The file is an RdBin (tools/make_maps.rb writes it; the chunks are listed
# there). The tiles go to the board's TileMap, which draws them; what each
# square is (blocked, border) and the exits are read straight from the file's
# String.
#
# Two kinds of coordinates:
#   squares   the bordered map the engine moves in (0, 0 is the border's corner)
#   map's own the map as its source writes it; the scenario and the exits use these
# to_square / from_square turn one into the other.

# TileMap read from a String rather than a file: the packed form is one
# chunk of an RdBin. (load_packed is TileMap's own reader; a TileMap.from_bytes
# in Family mruby would make this subclass unnecessary.)
class RdTileMap < TileMap
  def initialize(bytes)
    load_packed(bytes)
  end
end

class RdMap
  BLOCK = 1
  BORDER = 2
  NO_MAP = 255

  attr_reader :index, :tiles, :tileset, :width, :height, :pad_x, :pad_y

  def initialize(index, path)
    @index = index
    @bin = RdBin.read(path)
    at = @bin.offset("INFO")
    @pad_x = @bin.u16(at)
    @pad_y = @bin.u16(at + 2)
    @tileset = @bin.u8(at + 8)
    @edge = at + 9
    @tiles = RdTileMap.new(@bin.slice("FMAP"))
    @width = @tiles.width       # squares, border included
    @height = @tiles.height
    @cell = @bin.offset("CELL")
    @exits = @bin.offset("EXIT")
    @exit_count = @bin.length("EXIT") / 10
  end

  def to_square(x, y) = [x + @pad_x, y + @pad_y]

  def blocked?(x, y)
    return true if x < 0 || y < 0 || x >= @width || y >= @height
    (@bin.u8(@cell + y * @width + x) & BLOCK) != 0
  end

  def border?(x, y)
    return true if x < 0 || y < 0 || x >= @width || y >= @height
    (@bin.u8(@cell + y * @width + x) & BORDER) != 0
  end

  # The exit on square (x, y): [map index, x, y, direction] with x, y in the
  # target map's own coordinates and direction 255 to keep facing; or nil.
  def exit_at(x, y)
    mx = x - @pad_x
    my = y - @pad_y
    i = 0
    while i < @exit_count
      at = @exits + i * 10
      if @bin.u16(at) == mx && @bin.u16(at + 2) == my
        return [@bin.u8(at + 4), @bin.u16(at + 5), @bin.u16(at + 7), @bin.u8(at + 9)]
      end
      i += 1
    end
    nil
  end

  # Where walking off the map leads, like exit_at, or nil.
  def edge
    to = @bin.u8(@edge)
    return nil if to == NO_MAP
    [to, @bin.u16(@edge + 1), @bin.u16(@edge + 3), @bin.u8(@edge + 5)]
  end
end
