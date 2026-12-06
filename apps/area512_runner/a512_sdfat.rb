# AREA512 'area512-sdfat': the microSD card, rooted at Area512::SD_ROOT.
# Read by the core (area512.rb) on require 'area512-sdfat' or on the first
# use of SD.

module SD
  def self._path(path)
    p = path.to_s
    p = "/" + p unless p.start_with?("/")
    Area512::SD_ROOT + p
  end

  def self._mkdirs(dir)
    parts = dir.split("/")
    cur = ""
    i = 0
    while i < parts.size
      part = parts[i]
      i += 1
      next if part.empty?
      cur = cur + "/" + part
      ::Dir.mkdir(cur) unless ::Dir.exist?(cur)
    end
  end

  def self.mount
    _mkdirs(Area512::SD_ROOT)
    true
  end

  def self.unmount
    nil
  end

  def self.exist?(path)
    ::File.exist?(_path(path))
  end

  def self.read(path)
    p = _path(path)
    raise RuntimeError, "SD.read: #{path} not found" unless ::File.exist?(p)
    ::File.open(p, "r") { |f| f.read } || ""
  end

  def self.write(path, content)
    p = _path(path)
    i = p.rindex("/")
    _mkdirs(p[0, i]) if i && i > 0
    s = content.to_s
    ::File.open(p, "w") { |f| f.write(s) }
    s.bytesize
  end
end
