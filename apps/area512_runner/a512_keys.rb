# AREA512: the parts of Widget and Dot that wait for keys. Read by the core
# (area512.rb) on the first call to one of them.
#
# The rest of Widget and Dot is the firmware's, in C. These wait for keys,
# which come to this VM's loop (Area512App#on_event): a C function cannot
# wait for them (a task does not switch inside a C call). So the firmware
# keeps the open modal and the dot editor, and the loops here read the keys
# and hand each one over.

Widget.singleton_class.__send__(:remove_method, :method_missing)
Dot.singleton_class.__send__(:remove_method, :method_missing)

class Widget
  # One key: "UP" "DOWN" "LEFT" "RIGHT" "ENTER" "ESC" "BS" or the byte
  # (AREA512 core/key.c: after ESC, "[" within 40 ms starts a sequence).
  def self.read_key
    b = Area512.getch
    if b == "\e"
      return "ESC" unless Area512.getch(40) == "["
      f = Area512.getch(40)
      while f && f.getbyte(0) >= 0x20 && f.getbyte(0) < 0x40
        f = Area512.getch(40)
      end
      return "UP" if f == "A"
      return "DOWN" if f == "B"
      return "RIGHT" if f == "C"
      return "LEFT" if f == "D"
      return read_key
    end
    return "ENTER" if b == "\r" || b == "\n"
    return "BS" if b == "\b" || b == "\x7f"
    b
  end

  def self.input(sp, label, initial = "")
    _modal(sp, 0, label, initial, 0, 0)
  end

  def self.input_number(sp, label, initial, min, max)
    _modal(sp, 1, label, initial, min, max)
  end

  def self.confirm(sp, question)
    _modal(sp, 2, question, nil, 0, 0)
  end

  def self.dialog(sp, message, buttons)
    _modal(sp, 3, message, buttons, 0, 0)
  end

  def self.menu(sp, title, items, initial = 0)
    _modal(sp, 4, title, items, initial, 0)
  end

  def self.alert(sp, message)
    _modal(sp, 5, message, nil, 0, 0)
  end

  def self._modal(sp, kind, label, b, x, y)
    if _modal_open(sp, kind, label, b, x, y)
      nil while _modal_key(read_key)
    end
    _modal_result
  end
end

class Dot
  # The dot editor: a 32x32 image only; an empty file starts blank. It
  # keeps the keys until q; s saves.
  def self.edit(path)
    if _edit_open(path)
      nil while _edit_key(Area512.getch)
    end
    nil
  end
end
