#!/usr/bin/env ruby
# frozen_string_literal: true

# Mahjong Kuzushi: makes the tunes (sounds/*.fmsq) from the scores below. Runs
# on the PC: ruby apps/mahjong_kuzushi/tools/make_music.rb. The tunes are our
# own. How a score is written: tools/chiptune.rb.

require_relative "../../../tools/chiptune"

OUT = File.expand_path("../sounds", __dir__)

STILL = "................"
TUNES = {
  garden: {                                  # five tones on G, unhurried
    bpm: 88, quiet: true, arp: :wide, bass: :pluck, drums: STILL, fill: STILL,
    chords: %w[G Em C D G Em Am D G Em C D Em C D G C G Am Em C G D D G Em C D Em C D G],
    lead: ["o5 d4. e8 g4 b4", "o5 a4 g8 e8 g2", "o5 e4. g8 a4 g4", "o5 d2. r4",
           "o5 d4 e8 g8 b4 o6 d4", "o6 e4 d8 o5 b8 g2", "o5 a4. b8 o6 c4 o5 a4", "o5 a2. r4",
           "o6 d4. o5 b8 g4 b4", "o5 a8 g8 e4 g2", "o5 e4 g4 a4 o6 c4", "o6 d2 o5 a2",
           "o5 b4. a8 g4 e4", "o5 g4. e8 d4 e4", "o5 d4 e8 g8 a4 d4", "o5 g2. r4",
           "o6 e4. d8 c4 o5 g4", "o6 d4. o5 b8 g2", "o6 c4. o5 b8 a4 e4", "o5 g4 a8 b8 e2",
           "o5 g4 a8 o6 c8 e4 d4", "o5 b4 o6 d4 g2", "o6 f+4. e8 d4 o5 a4", "o5 a2. r4",
           "o5 d4. e8 g4 b4", "o5 b8 a8 g8 e8 g2", "o5 e4. g8 a4 o6 c4", "o6 d2. r4",
           "o6 e4. d8 o5 b4 g4", "o5 a4 g8 e8 g4 e4", "o5 d4. e8 f+4 a4", "o5 g2. r4"]
  },
  evening: {                                 # the same tones from A: darker, slower
    bpm: 80, quiet: true, arp: :wide, bass: :pluck, drums: STILL, fill: STILL,
    chords: %w[Am F C G Am F G Am Dm Am F C Dm F G G Am Em F C F G Am Am],
    lead: ["o5 a4. o6 c8 d4 e4", "o6 c4 o5 a8 g8 a2", "o5 g4. a8 o6 c4 e4", "o6 d2. r4",
           "o6 e4. d8 c4 o5 a4", "o6 c4 d8 c8 o5 a2", "o5 g4 a8 b8 o6 d4 o5 b4", "o5 a2. r4",
           "o6 d4. e8 f4 d4", "o6 e4 c4 o5 a2", "o6 c4. d8 c4 o5 a4", "o5 g2. r4",
           "o5 a4 o6 d4 f4. e8", "o6 c4. o5 a8 f4 a4", "o5 b4 o6 d4 g4 d4", "o6 d2. r4",
           "o6 e4 a4 g8 e8 d4", "o6 e4 d8 o5 b8 g2", "o5 a4. o6 c8 f4 e8 c8", "o6 e2 d4 c4",
           "o6 c4. o5 a8 g4 a4", "o5 b4. a8 g4 b4", "o6 c4 o5 b8 g8 a4 e4", "o5 a2. r4"]
  }
}.freeze

TUNES.each do |name, t|
  tune = Chiptune::Tune.new(name, t)
  d = tune.data
  File.binwrite(File.join(OUT, "#{name}.fmsq"), d)
  puts format("%-8s %5.1f s %6d bytes", name, tune.frames / 60.0, d.bytesize)
end
