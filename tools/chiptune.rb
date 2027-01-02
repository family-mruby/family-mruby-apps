# frozen_string_literal: true

# Makes tunes (FMSQ files) for games out of scores written as text; for the
# apps' own tools/make_music.rb. Runs on the PC.
#
# An FMSQ file is what the audio task plays by itself: APU register writes
# with waits of 1/60 s between (the format: Family mruby's fmsq_format.h).
# The four voices:
#   pulse 1   the lead, written out bar by bar ("o5 a8 a8 r8 e8 ...": a note,
#             its length, a dot; o sets the octave; + sharp, - flat)
#   pulse 2   an arpeggio over the bar's chord, sixteenths
#   triangle  the bass, on the chord's root
#   noise     the drums, a letter a sixteenth: k kick, s snare, h hat, . none
# A bar whose notes do not add up to it, or a note off the scale of its
# chords, stops the script.
#
# A score: bpm; quiet (true: softer, to think by); swing (true: a shuffle); once (true: it does not go round);
# arp :up :down :wide :none; bass :octaves :gallop :pulse :hold
# :pluck (two short notes a bar: the triangle has but one loudness); drums, and
# fill for each fourth bar; chords, one a bar; lead, a text a bar.

module Chiptune
  CPU = 1_789_773.0
  STEPS = 16                                   # sixteenths a bar
  SEMI = { "c" => 0, "d" => 2, "e" => 4, "f" => 5, "g" => 7, "a" => 9, "b" => 11 }.freeze

  def self.chord(name)
    m = name.match(/\A([A-G])([b#]?)(m?)\z/) or abort "chord #{name}?"
    root = SEMI[m[1].downcase] + { "b" => -1, "#" => 1, "" => 0 }[m[2]]
    [root, root + (m[3] == "m" ? 3 : 4), root + 7]
  end

  # A bar of lead: [step, steps, midi note or nil] (steps may be halves).
  def self.lead_bar(text, where)
    oct = nil
    at = 0.0
    notes = text.split.filter_map do |w|
      if (m = w.match(/\Ao(\d)\z/))
        oct = m[1].to_i
        next
      end
      m = w.match(/\A([a-gr])([+-]?)(\d+)(\.?)\z/) or abort "#{where}: #{w}?"
      len = 16.0 / m[3].to_i * (m[4].empty? ? 1 : 1.5)
      n = m[1] == "r" ? nil : (oct + 1) * 12 + SEMI[m[1]] + { "+" => 1, "-" => -1, "" => 0 }[m[2]]
      at += len
      [at - len, len, n]
    end
    abort "#{where}: #{at} sixteenths, not #{STEPS}" if at != STEPS
    notes
  end

  class Tune
    def initialize(name, t)
      @name = name
      @t = t
      @ev = Hash.new { |h, k| h[k] = [] }      # frame => [[register, value]]
      @spf = 60.0 * 60 / t[:bpm] / 4           # frames a sixteenth
      @bars = t[:chords].size
      abort "#{name}: #{t[:lead].size} bars of lead, #{@bars} chords" if t[:lead].size != @bars
      @frames = frame(@bars * STEPS)
      @bars.times { |b| bar(b) }
    end

    attr_reader :frames

    # The frame a sixteenth begins at. With swing the second half of a beat comes
    # late, as three to a beat would have it.
    def frame(step)
      if @t[:swing]
        beat = (step / 4).floor * 4
        r = step - beat
        step = beat + (r < 2 ? r * 4 / 3.0 : 8 / 3.0 + (r - 2) * 2 / 3.0)
      end
      (step * @spf).round
    end

    def bar(b)
      ch = Chiptune.chord(@t[:chords][b])
      base = b * STEPS
      Chiptune.lead_bar(@t[:lead][b], "#{@name} bar #{b + 1}").each do |s, len, n|
        check(n, ch, s, len, b)
        n ? lead(frame(base + s), frame(base + s + len), n) : off(frame(base + s), 0x00)
      end
      STEPS.times { |s| arp(b, base + s, s, ch) }
      bass(base, ch)
      d = (b % 4 == 3) ? @t[:fill] : @t[:drums]
      abort "#{@name}: drums #{d}" if d.size != STEPS
      d.each_char.with_index { |c, s| drum(frame(base + s), c) }
    end

    # A note a quarter or longer that starts on a beat belongs to the chord,
    # or is a plain seventh, sixth or ninth of it.
    def check(n, ch, s, len, b)
      return if n.nil? || len < 4 || s % 4 != 0
      d = (n - ch[0]) % 12
      return if ch.any? { |c| (n - c) % 12 == 0 } || [10, 9, 2, 5].include?(d)
      abort "#{@name} bar #{b + 1}: a long note #{d} over #{@t[:chords][b]}"
    end

    def timer(n, div) = (CPU / (div * 440.0 * 2.0**((n - 69) / 12.0)) - 1).round

    def pulse(f, reg, n, duty, vol)
      t = timer(n, 16)
      abort "#{@name}: note #{n} is out of range" unless (8..0x7FF).cover?(t)
      @ev[f] << [reg, duty << 6 | 0x30 | vol] << [reg + 2, t & 0xFF] << [reg + 3, 0x08 | t >> 8]
      t
    end

    def off(f, reg) = @ev[f] << [reg, 0x30]

    # The lead speaks loud, settles, and a long one trembles.
    def lead(f, to, n)
      t = pulse(f, 0x00, n, 2, @t[:quiet] ? 8 : 10)
      @ev[f + 5] << [0x00, 0xB0 | (@t[:quiet] ? 5 : 7)] if to - f > 7
      g = f + 18
      k = 0
      while g < to - 4
        v = t + [2, 0, -2, 0][k & 3] * (t > 300 ? 2 : 1)
        @ev[g] << [0x02, v & 0xFF] if v >> 8 == t >> 8
        g += 3
        k += 1
      end
      off(to - 1, 0x00)
    end

    def arp(b, step, s, ch)
      up = [0, 1, 2, 3, 2, 1, 0, 1]
      i = case @t[:arp]
          when :none then return
          when :up then up[s & 7]
          when :down then 3 - (s & 3)
          when :wide
            return if (s & 1) == 1 && b.even?
            [0, 2, 3, 4, 5, 4, 3, 2][s / 2 & 7]
          end
      n = 60 + ch[i % 3] + 12 * (i / 3)
      n -= 12 if n > 76
      f = frame(step)
      pulse(f, 0x04, n, 1, @t[:quiet] ? 3 : 5)
      @ev[f + 2] << [0x04, 0x70 | (@t[:quiet] ? 2 : 3)]
      off(frame(step + 1) - 1, 0x04)
    end

    def bass(base, ch)
      r = 36 + ch[0]
      r -= 12 if r > 43
      pat = case @t[:bass]
            when :octaves then (0..7).map { |i| [i * 2, 2, i.odd? ? 12 : 0] }
            when :gallop then (0..3).flat_map { |i| [[i * 4, 2, 0], [i * 4 + 2, 1, 0], [i * 4 + 3, 1, 12]] }
            when :pulse then [[0, 3, 0], [3, 3, 0], [6, 2, 7], [8, 3, 12], [11, 3, 0], [14, 2, 7]]
            when :hold then [[0, 14, 0]]
          when :pluck then [[0, 2, 12], [8, 2, 19]]
            end
      pat.each do |s, len, up|
        t = timer(r + up, 32)
        f = frame(base + s)
        @ev[f] << [0x08, 0xFF] << [0x0A, t & 0xFF] << [0x0B, 0x08 | t >> 8]
        @ev[frame(base + s + len) - 1] << [0x08, 0x00]
      end
    end

    DRUM = { "k" => [[13, 9], [14, 6], [15, 3]], "s" => [[5, 8], [6, 6], [7, 4], [7, 2]], "h" => [[1, 3]] }.freeze

    def drum(f, c)
      return if c == "."
      DRUM[c].each_with_index { |(p, v), i| @ev[f + i] << [0x0C, 0x30 | v] << [0x0E, p] << [0x0F, 0x08] }
      @ev[f + DRUM[c].size] << [0x0C, 0x30]
    end

    def data
      out = +"".b
      reg = ->(r, v) { out << (0xC0 | r) << v }
      reg.(0x15, 0x0F)
      reg.(0x01, 0x08)
      reg.(0x05, 0x08)
      start = out.bytesize
      at = 0
      @ev.keys.sort.each do |f|
        next if f >= @frames
        out << wait(f - at)
        at = f
        # an "off" that falls on a new note's frame goes first
        @ev[f].each { |r, v| reg.(r, v) }
      end
      out << wait(@frames - at)
      if @t[:once]
        [0x00, 0x04, 0x0C].each { |r| reg.(r, 0x30) }
        reg.(0x08, 0)
        out << 0xFE
        loop_at = 0
      else
        out << [0xFF, start].pack("Cv")
        loop_at = start
      end
      abort "#{@name}: too long" if out.bytesize > 0xFFFF
      ["FMSQ", 1, 0, @frames, out.bytesize, loop_at].pack("a4CCvvv") + out
    end

    def wait(n)
      s = +"".b
      while n > 0
        w = [n, 128].min
        s << (w - 1)
        n -= w
      end
      s
    end
  end
end
