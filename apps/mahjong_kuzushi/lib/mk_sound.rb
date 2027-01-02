# Mahjong Kuzushi: the music and the sound effects. A tune is
# sounds/<name>.fmsq (made on the PC by tools/make_music.rb), which the audio
# task plays by itself, over and over, on the MAIN APU. The effects are notes
# on the SUB APU, so they never cut the tune; tick runs their later steps, every
# frame. Without sound (none on the machine, or turned off) nothing here does
# anything.

class MkSound
  SLOT = 10                  # the machine's slots are shared: loaded anew each time
  TUNES = %w[garden evening]
  # level: 0 nothing, 1 the effects, 2 the music as well
  MOST = 2
  # name => [channel, steps, channel, steps, ...]; channels 0 and 1 are pulses,
  # 3 the noise; the steps are [ms from the start, freq, volume 0-15, duty 0-3]
  # flat in one array, the last one an end (freq -1).
  SE = {
    move: [0, [0, 1319, 3, 2, 30, -1, 0, 0]],
    pick: [0, [0, 1568, 5, 2, 40, 2093, 4, 2, 90, -1, 0, 0], 3, [0, 2, 5, 0, 20, -1, 0, 0]],
    take: [3, [0, 3, 9, 0, 25, 1, 6, 0, 60, 4, 7, 0, 85, -1, 0, 0],
           1, [0, 1047, 5, 2, 60, 1568, 5, 2, 130, -1, 0, 0]],
    no: [0, [0, 220, 5, 0, 70, 175, 5, 0, 150, -1, 0, 0]],
    undo: [0, [0, 1047, 4, 2, 50, 784, 4, 2, 110, -1, 0, 0]],
    hint: [1, [0, 1760, 4, 2, 60, 2217, 4, 2, 130, -1, 0, 0]],
    mix: [3, [0, 5, 7, 0, 60, 2, 6, 0, 120, 6, 7, 0, 180, 3, 6, 0, 240, 5, 5, 0, 320, -1, 0, 0]],
    stuck: [1, [0, 392, 6, 1, 150, 330, 6, 1, 300, 262, 6, 1, 520, -1, 0, 0]],
    win: [1, [0, 784, 7, 2, 110, 988, 7, 2, 220, 1175, 7, 2, 330, 1568, 7, 2, 560, 1319, 6, 2, 670, 1568, 7, 2, 1000, -1, 0, 0],
          0, [330, 784, 4, 1, 560, 659, 4, 1, 670, 784, 4, 1, 1000, -1, 0, 0]]
  }

  attr_reader :level

  def initialize(app, gfx, dir, level)
    @level = level
    @dir = dir + "sounds/"
    @tune = nil
    @steps = [nil, nil, nil, nil]      # by channel: what sounds there,
    @at = [0, 0, 0, 0]                 # its next step,
    @from = [0, 0, 0, 0]               # and when it began
    @audio = nil
    begin
      # the audio side reads its own files: they are put there first
      TUNES.each { |t| gfx.sync_file(@dir + t + ".fmsq") }
      @audio = FmrbAudio.new(app)
    rescue => e
      puts "mahjong_kuzushi: no sound (#{e.message})"
    end
  end

  def level=(v)
    was = @level
    quiet_effects if v == 0
    @level = v
    return unless @audio
    if v == MOST then start_tune
    elsif was == MOST then @audio.stop
    end
  end

  # The nth tune, in turn.
  def tune(n)
    @tune = TUNES[n % TUNES.size]
    start_tune
  end

  def se(name)
    return unless @audio && @level > 0
    s = SE[name]
    now = Machine.board_millis
    i = 0
    while i < s.size
      ch = s[i]
      @steps[ch] = s[i + 1]
      @at[ch] = 0
      @from[ch] = now
      run(ch, now)
      i += 2
    end
  end

  def tick
    return unless @audio && @level > 0
    now = Machine.board_millis
    ch = 0
    while ch < 4
      run(ch, now) if @steps[ch]
      ch += 1
    end
  end

  def busy? = @steps.any?

  def silence
    return unless @audio
    quiet_effects
    @audio.stop
  end

  private

  def start_tune
    return unless @audio && @tune && @level == MOST
    @audio.load_fmsq_file(SLOT, @dir + @tune + ".fmsq")
    @audio.play_slot_raw(SLOT, FmrbAudio::MAIN)
  rescue => e
    puts "mahjong_kuzushi: tune #{@tune}: #{e.message}"
  end

  def quiet_effects
    return unless @audio
    ch = 0
    while ch < 4
      @audio.note_off(ch) if @steps[ch]
      @steps[ch] = nil
      ch += 1
    end
  end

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
end
