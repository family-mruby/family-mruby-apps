# AREA512 host: runs an AREA512 app from a folder it is handed (one with a
# main.manifest), as copied from AREA512's card -- under /home/area512/, on
# the SD card under /sd/area512/, anywhere the File Manager opens a
# main.manifest. Not in the launcher: the AREA512 launcher (and the File
# Manager, through the association) start it with the folder, which the
# kernel hands over as a file_selected control message (spawn's open_path).
# (where this app is: FmrbApp.app_dir; firmware before it has none: /app/usr/area512_runner)
require (FmrbApp.respond_to?(:app_dir) ? FmrbApp.app_dir : "/app/usr/area512_runner") + "/area512"

class Area512Host < Area512App
  # How long to wait for the folder before saying how to start this.
  WAIT_MS = 3000

  def on_control(msg)
    return nil unless msg["cmd"] == "file_selected"
    path = msg["path"].to_s
    @a512_open = path unless path.empty?
    nil
  end

  # The folder (or main.manifest, or .rb) handed over; until then wait.
  def a512_source
    left = WAIT_MS
    while !@a512_open
      raise Area512::Quit, "window closed" unless running?
      if left <= 0
        raise RuntimeError, "No AREA512 app was given. Start one from AREA512 Launcher."
      end
      sleep_ms 20
      left -= 20
    end
    @a512_open
  end
end
