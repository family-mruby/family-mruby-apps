#!/usr/bin/env ruby
# frozen_string_literal: true

# Vector Wing: makes the tunes (sounds/*.fmsq) from the scores below. Runs on
# the PC: ruby apps/vector_wing/tools/make_music.rb. The tunes are our own.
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

OUT = File.expand_path("../sounds", __dir__)
CPU = 1_789_773.0
STEPS = 16                                   # sixteenths a bar
SEMI = { "c" => 0, "d" => 2, "e" => 4, "f" => 5, "g" => 7, "a" => 9, "b" => 11 }.freeze

DRIVE = "k.h.s.hkk.h.s.h."
FILL = "k.h.s.hkk.s.ssss"

TUNES = {
  title: {
    bpm: 132, arp: :up, bass: :octaves, drums: "k.h.s.h.k.hks.h.", fill: FILL,
    chords: %w[Em C G D Em C D B C D Em G C D B B],
    lead: ["o5 e4. g8 b4 a8 g8", "o5 g4 e4 c2", "o5 d4. g8 b4 o6 d4", "o5 a4. f+8 d4 f+4",
           "o5 e4. g8 b4 o6 e4", "o6 e8 d8 c4 o5 g4 e4", "o5 f+4 a4 o6 d4. c8", "o5 b2 d+4 f+4",
           "o5 g4 g8 a8 g4 e4", "o5 a4 a8 b8 a4 f+4", "o5 b4. o6 e8 d8 o5 b8 g4", "o6 d4 o5 b4 g2",
           "o6 c4 c8 o5 b8 a8 g8 e4", "o6 d4 d8 c8 o5 b8 a8 f+4", "o5 b4 b8 o6 c+8 d+4 f+4", "o6 f+2. r4"]
  },
  stage1: {
    bpm: 158, arp: :up, bass: :octaves, drums: DRIVE, fill: FILL,
    chords: %w[Am F G Am Am F G E F G Am C F G E E],
    lead: ["o5 a8 a8 r8 e8 a8 b8 o6 c4", "o6 c8 o5 a8 r8 f8 a4 o6 c4", "o5 b8 b8 r8 g8 b8 o6 c8 d4", "o6 c8 o5 b8 a8 e8 a2",
           "o5 a8 a8 r8 e8 a8 b8 o6 c4", "o6 f8 e8 c8 o5 a8 o6 c2", "o6 d8 d8 r8 o5 b8 o6 d8 e8 f4", "o6 e2 o5 g+4 b4",
           "o6 c4. o5 a8 f4 a4", "o6 d4. o5 b8 g4 b4", "o6 e4. c8 o5 a4 o6 c4", "o6 g4 e8 d8 c4 o5 g4",
           "o5 a8 o6 c8 f4 e8 c8 o5 a4", "o5 b8 o6 d8 g4 f8 d8 o5 b4", "o6 e4. d8 c8 o5 b8 g+8 b8", "o5 e8 g+8 b8 o6 d8 e4 r4"]
  },
  stage2: {
    bpm: 140, arp: :wide, bass: :pulse, drums: "k...h.h.s...h.k.", fill: "k...h.h.s..ks.ss",
    chords: %w[Dm Dm Bb Bb Gm Gm A A Bb C Dm Dm Gm Bb A A],
    lead: ["o5 a2. f8 e8", "o5 d4. e8 f4 a4", "o5 b-2. a8 g8", "o5 f2 d4 f4",
           "o5 g4. a8 b-4 o6 d4", "o6 d8 c8 o5 b-4 g2", "o5 a2 c+4 e4", "o5 a1",
           "o6 d4. c8 o5 b-4 f4", "o6 e4. d8 c4 o5 g4", "o6 f4 e8 d8 o5 a2", "o5 a4 o6 d4 f4 e8 d8",
           "o6 d4. o5 b-8 g4 b-4", "o6 d4 c8 o5 b-8 f2", "o6 c+4 e4 o5 a4 o6 c+4", "o5 a2. r4"]
  },
  stage3: {
    bpm: 166, arp: :down, bass: :octaves, drums: "k.hks.h.k.hks.hh", fill: "k.kks.kksssskk.s",
    chords: %w[Cm Cm Ab G Cm Cm Fm G Ab Bb Cm Eb Fm Db G G],
    lead: ["o5 c8 c8 e-8 c8 g8 c8 f8 e-8", "o5 c8 c8 e-8 c8 g8 a-8 g8 f8", "o5 e-8 e-8 a-8 e-8 o6 c8 o5 a-8 e-8 c8", "o5 d8 d8 g8 d8 b8 g8 d8 o4 b8",
           "o5 c8 c8 e-8 c8 g8 c8 f8 e-8", "o5 c8 e-8 g8 o6 c8 e-4 d8 c8", "o6 c8 o5 a-8 f8 a-8 o6 c4 f4", "o6 d4 o5 b8 g8 b4 o6 d4",
           "o6 e-4. c8 o5 a-4 o6 c4", "o6 f4. d8 o5 b-4 o6 d4", "o6 g4. e-8 c4 e-4", "o6 g8 f8 e-8 d8 e-4 o5 b-4",
           "o5 a-8 o6 c8 f8 c8 a-4 f4", "o6 f8 d-8 o5 a-8 f8 a-4 o6 d-4", "o6 d8 o5 b8 g8 b8 o6 d8 f8 d8 o5 b8", "o6 g2. r4"]
  },
  boss: {
    bpm: 178, arp: :down, bass: :gallop, drums: "k.kks.k.k.kks.ks", fill: "k.kks.kkssskssss",
    chords: %w[Em Em F F Em Em F D C D Em Em C D F B],
    lead: ["o5 e8 r8 e8 f8 e8 r8 b8 a8", "o5 g8 r8 e8 f8 e4 o4 b4", "o5 f8 r8 f8 g8 f8 r8 o6 c8 o5 a8", "o5 a8 r8 f8 g8 f4 c4",
           "o5 e8 r8 e8 f8 e8 r8 b8 a8", "o5 g8 a8 b8 o6 d8 e4 o5 b4", "o6 f8 r8 c8 o5 a8 o6 c4 f4", "o6 f+8 d8 o5 a8 f+8 a4 o6 d4",
           "o6 e4 c8 o5 g8 o6 c4 e4", "o6 f+4 d8 o5 a8 o6 d4 f+4", "o6 g4. f+8 e4 o5 b4", "o6 e8 d8 o5 b8 g8 e2",
           "o6 c8 c8 o5 g8 o6 c8 e4 g4", "o6 d8 d8 o5 a8 o6 d8 f+4 a4", "o6 a4. f8 c4 o5 a4", "o5 b8 o6 d+8 f+8 b8 f+4 r4"]
  },
  ending: {
    bpm: 116, arp: :up, bass: :pulse, drums: "k...h...s...h.h.", fill: "k...h...s.h.s.ss",
    chords: %w[C G Am F C G F G Am Em F C F G C C],
    lead: ["o5 g4. e8 g4 o6 c4", "o5 b4. g8 d2", "o6 c4. o5 b8 a4 e4", "o5 a4 f8 g8 a2",
           "o5 g4. e8 g4 o6 e4", "o6 d4. c8 o5 b4 g4", "o5 a4 o6 c4 f4 e8 d8", "o6 d2. r4",
           "o6 e4. d8 c4 o5 a4", "o5 b4. g8 e4 g4", "o5 a8 b8 o6 c4 f4 a4", "o6 g2 e4 c4",
           "o6 f4 e8 d8 c4 o5 a4", "o6 d4 c8 o5 b8 o6 d4 g4", "o6 e4. d8 c2", "o6 c2. r4"]
  },
  clear: {
    bpm: 150, once: true, arp: :up, bass: :octaves, drums: "k.h.s.h.k.h.s.h.", fill: "k.......k.......",
    chords: %w[C F G C],
    lead: ["o5 g8 o6 c8 e8 g8 e4 g4", "o6 a4 f8 a8 o7 c4 o6 a4", "o6 b4 g8 b8 o7 d4 o6 b4", "o7 c2. r4"]
  },
  over: {
    bpm: 92, once: true, arp: :none, bass: :hold, drums: "................", fill: "................",
    chords: %w[Am F E Am],
    lead: ["o5 e4 c4 o4 a2", "o5 c4 o4 a4 f2", "o4 b4 g+4 e2", "o4 a1"]
  }
}.freeze

def chord(name)
  m = name.match(/\A([A-G])([b#]?)(m?)\z/) or abort "chord #{name}?"
  root = SEMI[m[1].downcase] + { "b" => -1, "#" => 1, "" => 0 }[m[2]]
  [root, root + (m[3] == "m" ? 3 : 4), root + 7]
end

# A bar of lead: [step, steps, midi note or nil] (steps may be halves).
def lead_bar(text, where)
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

  def frame(step) = (step * @spf).round

  def bar(b)
    ch = chord(@t[:chords][b])
    base = b * STEPS
    lead_bar(@t[:lead][b], "#{@name} bar #{b + 1}").each do |s, len, n|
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
    t = pulse(f, 0x00, n, 2, 10)
    @ev[f + 5] << [0x00, 0xB0 | 7] if to - f > 7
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
    pulse(f, 0x04, n, 1, 5)
    @ev[f + 2] << [0x04, 0x70 | 3]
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

TUNES.each do |name, t|
  tune = Tune.new(name, t)
  d = tune.data
  File.binwrite(File.join(OUT, "#{name}.fmsq"), d)
  puts format("%-8s %5.1f s %6d bytes", name, tune.frames / 60.0, d.bytesize)
end
