# frozen_string_literal: true

# Cut a rectangle out of a screenshot PNG and write it as a PNG of its own:
# an app's window for its store picture (apps/<id>/<id>.png). Shared by
# `fmrb_dev.rb crop` and the MCP screenshot tool. Standard library only.

require "fileutils"
require_relative "../gen_thumb"

module FmrbDev
  module Crop
    # Writes the x,y w x h part of src to out. Returns [w, h, src_w, src_h].
    # Raises FmrbDev::Error when the rectangle is not inside the picture.
    def self.write(src, x, y, w, h, out)
      sw, sh, rows = FmrbPng.read_rgb(src)
      if w < 1 || h < 1 || x.negative? || y.negative? || x + w > sw || y + h > sh
        raise Error, "crop #{x},#{y} #{w}x#{h} is not inside the #{sw}x#{sh} screen"
      end
      px = (y...(y + h)).map { |r| rows[r].byteslice(x * 3, w * 3).unpack("C*").each_slice(3).to_a }
      FileUtils.mkdir_p(File.dirname(out))
      GenThumb.write_png(out, px)
      [w, h, sw, sh]
    end
  end
end
