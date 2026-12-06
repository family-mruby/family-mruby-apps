# AREA512 tour -- the loop: draw the scene, read a key, act on it.

class Tour
  def render
    @sp.fill(Widget.theme_background)
    case @scene
    when 0 then draw_title
    when 1 then draw_display
    when 2 then draw_sprite
    when 3 then draw_banded
    when 4 then draw_keys
    when 5 then draw_rng_machine
    when 6 then draw_sd
    when 7 then draw_theme
    when 8 then draw_bars
    when 9 then draw_text
    when 10 then draw_panels
    when 11 then draw_table
    when 12 then draw_indicators
    when 13 then draw_charts
    when 14 then draw_controls
    when 15 then draw_list
    when 16 then draw_view
    when 17 then draw_modals
    when 18 then draw_sprite_box
    when 19 then draw_dot_scene
    when 20 then draw_quaternary
    when 21 then draw_files
    when 22 then draw_io
    when 23 then draw_sandbox
    when 24 then draw_run_next
    when 25 then draw_end
    end
  end

  def draw
    @frame += 1
    while @sp.draw
      render
    end
    push_sprites if @scene == 2
    push_box_sprites if @scene == 18
    push_quaternary if @scene == 20
  end

  def enter_scene
    @message = ""
    if @scene == 4
      STDIN.echo = false
      STDIN.raw!
    else
      STDIN.cooked!
    end
    regenerate if @scene == 5
    machine_calls if @scene == 5
    visit_sd if @scene == 6
    visit_files if @scene == 21
    visit_io if @scene == 22
    visit_sandbox if @scene == 23
  end

  def handle(key)
    if key == "q"
      @quit = true
    elsif key == "n" || key == "RIGHT"
      @scene = (@scene + 1) % SCENES.length
      enter_scene
    elsif key == "p" || key == "LEFT"
      @scene = (@scene - 1) % SCENES.length
      enter_scene
    else
      handle_scene(key)
    end
  end

  def handle_scene(key)
    case @scene
    when 1
      fill_once if key == "f"
    when 5
      regenerate if key == "r"
    when 9
      @marquee += 12 if key == "m"
    when 12, 13
      @value = (@value + 10) % 11 if key == "h"
      @value = (@value + 1) % 11 if key == "l"
    when 14
      handle_controls(key)
    when 15
      return if @list.handle(key)
      @list.toggle_mark if key == "m"
      @list.clear if key == "x"
      @message = "marked: " + @list.marked?(@list.index).to_s if key == "m"
    when 16
      @view.handle(key)
    when 19
      handle_dot(key)
    when 22
      io_key(key)
    when 24
      run_next_key(key)
    when 17
      if key == " " || key == "ENTER"
        i = Widget.menu(@sp, "MODALS", ["Input", "Number", "Confirm", "Dialog", "Menu", "Alert"], 0)
        run_modal(i) if i
      end
    end
  end

  def handle_controls(key)
    if key == "j" || key == "DOWN"
      @focus = (@focus + 1) % 5
    elsif key == "k" || key == "UP"
      @focus = (@focus + 4) % 5
    elsif key == " " || key == "ENTER"
      @checked = !@checked if @focus == 1
      @radio = !@radio if @focus == 2
      @toggle = !@toggle if @focus == 3
      @spinner = (@spinner + 1) % SPINNER_VALUES.length if @focus == 4
      @message = "pressed" if @focus == 0
    end
  end

  def read_key
    if @scene == 4
      keys = read_raw_key
      @keys = keys
      k = keys[0]
      return "RIGHT" if keys.length == 3 && keys[2] == "C"
      return "LEFT" if keys.length == 3 && keys[2] == "D"
      return k
    end
    key = ""
    STDIN.raw do
      key = Widget.read_key
    end
    key
  end

  def run
    Display.fill_screen(Widget.theme_background)
    @sp = BandedSprite.new(12)
    begin
      until @quit
        draw
        handle(read_key)
      end
    ensure
      STDIN.cooked { nil }
      SD.unmount
      @sp.delete if @sp
      @list.delete if @list
      @view.delete if @view
      @heart.delete if @heart
      @edited.delete if @edited
      Display.fill_screen(Widget.theme_background)
    end
  end
end

Tour.new.run
