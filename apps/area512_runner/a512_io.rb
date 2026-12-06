# AREA512: the class methods of IO that AREA512's io-console adds. Read by
# the core (area512.rb) on the first call to one. They talk to a terminal
# there; here there is none (the app draws on its window), so they answer as
# picoruby's io-console does with a terminal that does not answer ("dumb").
# IO.open is this machine's own.

IO.singleton_class.__send__(:remove_method, :method_missing)

class IO
  # [row, column] of the terminal's cursor: none here.
  def self.get_cursor_position
    [0, 0]
  end

  # The terminal's kind, as ENV["TERM"]: "dumb", at once (nothing answers).
  def self.wait_terminal(timeout: 65535)
    "dumb"
  end

  # Clear the terminal: here the app's screen, in the theme's background.
  def self.clear_screen
    Display.fill_screen(Widget.theme_background)
    nil
  end
end
