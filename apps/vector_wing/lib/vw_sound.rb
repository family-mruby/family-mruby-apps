# Vector Wing: the music and the sound effects.
#
# A tune is sounds/<name>.fmsq (made on the PC by tools/make_music.rb); the
# audio task plays it by itself on the MAIN APU. The effects are notes on
# the SUB APU, so they never cut the tune. Each of its channels has the
# effect sounding on it: a new one takes a channel unless what is there
# matters more. tick runs their later steps, every frame.
#
# Without sound (none on the machine, a file missing, turned off) nothing
# here does anything, and the game plays on.

class VwSound
  SLOT = 10                  # the machine's slots are shared: loaded anew each time
  TUNES = %w[title stage1 stage2 stage3 boss ending clear over]
  P1 = 0                     # FmrbAudio::CH_PULSE1
  P2 = 1
  NZ = 3                     # the noise: its "freq" is a period, 0 high to 15 low

  # name => [how much it matters, channel, steps, channel, steps, ...]; the
  # steps are [ms from the start, freq, volume 0-15, duty 0-3] flat in one
  # array, the last one an end (freq -1).
  SE = {
    shot: [0, P1, [0, 1760, 3, 1, 34, 1175, 2, 1, 66, -1, 0, 0]],
    hit: [1, P1, [0, 587, 5, 1, 34, 440, 4, 1, 66, -1, 0, 0]],
    armour: [1, P1, [0, 2637, 4, 0, 34, 2489, 2, 0, 66, -1, 0, 0]],
    boom: [1, NZ, [0, 8, 10, 0, 66, 11, 8, 0, 133, 13, 5, 0, 200, 14, 3, 0, 266, -1, 0, 0]],
    hurt: [3, P2, [0, 330, 8, 0, 66, 220, 8, 0, 133, 147, 7, 0, 233, -1, 0, 0],
           NZ, [0, 6, 10, 0, 100, 10, 6, 0, 200, -1, 0, 0]],
    lose: [4, P2, [0, 523, 8, 1, 100, 392, 8, 1, 200, 294, 8, 1, 300, 196, 8, 1, 400, 131, 7, 1, 600, -1, 0, 0],
           NZ, [0, 5, 12, 0, 100, 9, 11, 0, 250, 12, 9, 0, 450, 14, 6, 0, 700, 15, 3, 0, 900, -1, 0, 0]],
    gate: [2, P2, [0, 784, 6, 2, 66, 1047, 6, 2, 133, 1319, 6, 2, 233, -1, 0, 0]],
    ring: [2, P2, [0, 1047, 6, 2, 66, 1319, 6, 2, 133, 1568, 6, 2, 200, 2093, 5, 2, 333, -1, 0, 0]],
    bonus: [2, P2, [0, 1047, 6, 1, 66, 1568, 6, 1, 133, 1047, 6, 1, 200, 1568, 6, 1, 300, -1, 0, 0]],
    warn: [3, P2, [0, 440, 8, 1, 200, 311, 8, 1, 400, 440, 8, 1, 600, 311, 8, 1, 800, -1, 0, 0]],
    bomb: [4, P2, [0, 110, 9, 0, 100, 220, 9, 0, 200, 440, 8, 0, 300, 880, 7, 0, 400, -1, 0, 0],
           NZ, [0, 3, 13, 0, 133, 7, 12, 0, 300, 11, 10, 0, 500, 14, 6, 0, 800, -1, 0, 0]],
    move: [1, P1, [0, 1319, 4, 2, 34, -1, 0, 0]],
    ok: [1, P1, [0, 988, 5, 2, 66, 1319, 5, 2, 133, 1976, 5, 2, 233, -1, 0, 0]]
  }

  attr_reader :on

  def initialize(app, gfx, dir, on)
    @on = on
    @cache = "/cache/app/" + app.app_handle_name + "/"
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
        gfx.sync_file(dir + "sounds/" + TUNES[i] + ".fmsq", dest: @cache + TUNES[i] + ".fmsq")
        i += 1
      end
      @audio = FmrbAudio.new(app)
    rescue => e
      puts "vector_wing: no sound (#{e.message})"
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
    @audio.load_fmsq_file(SLOT, @cache + @tune + ".fmsq")
    @audio.play_slot_raw(SLOT, FmrbAudio::MAIN)
  rescue => e
    puts "vector_wing: tune #{@tune}: #{e.message}"
  end
end
