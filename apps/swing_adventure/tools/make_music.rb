#!/usr/bin/env ruby
# frozen_string_literal: true

# Swing Adventure: makes the tunes (sounds/*.fmsq) from the scores below. Runs
# on the PC: ruby apps/swing_adventure/tools/make_music.rb. The tunes are our own.
# How a score is written: tools/chiptune.rb.

require_relative "../../../tools/chiptune"

OUT = File.expand_path("../sounds", __dir__)

BOUNCE = "k.h.s.h.k.k.s.h."
TUNES = {
  title: {
    bpm: 126, swing: true, arp: :up, bass: :octaves, drums: BOUNCE, fill: "k.h.s.h.k.s.s.ss",
    chords: %w[C F C G Am F G C F G Em Am Dm G C C],
    lead: ["o5 e8 g8 o6 c4 o5 g8 e8 g4", "o5 a8 o6 c8 f4 c8 o5 a8 o6 c4", "o5 g8 o6 c8 e4 d8 c8 o5 g4", "o5 b4 o6 d4 o5 g2",
           "o6 c8 c8 r8 o5 a8 o6 c8 d8 e4", "o6 f8 e8 d8 c8 o5 a4 o6 c4", "o6 d4 o5 b8 g8 b4 o6 d4", "o6 c2. r4",
           "o6 f4. e8 c4 o5 a4", "o6 g4. f8 d4 o5 b4", "o6 e4. d8 o5 b4 g4", "o6 c4 o5 a8 b8 o6 c4 e4",
           "o6 d8 d8 r8 o5 a8 o6 d8 e8 f4", "o6 d8 o5 b8 g8 b8 o6 d4 g4", "o6 e8 c8 o5 g8 o6 c8 e4 g4", "o6 c2. r4"]
  },
  stage1: {                                  # the woods by the sea: light feet
    bpm: 138, swing: true, arp: :up, bass: :octaves, drums: BOUNCE, fill: "k.h.s.h.k.h.ssss",
    chords: %w[G G C D G Em C D C D G Em Am D G G],
    lead: ["o5 g8 b8 o6 d8 o5 b8 g4 r8 d8", "o5 g8 b8 o6 d8 e8 d4 o5 b4", "o6 c8 o5 b8 a8 g8 e4 g4", "o5 f+8 a8 o6 d8 o5 a8 f+2",
           "o5 g8 b8 o6 d8 o5 b8 g4 o6 d4", "o6 e8 d8 o5 b8 g8 b4 o6 e4", "o6 e8 c8 o5 g8 o6 c8 e4 g4", "o6 f+8 e8 d8 o5 a8 o6 d2",
           "o6 e4. d8 c8 o5 b8 g4", "o6 f+4. e8 d8 c8 o5 a4", "o6 g4 d8 o5 b8 g8 b8 o6 d4", "o6 e4 o5 b8 g8 e4 g4",
           "o5 a8 o6 c8 e8 c8 o5 a4 o6 c4", "o6 d8 c8 o5 a8 f+8 a4 o6 d4", "o5 b8 o6 d8 g8 d8 o5 b4 o6 d4", "o5 g2. r4"]
  },
  stage2: {                                  # the waterway: lower, a little strange
    bpm: 108, arp: :wide, bass: :pulse, drums: "k...h...s...h..h", fill: "k...h...s..h..s.",
    chords: %w[Am Am F F Dm Dm E E Am G F E Dm F E Am],
    lead: ["o5 a4. o6 c8 o5 b8 a8 e4", "o5 a4 e8 a8 o6 c2", "o6 c4. o5 a8 f4 a4", "o5 g8 a8 f4 c2",
           "o5 d4. f8 a4 f4", "o5 a8 b8 o6 c8 d8 o5 a2", "o5 g+4. b8 e4 g+4", "o5 b2 r2",
           "o6 e4. c8 o5 a4 o6 c4", "o6 d4. o5 b8 g4 b4", "o6 c4. o5 a8 f4 a4", "o5 b4 g+8 b8 e2",
           "o5 f8 a8 o6 d4 c8 o5 a8 f4", "o5 a8 o6 c8 f4 e8 c8 o5 a4", "o5 b4 o6 e4 d8 o5 b8 g+4", "o5 a2. r4"]
  },
  stage3: {                                  # the temple in the sky: wide
    bpm: 132, arp: :up, bass: :octaves, drums: "k.h.s.h.k.h.s.h.", fill: "k.h.s.h.k.s.s.ss",
    chords: %w[D A Bm G D A G A G A F#m Bm Em A D D],
    lead: ["o5 f+4. a8 o6 d2", "o6 c+4. o5 b8 a4 e4", "o5 b4. o6 d8 f+2", "o6 e8 d8 o5 b8 g8 b4 o6 d4",
           "o5 a4. o6 d8 f+4 a4", "o6 g8 f+8 e8 c+8 e2", "o6 d8 o5 b8 g8 b8 o6 d4 g4", "o6 e2. r4",
           "o6 g4. f+8 d4 o5 b4", "o6 e4. c+8 o5 a4 o6 c+4", "o6 f+4. e8 c+4 o5 a4", "o5 b4 o6 d8 f+8 b4 f+4",
           "o6 g8 f+8 e8 o5 b8 o6 e4 g4", "o6 a8 g8 e8 c+8 o5 a4 o6 e4", "o6 f+4 d8 f+8 a2", "o6 d2. r4"]
  },
  boss: {
    bpm: 164, arp: :down, bass: :gallop, drums: "k.hks.h.k.kks.h.", fill: "k.hks.kkssskssss",
    chords: %w[Cm Cm Fm G Cm Ab Fm G Ab Bb Cm Cm Fm Ab G G],
    lead: ["o5 c8 r8 c8 e-8 g8 r8 e-8 c8", "o5 c8 r8 c8 e-8 g4 a-8 g8", "o5 f8 r8 f8 a-8 o6 c8 o5 a-8 f8 a-8", "o5 g8 r8 g8 b8 o6 d4 o5 b4",
           "o6 c8 r8 c8 o5 g8 e-8 g8 o6 c4", "o6 e-8 c8 o5 a-8 o6 c8 e-4 c4", "o6 f8 e-8 c8 o5 a-8 o6 c4 f4", "o6 d8 o5 b8 g8 b8 o6 d2",
           "o6 e-4. c8 o5 a-4 o6 e-4", "o6 f4. d8 o5 b-4 o6 f4", "o6 g4. e-8 c4 e-4", "o6 g8 f8 e-8 d8 c2",
           "o6 f8 c8 o5 a-8 o6 c8 f4 a-4", "o6 a-8 e-8 c8 e-8 a-4 e-4", "o6 g8 d8 o5 b8 o6 d8 g4 f4", "o6 d2. r4"]
  },
  ending: {
    bpm: 104, swing: true, arp: :up, bass: :pulse, drums: "k...h...s...h.h.", fill: "k...h...s.h.s.s.",
    chords: %w[C Em F C F C Dm G Am F C G F G C C],
    lead: ["o5 g4 o6 c4 e4. d8", "o5 b4 g4 b2", "o5 a4 o6 c4 f4. e8", "o6 c2 o5 g2",
           "o5 a4. b8 o6 c4 f4", "o6 e4. d8 c4 o5 g4", "o5 a4 o6 d4 f4 e8 d8", "o6 d2. r4",
           "o6 e4. d8 c4 o5 a4", "o6 f4. e8 c4 o5 a4", "o6 g4 e8 c8 o5 g4 o6 c4", "o6 d4 o5 b8 g8 b2",
           "o5 a8 o6 c8 f4 a4 f4", "o6 g4 d8 f8 b4 g4", "o6 e4 g4 c2", "o6 c2. r4"]
  },
  clear: {
    bpm: 144, swing: true, once: true, arp: :up, bass: :octaves, drums: BOUNCE, fill: "k.......k.......",
    chords: %w[G C D G],
    lead: ["o5 g8 b8 o6 d8 g8 d4 g4", "o6 e8 g8 e8 c8 g2", "o6 f+8 d8 f+8 a8 f+4 a4", "o6 g2. r4"]
  }
}.freeze

TUNES.each do |name, t|
  tune = Chiptune::Tune.new(name, t)
  d = tune.data
  File.binwrite(File.join(OUT, "#{name}.fmsq"), d)
  puts format("%-8s %5.1f s %6d bytes", name, tune.frames / 60.0, d.bytesize)
end
