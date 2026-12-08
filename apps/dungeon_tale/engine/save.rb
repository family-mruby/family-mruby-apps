# dungeon_tale engine: the saved journey, one JSON file.
#
# The game decides what goes in (DtGame#save_data); this only reads and
# writes it. A new save is written beside the old one and then put in its
# place, so a save cut short never spoils the last good one.
class DtSave
  def initialize(path)
    @path = path
  end

  # The saved Hash, or nil when there is none (or it cannot be read).
  def read
    return nil unless ::File.exist?(@path)
    text = ::File.open(@path, "r") { |f| f.read }
    data = DtJson.parse(text)     # engine/json.rb: the board's JSON.parse is slow
    data.is_a?(Hash) ? data : nil
  rescue StandardError
    puts "dungeon_tale: save unreadable, starting anew"
    nil
  end

  def write(data)
    tmp = @path + ".tmp"
    ::File.open(tmp, "w") { |f| f.write(::JSON.generate(data)) }
    ::File.delete(@path) if ::File.exist?(@path)
    ::File.rename(tmp, @path)
  end

  # Forget the journey.
  def erase
    ::File.delete(@path) if ::File.exist?(@path)
  end
end
