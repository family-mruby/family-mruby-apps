# AREA512 runner: the compatibility layer (area512.rb) that lets apps
# written for AREA512 (https://github.com/engneer-hamachan/area512) run on
# Family mruby, and this small window that says what it is and which
# AREA512 apps are installed. The games themselves are separate apps
# (area512_bomb, area512_solitair, ...) that require area512.rb.
class Area512RunnerApp < FmrbApp
  APPS_DIR = "/app/usr"

  def on_create
    @gfx.set_font(:ja, 12)
    draw_screen
  end

  # Installed apps that carry an AREA512 main.manifest.
  def installed_games
    found = []
    return found unless ::Dir.exist?(APPS_DIR)
    names = ::Dir.children(APPS_DIR).sort
    i = 0
    while i < names.size
      n = names[i]
      i += 1
      next if n == "area512_runner"
      found << n if ::File.exist?("#{APPS_DIR}/#{n}/main.manifest")
    end
    found
  end

  def draw_screen
    clear_user_area
    y = 4
    lines = [
      "AREA512 runner",
      "",
      "Runs apps written for AREA512",
      "(PicoRuby OS for M5Stack Cardputer)",
      "as they are. Start a game from",
      "the launcher.",
      "",
      "Installed:"
    ]
    i = 0
    while i < lines.size
      @gfx.draw_text(6, y, lines[i], i == 0 ? theme_accent : theme_fg)
      y += 14
      i += 1
    end
    games = installed_games
    games = ["(none)"] if games.empty?
    i = 0
    while i < games.size && y < @user_area_height - 12
      @gfx.draw_text(14, y, games[i], theme_border)
      y += 14
      i += 1
    end
    @gfx.present
  end

  def on_update
    1000
  end
end
