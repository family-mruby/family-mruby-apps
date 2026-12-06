# AREA512: File and Dir on AREA512's paths. Read by the core (area512.rb)
# when an app's file uses File or Dir.
#
# On AREA512 the card is the root: File.open("/data/writer/a.txt") is on
# the card. Here every absolute path an app gives File and Dir goes under
# Area512::SD_ROOT (Area512.path; one already there, or under /app/ or
# /sd/, stays). The methods this machine has are kept as _fm_<name>, which
# the layer uses for its own paths (Area512.read and the rest).

class << File
  alias_method :_fm_new, :new
  alias_method :_fm_exist?, :exist?
  alias_method :_fm_file?, :file?
  alias_method :_fm_directory?, :directory?
  alias_method :_fm_unlink, :unlink
  alias_method :_fm_rename, :rename
  alias_method :_fm_size, :size
end

class File
  # File.open calls new, so it follows.
  def self.new(path, mode = "r", perm = 0666)
    _fm_new(path.is_a?(Integer) ? path : Area512.path(path), mode, perm)
  end

  def self.exist?(path)
    _fm_exist?(Area512.path(path))
  end

  def self.file?(path)
    _fm_file?(Area512.path(path))
  end

  def self.directory?(path)
    _fm_directory?(Area512.path(path))
  end

  def self.unlink(path)
    _fm_unlink(Area512.path(path))
  end

  def self.delete(path)
    _fm_unlink(Area512.path(path))
  end

  def self.rename(from, to)
    _fm_rename(Area512.path(from), Area512.path(to))
  end

  def self.size(path)
    _fm_size(Area512.path(path))
  end
end

class << Dir
  alias_method :_fm_new, :new
  alias_method :_fm_exist?, :exist?
  alias_method :_fm_mkdir, :mkdir
  alias_method :_fm_rmdir, :rmdir
  alias_method :_fm_children, :children
end

class Dir
  # Dir.open calls new, so it follows.
  def self.new(path)
    _fm_new(Area512.path(path))
  end

  def self.exist?(path)
    _fm_exist?(Area512.path(path))
  end

  def self.mkdir(path, mode = 0777)
    _fm_mkdir(Area512.path(path), mode)
  end

  def self.rmdir(path)
    _fm_rmdir(Area512.path(path))
  end

  def self.delete(path)
    _fm_rmdir(Area512.path(path))
  end

  def self.children(path)
    _fm_children(Area512.path(path))
  end
end

# The card's /data, where AREA512's tools keep their files (Writer, Calc,
# Slide and Scheduler make their own folder in it with a plain Dir.mkdir).
d = Area512::SD_ROOT
Dir._fm_mkdir(d) unless Dir._fm_exist?(d)
Dir._fm_mkdir(d + "/data") unless Dir._fm_exist?(d + "/data")
