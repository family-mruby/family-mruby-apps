# A gamepad played as keys. Its presses come to the app as the key events
# on_event already takes, so the game reads one kind of input: the D-pad and
# the left stick are the arrow keys, and the app's pad_key(button) says which
# key a button is on the screen it now shows (nil: none).
#
# Each game carries a copy of this file, as an installed app stands alone;
# keep the copies the same.
class PadKeys
  # The stick counts as pushed from ON, and as let go below OFF (of 127).
  ON = 64
  OFF = 40

  def initialize(app)
    @app = app
    @down = Array.new(16)        # the key each held button was sent as
    @x = 0
    @y = 0
  end

  # Takes any event; one that is not the pad's changes nothing.
  def event(ev)
    case ev[:type]
    when :gamepad_down
      b = ev[:button]
      key = arrow(b) || @app.pad_key(b)
      return unless key
      @down[b] = key
      tell(:key_down, key)
    when :gamepad_up
      # the key it was sent as: the screen may have changed since
      b = ev[:button]
      key = @down[b]
      return unless key
      @down[b] = nil
      tell(:key_up, key)
    when :gamepad_axis
      if ev[:axis] == FmrbConst::GP_AXIS_LX
        @x = lean(@x, ev[:value], FmrbConst::KEY_LEFT, FmrbConst::KEY_RIGHT)
      elsif ev[:axis] == FmrbConst::GP_AXIS_LY
        @y = lean(@y, ev[:value], FmrbConst::KEY_UP, FmrbConst::KEY_DOWN)
      end
    end
  end

  private

  def arrow(b)
    case b
    when FmrbConst::GP_UP then FmrbConst::KEY_UP
    when FmrbConst::GP_DOWN then FmrbConst::KEY_DOWN
    when FmrbConst::GP_LEFT then FmrbConst::KEY_LEFT
    when FmrbConst::GP_RIGHT then FmrbConst::KEY_RIGHT
    end
  end

  # One axis of the stick: was and the answer are -1, 0 or 1.
  def lean(was, v, less, more)
    now = if v <= -ON then -1
          elsif v >= ON then 1
          elsif v > -OFF && v < OFF then 0
          elsif was < 0 && v > 0 || was > 0 && v < 0 then 0
          else was
          end
    return was if now == was
    tell(:key_up, was < 0 ? less : more) if was != 0
    tell(:key_down, now < 0 ? less : more) if now != 0
    now
  end

  def tell(type, key)
    @app.on_event({ type: type, scancode: key, pad: true })
  end
end
