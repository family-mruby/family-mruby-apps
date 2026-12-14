# Draw a made map to a PNG, to look at it on the PC.
#
#   ruby apps/rpg_demo/tools/preview_map.rb MAP OUT.png [--border]
#
# Reads scenario/maps/MAP.rdb and its tiles sheet. Without --border only the
# map as written is drawn; blocked squares get a red dot, exits a yellow one.
require "json"
require "chunky_png"

APP = File.expand_path("..", __dir__)
name, out_path, flag = ARGV
abort "usage: preview_map.rb MAP OUT.png [--border]" unless out_path
data = File.binread(File.join(APP, "scenario", "maps", "#{name}.rdb"))
chunks = {}
data.byteslice(4).unpack1("C").times do |i|
  tag, off, len = data.byteslice(8 + i * 12, 12).unpack("a4VV")
  chunks[tag] = data.byteslice(off, len)
end
pad_x, pad_y, w, h, set = chunks["INFO"].unpack("vvvvC")
fmap = chunks["FMAP"]
bw, bh = fmap.byteslice(6, 4).unpack("vv")
plane = bw * bh
layers = [fmap.byteslice(20, plane).bytes, fmap.byteslice(20 + plane, plane).bytes]
cells = chunks["CELL"].bytes
exits = chunks["EXIT"].bytes.each_slice(10).map { |r| r.pack("C*").unpack("vv") }
game = JSON.parse(File.read(File.join(APP, "scenario", "game.json")))
sheet = ChunkyPNG::Image.from_file(File.join(APP, "scenario", "gfx", "tiles_#{game['tilesets'][set]}.png"))

x0, y0, vw, vh = flag == "--border" ? [0, 0, bw, bh] : [pad_x, pad_y, w, h]
img = ChunkyPNG::Image.new(vw * 16, vh * 16, ChunkyPNG::Color::BLACK)
vh.times do |vy|
  vw.times do |vx|
    i = (y0 + vy) * bw + x0 + vx
    layers.each do |l|
      t = l[i]
      next if t == 0xFF
      sx = (t % 16) * 16
      sy = (t / 16) * 16
      16.times do |yy|
        16.times do |xx|
          c = sheet[sx + xx, sy + yy]
          img[vx * 16 + xx, vy * 16 + yy] = c unless ChunkyPNG::Color.a(c) < 128
        end
      end
    end
    img[vx * 16 + 7, vy * 16 + 7] = ChunkyPNG::Color.rgb(255, 0, 0) if cells[i] & 1 == 1
  end
end
exits.each do |ex, ey|
  px = (ex + pad_x - x0) * 16
  py = (ey + pad_y - y0) * 16
  3.times { |d| 3.times { |e| img[px + 6 + d, py + 6 + e] = ChunkyPNG::Color.rgb(255, 255, 0) } }
end
img.save(out_path)
puts "wrote #{out_path}"
