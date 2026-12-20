# AREA512 Launcher: the compatibility layer (area512.rb and the a512_*.rb
# files) that lets apps written for AREA512
# (https://github.com/engneer-hamachan/area512) run on Family mruby, and
# this small window that says what it is, lists the AREA512 apps it finds
# and starts one.
#
# Where it looks for an AREA512 app (a folder with a main.manifest):
#   /app/usr/<id>/       an app installed from the store (started through
#                        its own .app.rb)
#   /home/area512/...    a folder copied from AREA512's card, down to three
#   /sd/area512/...      levels (/home/area512/home/game/bomb as on the card,
#                        or /sd/area512/bomb), started in the host app
#                        (area512_host.app.rb) with the folder handed over
# The SD card may be missing or pulled out at any time; that place is then
# just empty.
#
# It also makes the File Manager open a main.manifest in the host app: the
# first time it runs, it adds a "manifest" line to the user's table
# (/home/associations.toml) unless that table already says something for
# manifest.
class Area512RunnerApp < FmrbApp
  # Where the store puts apps: this machine's storage, and the SD card when
  # the firmware can say where an app is (FmrbApp.app_dir)
  APPS_DIRS = FmrbApp.respond_to?(:app_dir) ? ["/app/usr", "/mnt/sd/app/usr"] : ["/app/usr"]
  PLACES = ["/home/area512", "/sd/area512"]
  DEPTH = 3
  HOST = (FmrbApp.respond_to?(:app_dir) ? FmrbApp.app_dir : "/app/usr/area512_runner") + "/area512_host.app.rb"
  ASSOC = "/home/associations.toml"
  TEXT_Y = 4
  LIST_Y = 34
  ROW_H = 14

  def on_create
    @gfx.set_font(:ja, 12)
    ensure_association
    @sig = places_signature
    @games = find_apps
    @sel = 0
    @top = 0
    draw_screen
  end

  # ---- finding apps ------------------------------------------------------

  # What is directly in each place, to tell when to look again.
  def places_signature
    s = APPS_DIRS.map { |d| list_dir(d).join(",") }.join("|")
    i = 0
    while i < PLACES.size
      s << "|" << list_dir(PLACES[i]).join(",")
      i += 1
    end
    s
  end

  # A directory's entries, sorted; [] when it is not there (an SD card
  # pulled out raises from the file system: also []).
  def list_dir(dir)
    return [] unless ::Dir.exist?(dir)
    ::Dir.children(dir).sort
  rescue
    []
  end

  def dir?(path)
    ::File.directory?(path)
  rescue
    false
  end

  def file?(path)
    ::File.exist?(path)
  rescue
    false
  end

  # [title, path to start, true when path is an .app.rb]
  def find_apps
    found = []
    names = []
    APPS_DIRS.each { |d| list_dir(d).each { |n| names << n unless names.include?(n) } }
    names = names.sort
    i = 0
    while i < names.size
      n = names[i]
      i += 1
      next if n == "area512_runner"
      dir = FmrbApp.respond_to?(:app_dir_of) ? FmrbApp.app_dir_of(n).to_s : "#{APPS_DIRS[0]}/#{n}"
      next unless file?("#{dir}/main.manifest")
      path = "#{dir}/#{n}.app.rb"
      next unless file?(path)
      meta = FmrbApp.app_meta(path)
      title = meta && meta["app_screen_name"] ? meta["app_screen_name"] : n
      found << [title, path, true]
    end
    i = 0
    while i < PLACES.size
      tag = PLACES[i].start_with?("/sd/") ? "SD" : "home"
      scan(PLACES[i], 1, tag, found)
      i += 1
    end
    found
  end

  # Folders with a main.manifest under dir, down to DEPTH levels; a folder
  # that is an app is not looked into.
  def scan(dir, level, tag, found)
    names = list_dir(dir)
    i = 0
    while i < names.size
      n = names[i]
      i += 1
      next if n.start_with?(".")
      sub = dir + "/" + n
      next unless dir?(sub)
      if file?(sub + "/main.manifest")
        found << ["#{n} (#{tag})", sub, false]
      elsif level < DEPTH
        scan(sub, level + 1, tag, found)
      end
    end
  end

  # ---- the File Manager --------------------------------------------------

  # A "manifest = <host>" line in the user's table, once. A table that
  # already names manifest (the user's own choice, or this line) is left as
  # it is.
  def ensure_association
    text = file?(ASSOC) ? (::File.open(ASSOC, "r") { |f| f.read } || "") : ""
    lines = text.split("\n")
    i = 0
    while i < lines.size
      l = lines[i].strip
      i += 1
      return if l.start_with?("manifest ") || l.start_with?("manifest=")
    end
    add = String.new
    add << "\n" unless text.empty? || text.end_with?("\n")
    add << "# AREA512 Launcher: the File Manager opens an AREA512 app's main.manifest\n"
    add << "manifest = \"#{HOST}\"\n"
    ::File.open(ASSOC, "w") { |f| f.write(text + add) }
    Log.info("area512: added manifest to #{ASSOC}")
  rescue => e
    Log.warn("area512: could not add manifest to #{ASSOC}: #{e.message}")
  end

  # ---- the window --------------------------------------------------------

  def rows
    n = (@user_area_height - LIST_Y) / ROW_H
    n < 1 ? 1 : n
  end

  def draw_screen
    clear_user_area
    @gfx.draw_text(6, TEXT_Y, "AREA512 Launcher", theme_accent)
    @gfx.draw_text(6, TEXT_Y + ROW_H, "AREA512 apps, as they are. r: rescan", theme_fg)
    if @games.empty?
      @gfx.draw_text(14, LIST_Y, "(none)", theme_border)
    end
    @top = @sel if @sel < @top
    @top = @sel - rows + 1 if @sel >= @top + rows
    i = @top
    y = LIST_Y
    while i < @games.size && i < @top + rows
      if i == @sel
        @gfx.fill_rect(8, y - 1, @user_area_width - 16, ROW_H, theme_accent)
        @gfx.draw_text(14, y, @games[i][0], theme_fg_light)
      else
        @gfx.draw_text(14, y, @games[i][0], theme_fg)
      end
      y += ROW_H
      i += 1
    end
    @gfx.present
  end

  def start_game(i)
    return unless i >= 0 && i < @games.size
    g = @games[i]
    if g[2]
      request_run(g[1])
    else
      send_message(FmrbConst::PROC_ID_KERNEL, FmrbConst::MSG_TYPE_APP_CONTROL,
                   { "cmd" => "spawn", "app_name" => HOST, "open_path" => g[1] })
    end
  end

  def rescan
    @sig = places_signature
    @games = find_apps
    @sel = @games.size - 1 if @sel >= @games.size
    @sel = 0 if @sel < 0
    draw_screen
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
      elsif sc == FmrbConst::KEY_ENTER || sc == FmrbConst::KEY_KP_ENTER
        start_game(@sel)
      elsif ev[:character] == 0x72   # r: look again
        rescan
      end
    elsif ev[:type] == :mouse_down
      y = ev[:y]
      return if y < LIST_Y - 1
      i = @top + (y - LIST_Y + 1) / ROW_H
      return unless i >= 0 && i < @games.size && i < @top + rows
      @sel = i
      draw_screen
      start_game(i)
    end
  end

  # The list is read again when what is directly in a place changes (an app
  # installed from the store while this window is open, a folder copied, a
  # card put in or pulled out), so it is right whenever the window comes to
  # the front. There is no event for that, so the places are looked at
  # every 2 s; it costs three listings. A change deeper down: r.
  def on_update
    rescan if places_signature != @sig
    2000
  end
end
