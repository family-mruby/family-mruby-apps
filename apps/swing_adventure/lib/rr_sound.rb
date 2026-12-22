# Swing Adventure: the music and the sound effects.
#
# A tune is sounds/<name>.fmsq (made on the PC by tools/make_music.rb); the
# audio task plays it by itself on the MAIN APU. The effects are notes on
# the SUB APU, so they never cut the tune. Each of its channels has the
# effect sounding on it: a new one takes a channel unless what is there
# matters more. tick runs their later steps, every frame.
#
# Without sound (none on the machine, a file missing, turned off) nothing
# here does anything, and the game plays on.

class RrSound
  SLOT = 10                  # the machine's slots are shared: loaded anew each time
  TUNES = %w[title stage1 stage2 stage3 boss ending clear]
  P1 = 0                     # FmrbAudio::CH_PULSE1
  P2 = 1
  NZ = 3                     # the noise: its "freq" is a period, 0 high to 15 low

  # name => [how much it matters, channel, steps, channel, steps, ...]; the
  # steps are [ms from the start, freq, volume 0-15, duty 0-3] flat in one
  # array, the last one an end (freq -1).
  SE = {
    jump: [1, P1, [0, 330, 5, 1, 34, 440, 5, 1, 66, 587, 4, 1, 110, -1, 0, 0]],
    leap: [1, P1, [0, 440, 6, 1, 34, 659, 6, 1, 66, 880, 5, 1, 120, 1175, 3, 1, 170, -1, 0, 0]],
    rope: [2, P1, [0, 1175, 6, 2, 34, 784, 6, 2, 66, 1568, 5, 2, 120, -1, 0, 0]],
    whip: [1, NZ, [0, 3, 6, 0, 34, 1, 8, 0, 66, -1, 0, 0]],
    hit: [2, NZ, [0, 7, 11, 0, 50, 10, 8, 0, 110, 13, 4, 0, 170, -1, 0, 0],
          P1, [0, 392, 6, 0, 50, 262, 6, 0, 110, -1, 0, 0]],
    clink: [1, P1, [0, 2637, 5, 0, 34, 2093, 3, 0, 80, -1, 0, 0]],
    coin: [1, P2, [0, 1319, 5, 2, 66, 1760, 5, 2, 130, 1760, 3, 2, 190, -1, 0, 0]],
    cherry: [2, P2, [0, 784, 6, 2, 66, 988, 6, 2, 133, 1319, 6, 2, 233, -1, 0, 0]],
    jewel: [3, P2, [0, 1047, 7, 2, 80, 1319, 7, 2, 160, 1568, 7, 2, 240, 2093, 7, 2, 320, 2637, 5, 2, 480, -1, 0, 0]],
    flag: [2, P2, [0, 659, 6, 2, 80, 880, 6, 2, 160, 1319, 6, 2, 300, -1, 0, 0]],
    hurt: [3, P2, [0, 330, 8, 0, 66, 220, 8, 0, 133, 147, 7, 0, 233, -1, 0, 0],
           NZ, [0, 6, 10, 0, 100, 10, 6, 0, 200, -1, 0, 0]],
    lose: [4, P2, [0, 523, 8, 1, 90, 392, 8, 1, 180, 294, 8, 1, 270, 196, 7, 1, 420, -1, 0, 0]],
    crack: [1, NZ, [0, 9, 6, 0, 50, 6, 4, 0, 100, 11, 5, 0, 160, -1, 0, 0]],
    slam: [3, NZ, [0, 12, 14, 0, 80, 14, 11, 0, 200, 15, 7, 0, 350, -1, 0, 0],
           P1, [0, 98, 9, 0, 80, 65, 8, 0, 200, -1, 0, 0]],
    blow: [4, P1, [0, 880, 8, 0, 60, 587, 8, 0, 120, 392, 8, 0, 180, 262, 7, 0, 280, -1, 0, 0],
           NZ, [0, 5, 13, 0, 100, 9, 11, 0, 220, 13, 7, 0, 380, -1, 0, 0]],
    gate: [3, P1, [0, 131, 8, 0, 120, 165, 8, 0, 240, 196, 8, 0, 360, 262, 8, 0, 560, -1, 0, 0],
           NZ, [0, 14, 9, 0, 200, 13, 7, 0, 420, -1, 0, 0]],
    move: [1, P1, [0, 1319, 4, 2, 34, -1, 0, 0]],
    ok: [2, P1, [0, 988, 5, 2, 66, 1319, 5, 2, 133, 1976, 5, 2, 233, -1, 0, 0]]
  }

  attr_reader :on

  def initialize(app, gfx, dir, on)
    @on = on
    @dir = dir + "sounds/"
    @tune = nil
    @steps = [nil, nil, nil, nil]      # by channel: what sounds there,
    @at = [0, 0, 0, 0]                 # its next step,
    @from = [0, 0, 0, 0]               # when it began
    @rank = [0, 0, 0, 0]               # and how much it matters
    @audio = nil
    begin
      # The audio side reads its own files: they are put there first (only
      # what changed), so no tune has to wait in the middle of a stage.
      i = 0
      while i < TUNES.size
        gfx.sync_file(@dir + TUNES[i] + ".fmsq")
        i += 1
      end
      @audio = FmrbAudio.new(app)
    rescue => e
      puts "swing_adventure: no sound (#{e.message})"
    end
  end

  def on=(v)
    @on = v
    if v
      start_tune
    else
      silence
    end
  end

  # The tune from here on; the one already playing goes on. nil: none.
  def tune(name)
    return if name == @tune
    @tune = name
    if name
      start_tune
    elsif @audio
      @audio.stop
    end
  end

  # The tune stops where it is; resume goes on from there, and another tune
  # ends the pause too. (Up to 3.7.0 the firmware's pause did nothing.)
  def pause
    return unless @audio && @on
    quiet_effects
    @audio.pause
  end

  def resume
    @audio.resume if @audio && @on
  end

  def se(name)
    return unless @audio && @on
    s = SE[name]
    rank = s[0]
    now = Machine.board_millis
    i = 1
    while i < s.size
      ch = s[i]
      if @steps[ch].nil? || rank >= @rank[ch]
        @steps[ch] = s[i + 1]
        @at[ch] = 0
        @from[ch] = now
        @rank[ch] = rank
        run(ch, now)
      end
      i += 2
    end
  end

  def tick
    return unless @audio && @on
    now = Machine.board_millis
    run(0, now) if @steps[0]
    run(1, now) if @steps[1]
    run(3, now) if @steps[3]
  end

  def silence
    return unless @audio
    quiet_effects
    @audio.stop
  end

  private

  # Plays the last step that is due on a channel.
  def run(ch, now)
    a = @steps[ch]
    t = now - @from[ch]
    k = @at[ch]
    due = -1
    while k < a.size && a[k] <= t
      due = k
      k += 4
    end
    return if due < 0
    @at[ch] = k
    if a[due + 1] < 0
      @audio.note_off(ch)
      @steps[ch] = nil
    else
      @audio.note_on_raw(ch, a[due + 1], a[due + 2], a[due + 3], 0)
    end
  end

  def quiet_effects
    ch = 0
    while ch < 4
      @audio.note_off(ch) if @steps[ch]
      @steps[ch] = nil
      ch += 1
    end
  end

  def start_tune
    return unless @audio && @on && @tune
    @audio.load_fmsq_file(SLOT, @dir + @tune + ".fmsq")
    @audio.play_slot_raw(SLOT, FmrbAudio::MAIN)
  rescue => e
    puts "swing_adventure: tune #{@tune}: #{e.message}"
  end
end
