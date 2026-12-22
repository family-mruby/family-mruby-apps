#!/usr/bin/env ruby
# frozen_string_literal: true

# Vector Wing: makes the tunes (sounds/*.fmsq) from the scores below. Runs on
# the PC: ruby apps/vector_wing/tools/make_music.rb. The tunes are our own.
#
# How a score is written: tools/chiptune.rb.

require_relative "../../../tools/chiptune"

OUT = File.expand_path("../sounds", __dir__)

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

TUNES.each do |name, t|
  tune = Chiptune::Tune.new(name, t)
  d = tune.data
  File.binwrite(File.join(OUT, "#{name}.fmsq"), d)
  puts format("%-8s %5.1f s %6d bytes", name, tune.frames / 60.0, d.bytesize)
end
