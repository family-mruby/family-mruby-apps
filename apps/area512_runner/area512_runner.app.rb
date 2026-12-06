# AREA512 runner: the compatibility layer (area512.rb and the a512_*.rb
# files) that lets apps written for AREA512
# (https://github.com/engneer-hamachan/area512) run on Family mruby, and
# this small window that says what it is, lists the AREA512 apps that are
# installed and starts one. The apps themselves are separate apps
# (area512_bomb, area512_solitair, ...) that require area512.rb.
class Area512RunnerApp < FmrbApp
  APPS_DIR = "/app/usr"
  TEXT_Y = 4
  LIST_Y = 76
  ROW_H = 14

  def on_create
    @gfx.set_font(:ja, 12)
    @names = ::Dir.exist?(APPS_DIR) ? ::Dir.children(APPS_DIR).sort.join(",") : ""
    @games = installed_games
    @sel = 0
    draw_screen
  end

  # Installed apps that carry an AREA512 main.manifest: [id, path, name].
  def installed_games
    found = []
    return found unless ::Dir.exist?(APPS_DIR)
    names = ::Dir.children(APPS_DIR).sort
    i = 0
    while i < names.size
      n = names[i]
      i += 1
      next if n == "area512_runner"
      dir = "#{APPS_DIR}/#{n}"
      next unless ::File.exist?("#{dir}/main.manifest")
      path = "#{dir}/#{n}.app.rb"
      next unless ::File.exist?(path)
      meta = FmrbApp.app_meta(path)
      title = meta && meta["app_screen_name"] ? meta["app_screen_name"] : n
      found << [n, path, title]
    end
    found
  end

  def draw_screen
    clear_user_area
    y = TEXT_Y
    lines = [
      "AREA512 runner",
      "Runs apps written for AREA512",
      "(PicoRuby OS for M5Stack Cardputer)",
      "as they are.",
      "Installed (Enter or click to start):"
    ]
    i = 0
    while i < lines.size
      @gfx.draw_text(6, y, lines[i], i == 0 ? theme_accent : theme_fg)
      y += ROW_H
      i += 1
    end
    if @games.empty?
      @gfx.draw_text(14, LIST_Y, "(none)", theme_border)
    end
    i = 0
    y = LIST_Y
    while i < @games.size && y < @user_area_height - ROW_H + 2
      if i == @sel
        @gfx.fill_rect(8, y - 1, @user_area_width - 16, ROW_H, theme_accent)
        @gfx.draw_text(14, y, @games[i][2], theme_fg_light)
      else
        @gfx.draw_text(14, y, @games[i][2], theme_fg)
      end
      y += ROW_H
      i += 1
    end
    @gfx.present
  end

  def start_game(i)
    return unless i >= 0 && i < @games.size
    request_run(@games[i][1])
  end

  def on_event(ev)
    if ev[:type] == :key_down
      sc = ev[:scancode]
      if sc == FmrbConst::KEY_UP && @sel > 0
        @sel -= 1
        draw_screen
      elsif sc == FmrbConst::KEY_DOWN && @sel < @games.size - 1
        @sel += 1
        draw_screen
      elsif sc == FmrbConst::KEY_ENTER
        start_game(@sel)
      end
    elsif ev[:type] == :mouse_down
      y = ev[:y]
      return if y < LIST_Y - 1
      i = (y - LIST_Y + 1) / ROW_H
      return unless i >= 0 && i < @games.size
      @sel = i
      draw_screen
      start_game(i)
    end
  end

  # The list is read again when the apps under /app/usr change (one is
  # installed from the store while this window is open, or removed), so it
  # is right whenever the window comes to the front. There is no event for
  # that, so the directory is looked at every 2 s; it costs one listing.
  def on_update
    names = ::Dir.exist?(APPS_DIR) ? ::Dir.children(APPS_DIR).sort.join(",") : ""
    if names != @names
      @names = names
      @games = installed_games
      @sel = @games.size - 1 if @sel >= @games.size
      @sel = 0 if @sel < 0
      draw_screen
    end
    2000
  end
end
