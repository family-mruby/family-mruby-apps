# frozen_string_literal: true

# The browser version decodes a picture fast and once. The baking tools
# (make_maps.rb, bake_gfx.rb), the editor's tiles and the pre-store check
# decode the same art sheets again and again; in the VM most of a bake was
# chunky_png decoding them (about 1.2 s of a 1.7 s bake on the host mruby),
# nearly all of it undoing the scanlines' filters in Ruby loops.
# fmruby-web's fmrb_web/chunky_png does that in C (the same bytes), and a
# decoded picture is kept here by its bytes (the file's whole content,
# compared in full on a hit, so a changed file is decoded again); each
# caller gets a copy of it, so what they draw on it is theirs. On CRuby the
# tools run in processes of their own and nothing is kept.
require "chunky_png"
require "fmrb_web/chunky_png"

module RpgEditor
  module PngCache
    MAX = 64 # pictures kept; the oldest goes first

    @kept = {}

    # A copy of the picture blob decodes to (the block decodes it).
    def self.fetch(klass, blob)
      key = [klass, blob.bytesize, blob.hash]
      hit = @kept[key]
      return hit[1].dup if hit && hit[0] == blob

      img = yield
      @kept.delete(@kept.keys.first) if @kept.size >= MAX
      @kept[key] = [blob.dup, img]
      img.dup
    end

    def self.clear = @kept.clear
  end

  module PngCacheDecoding
    def from_blob(str) = PngCache.fetch(self, str.to_s.b) { super }

    def from_file(filename)
      blob = File.binread(filename)
      PngCache.fetch(self, blob) { from_blob_uncached(blob) }
    end

    private

    def from_blob_uncached(blob) = from_datastream(ChunkyPNG::Datastream.from_blob(blob))
  end

  ChunkyPNG::Image.singleton_class.prepend(PngCacheDecoding)
end
