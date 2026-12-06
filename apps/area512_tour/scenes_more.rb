# AREA512 tour -- scenes for File and Dir, IO's class methods and the rest
# of Display, Sandbox, and Area512.run_next.

require 'sandbox'
require 'area512'

class Tour
  FILES_DIR = "/tour/files" unless const_defined?(:FILES_DIR)
  NEXT_PATH = "/tour/next.rb" unless const_defined?(:NEXT_PATH)
  # What run_next runs after the tour: one screen, then back.
  NEXT_SOURCE = "sp = BandedSprite.new(12)\n" \
                "while sp.draw\n" \
                "  sp.fill(Widget.theme_background)\n" \
                "  Widget.splash(sp, \"RUN NEXT\", \"/tour/next.rb ran after the tour\")\n" \
                "  Widget.text_center(sp, 100, \"any key: close\")\n" \
                "end\n" \
                "STDIN.getch\n" \
                "sp.delete\n" unless const_defined?(:NEXT_SOURCE)

  def visit_files
    @files = []
    Dir.mkdir(FILES_DIR) unless Dir.exist?(FILES_DIR)
    f = File.new(FILES_DIR + "/a.txt", "w")
    f.write("written with File.new")
    f.close
    File.open(FILES_DIR + "/b.txt", "w") { |g| g.write("written with File.open") }
    File.unlink(FILES_DIR + "/c.txt") if File.exist?(FILES_DIR + "/c.txt")
    File.rename(FILES_DIR + "/b.txt", FILES_DIR + "/c.txt")
    Dir.mkdir(FILES_DIR + "/sub") unless Dir.exist?(FILES_DIR + "/sub")
    @files_sub = Dir.exist?(FILES_DIR + "/sub")
    Dir.rmdir(FILES_DIR + "/sub")
    names = []
    Dir.open(FILES_DIR) do |d|
      while n = d.read
        names.push(n) if n.end_with?(".txt")
      end
    end
    d = Dir.new(FILES_DIR)
    d.close
    names.sort!
    @files = names
    @files_c = File.open(FILES_DIR + "/c.txt", "r") { |g| g.read }
    @files_kind = File.file?(FILES_DIR + "/a.txt").to_s + " " + File.directory?(FILES_DIR).to_s
  rescue => e
    @message = e.message
  end

  def draw_files
    Widget.header(@sp, "FILE + DIR", FILES_DIR)
    rows = [
      "Dir.open/read: " + @files.join(" "),
      "File.rename -> c.txt: " + @files_c.to_s,
      "file? directory?: " + @files_kind.to_s,
      "Dir.mkdir/exist?/rmdir: " + @files_sub.to_s
    ]
    y = 24
    i = 0
    while i < rows.length
      @sp.text(6, y, rows[i], Widget.theme_text)
      y += 16
      i += 1
    end
    footer
  end

  def visit_io
    @cursor = IO.get_cursor_position
    @term = IO.wait_terminal(timeout: 1)
    io = IO.open(0, "r")
    @io_class = io.class.to_s
    @hwclock = Machine.get_hwclock
    Display.brightness = 200
    Display.console
  end

  def draw_io
    Widget.header(@sp, "IO + DISPLAY", "c: clear  s: full")
    rows = [
      "IO.get_cursor_position " + @cursor.to_s,
      "IO.wait_terminal " + @term.to_s + "  IO.open(0) " + @io_class.to_s,
      "Machine.get_hwclock " + @hwclock.to_s,
      "brightness = 200, console, full_screen"
    ]
    y = 24
    i = 0
    while i < rows.length
      @sp.text(6, y, rows[i], Widget.theme_text)
      y += 16
      i += 1
    end
    footer
  end

  def io_key(key)
    if key == "c"
      IO.clear_screen
      Machine.delay_ms(400)
      @message = "cleared"
    elsif key == "s"
      Display.full_screen
      @message = "full_screen"
    end
  end

  def visit_sandbox
    sb = Sandbox.new("tour")
    sb.compile("6 * 7")
    sb.execute
    sb.wait(timeout: 2000)
    @sb_result = sb.result
    sb.area512_release_mrc_irep
    sb.cleanup
    sb = Sandbox.new("tour")
    sb.compile("raise 'from the sandbox'")
    sb.execute
    sb.wait(timeout: 2000)
    @sb_error = sb.area512_exception_message.to_s
    sb.error = nil
    sb.cleanup
    SD.write("/tour/sb/main.manifest", "one.mrb\n")
    SD.write("/tour/sb/one.rb", "$tour_sb = 'load_manifest ran one.rb'\n")
    sb = Sandbox.new("tour")
    $tour_sb = nil
    @sb_manifest = sb.load_manifest("/tour/sb", "/tour/sb/main.manifest", join: true).to_s
    @sb_ran = $tour_sb.to_s
    @sb_prepare = sb.area512_prepare_task_for_run("/tour/sb/one.rb")
    sb.area512_release_kept_code
    sb.cleanup
    sb = Sandbox.new("tour")
    $tour_sb = nil
    sb.load_file("/tour/sb/one.rb", join: true)
    sb.compile("loop { sleep_ms 10 }")
    sb.execute
    sb.suspend
    st = sb.state.to_s
    sb.resume
    sb.stop
    @sb_state = st + " " + sb.state.to_s + " load_file " + ($tour_sb ? "ok" : "-")
    begin
      sb.free_parser
    rescue NotImplementedError
      nil
    end
    sb.terminate
  rescue => e
    @message = e.message
  end

  def draw_sandbox
    Widget.header(@sp, "SANDBOX", "")
    rows = [
      "6 * 7 -> " + @sb_result.to_s,
      "exception: " + @sb_error.to_s,
      "load_manifest: " + @sb_manifest.to_s,
      "  " + @sb_ran.to_s,
      "prepare_task_for_run: " + @sb_prepare.to_s,
      "state: " + @sb_state.to_s
    ]
    y = 24
    i = 0
    while i < rows.length
      @sp.text(6, y, rows[i], Widget.theme_text)
      y += 16
      i += 1
    end
    footer
  end

  def draw_run_next
    Widget.header(@sp, "RUN NEXT", NEXT_PATH)
    @sp.text(6, 24, "r: Area512.run_next(\"" + NEXT_PATH + "\")", Widget.theme_text)
    @sp.text(6, 40, "c: run_next(\"\") cancels it", Widget.theme_text)
    @sp.text(6, 56, "It runs when the tour quits (q).", Widget.theme_text)
    @sp.text(6, 72, "next: " + (@next_set ? NEXT_PATH : "none"), Widget.theme_emphasis)
    footer
  end

  def run_next_key(key)
    if key == "r"
      SD.write(NEXT_PATH, NEXT_SOURCE)
      Area512.run_next(NEXT_PATH)
      @next_set = true
    elsif key == "c"
      Area512.run_next("")
      @next_set = false
    end
  end
end
