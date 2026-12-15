# The PC side of engine/bin.rb: writes and reads RdBin files.
#
# An RdBin file is named chunks of raw bytes, so the board can keep a whole
# file in one String and read numbers out of it with getbyte (engine/bin.rb).
# All numbers are little-endian.
#
#   0  4  magic "RDB1"
#   4  1  chunk count n
#   5  3  reserved (0)
#   8  n * 12  table: tag (4 ASCII bytes), offset u32, length u32
#   .. the chunks' bytes, in table order
module RdBinWriter
  MAGIC = "RDB1"

  # chunks: { "TAG4" => String (binary) }, in the order to write them.
  def self.build(chunks)
    head = 8 + chunks.size * 12
    table = +""
    body = +""
    chunks.each do |tag, bytes|
      raise "chunk tag #{tag.inspect} is not 4 ASCII bytes" unless tag.bytesize == 4 && tag.ascii_only?
      table << tag.b << [head + body.bytesize, bytes.bytesize].pack("VV")
      body << bytes.b
    end
    MAGIC.b + [chunks.size, 0, 0, 0].pack("CCCC") + table + body
  end

  def self.write(path, chunks)
    File.binwrite(path, build(chunks))
  end
end

module RdBinReader
  # The chunks of an RdBin file: { "TAG4" => String (binary) }, in file order.
  def self.read(path)
    data = File.binread(path)
    raise "#{path}: not an RdBin file" unless data.byteslice(0, 4) == RdBinWriter::MAGIC
    data.getbyte(4).times.to_h do |i|
      tag, off, len = data.byteslice(8 + i * 12, 12).unpack("a4VV")
      [tag, data.byteslice(off, len)]
    end
  end
end
