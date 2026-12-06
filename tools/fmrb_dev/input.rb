# frozen_string_literal: true

require "socket"
require_relative "keymap"

# Synthetic mouse and keyboard events for the running Family mruby, sent as
# HID packets ([type u8][len u16 LE][payload]) to the inject socket in its
# run directory. Adapted from tools/fmrb_input.rb of the family-mruby
# repository; the vocabulary is the same:
#
#   move X Y | click X Y [--button N] | down X Y | up X Y
#   key NAME | key shift+NAME | key ctrl+NAME | keydown NAME | keyup NAME
#   wheel N | text "STRING" | ime "STRING" | sleep MS
module FmrbDev
  module Input
    class Error < StandardError; end

    EV_KEY_DOWN = 0x01
    EV_KEY_UP = 0x02
    EV_MOUSE_BUTTON = 0x10
    EV_MOUSE_MOTION = 0x11
    EV_MOUSE_WHEEL = 0x12
    EV_IME_TEXT = 0x20

    KEY_DELAY_MS = 40
    CLICK_DELAY_MS = 60

    # name -> [SDL scancode, SDL keycode & 0xFF]
    SPECIAL_KEYS = {
      "enter" => [40, 13], "esc" => [41, 27], "backspace" => [42, 8],
      "tab" => [43, 9], "space" => [44, 32],
      "right" => [79, 0x4F], "left" => [80, 0x50], "down" => [81, 0x51], "up" => [82, 0x52],
      "home" => [74, 0x4A], "end" => [77, 0x4D],
      "pageup" => [75, 0x4B], "pagedown" => [78, 0x4E],
      "insert" => [73, 0x49], "delete" => [76, 0x4C],
      "zenkaku" => [53, 0], "katakana" => [136, 0], "henkan" => [138, 0],
    }.merge((1..12).to_h { |i| ["f#{i}", [58 + i - 1, 0]] }).freeze

    # Modifier bits as the input path expects them (SDL's KMOD low byte).
    # Alt does not survive that byte, so there is no alt+ here.
    KMOD_SHIFT = 0x01
    KMOD_CTRL = 0x40

    module_function

    # The command string, split like a shell would ("text \"a b\"" is two
    # words), to a list of [delay_ms_before, packet].
    def parse(words, layout: "us")
      chars = Keymap.for(layout)
      out = []
      pending = 0
      last = [0, 0]
      i = 0
      take = lambda do |n|
        vals = words[i + 1, n]
        raise Error, "#{words[i]}: needs #{n} argument(s)" if vals.nil? || vals.length < n
        i += n
        vals
      end
      push = lambda do |pkt, delay = nil|
        out << [delay || pending, pkt]
        pending = 0
      end
      while i < words.length
        cmd = words[i]
        case cmd
        when "sleep" then pending += int(take.call(1)[0])
        when "move"
          last = take.call(2).map { |v| int(v) }
          push.call(motion(*last))
        when "wheel"
          d = int(take.call(1)[0]).clamp(-127, 127)
          push.call(pkt(EV_MOUSE_WHEEL, [d, *last].pack("cvv")))
        when "click", "down", "up"
          last = take.call(2).map { |v| int(v) }
          button = 1
          if words[i + 1] == "--button"
            button = int(words[i + 2] || "")
            i += 2
          end
          if cmd == "click"
            push.call(motion(*last))
            out << [CLICK_DELAY_MS, button(button, 1, *last)]
            out << [CLICK_DELAY_MS, button(button, 0, *last)]
          else
            push.call(button(button, cmd == "down" ? 1 : 0, *last))
          end
        when "key"
          sc, kc, mod = key_lookup(take.call(1)[0], chars)
          push.call(key(EV_KEY_DOWN, sc, kc, mod))
          out << [KEY_DELAY_MS, key(EV_KEY_UP, sc, kc, mod)]
        when "keydown", "keyup"
          sc, kc, mod = key_lookup(take.call(1)[0], chars)
          push.call(key(cmd == "keydown" ? EV_KEY_DOWN : EV_KEY_UP, sc, kc, mod))
        when "ime"
          bytes = take.call(1)[0].b
          raise Error, "ime: at most 4000 bytes" if bytes.bytesize > 4000
          push.call(pkt(EV_IME_TEXT, bytes))
        when "text"
          take.call(1)[0].each_char do |c|
            sc, shift = chars[c] || fallback(c)
            unless sc
              raise Error, "text: cannot type #{c.inspect} with the #{layout} layout " \
                           "(for non-ASCII text use ime \"...\")"
            end
            mod = shift ? KMOD_SHIFT : 0
            kc = c.match?(/[A-Za-z]/) ? c.downcase.ord : c.ord
            push.call(key(EV_KEY_DOWN, sc, kc, mod), [pending, KEY_DELAY_MS].max)
            out << [KEY_DELAY_MS, key(EV_KEY_UP, sc, kc, mod)]
          end
        else
          raise Error, "unknown command #{cmd.inspect} (move click down up key keydown keyup " \
                       "wheel text ime sleep)"
        end
        i += 1
      end
      out
    end

    # Sends the events to the inject socket at path, keeping their delays.
    # The socket is reached by a relative name from its own directory, so a
    # long checkout path does not run into the 108-byte limit of a socket
    # address.
    def send_events(socket_path, events)
      dir = File.dirname(socket_path)
      name = File.basename(socket_path)
      raise Error, "#{socket_path}: no inject socket (is the runtime up?)" unless File.socket?(socket_path)
      Dir.chdir(dir) do
        sock = Socket.new(Socket::AF_UNIX, Socket::SOCK_DGRAM, 0)
        dest = Socket.pack_sockaddr_un(name)
        events.each do |delay, packet|
          sleep(delay / 1000.0) if delay.positive?
          sock.send(packet, 0, dest)
        end
        sock.close
      end
      events.length
    end

    def int(v)
      Integer(v.to_s, 10)
    rescue ArgumentError
      raise Error, "#{v.inspect} is not a number"
    end

    def pkt(type, payload) = [type, payload.bytesize].pack("Cv") + payload
    def motion(x, y) = pkt(EV_MOUSE_MOTION, [x, y].pack("vv"))
    def button(b, state, x, y) = pkt(EV_MOUSE_BUTTON, [b, state, x, y].pack("CCvv"))
    def key(type, sc, kc, mod) = pkt(type, [sc, kc & 0xFF, mod].pack("CCC"))

    def fallback(c)
      low = c.downcase
      return [4 + low.ord - "a".ord, c != low] if low.between?("a", "z") && low.length == 1
      return [39, false] if c == "0"
      return [30 + c.ord - "1".ord, false] if c.between?("1", "9") && c.length == 1
      return [44, false] if c == " "
      [nil, false]
    end

    def key_lookup(name, chars)
      mod = 0
      loop do
        if name.start_with?("shift+")
          mod |= KMOD_SHIFT
          name = name[6..]
        elsif name.start_with?("ctrl+")
          mod |= KMOD_CTRL
          name = name[5..]
        elsif name.start_with?("alt+")
          raise Error, "alt+ cannot be injected (the modifier byte does not carry Alt); " \
                       "click the menu instead"
        else
          break
        end
      end
      low = name.downcase
      if SPECIAL_KEYS.key?(low)
        sc, kc = SPECIAL_KEYS[low]
        return [sc, kc, mod]
      end
      if name.length == 1
        sc, shift = chars[name] || fallback(name)
        return [sc, name.downcase.ord, mod | (shift ? KMOD_SHIFT : 0)] if sc
      end
      raise Error, "unknown key #{name.inspect} (a-z 0-9 enter esc tab space backspace " \
                   "up down left right home end pageup pagedown insert delete f1-f12)"
    end
  end
end
