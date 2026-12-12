# nova_front: the sound. The BGM is an FMSQ tune per scene (sounds/*.fmsq,
# made from music/*.mml with Family mruby's tools/mml2fmsq.rb), looped by
# the audio task on the MAIN APU. The effects are notes on the SUB APU
# (note_on_raw allocates nothing), their later steps run by tick from
# on_update. One effect at a time: a new one cuts the last.
#
# Without sound (no FmrbAudio, a file missing, the player turned it off)
# everything here does nothing and the game plays on.
class NfSound
  # The tunes and their FMSQ slots. The slots are machine-wide; others' apps
  # use 0 and 12-14.
  SLOT = { title: 4, red: 5, blue: 6, win: 7, lose: 8 }
  CACHE = "/cache/app/nova_front/"

  P1 = 0       # FmrbAudio::CH_PULSE1
  P2 = 1       # FmrbAudio::CH_PULSE2
  NZ = 3       # FmrbAudio::CH_NOISE (its "freq" is a period index 0-15)

  # name => steps [ms from the start, channel, freq (-1: off), volume 0-15,
  # duty 0-3], in time order.
  SE = {
    tick: [[0, P1, 1568, 2, 2], [20, P1, -1, 0, 0]],
    ok: [[0, P1, 988, 6, 2], [45, P1, 1319, 6, 2], [90, P1, -1, 0, 0]],
    back: [[0, P1, 659, 5, 2], [45, P1, 440, 5, 2], [90, P1, -1, 0, 0]],
    no: [[0, P1, 196, 6, 1], [120, P1, -1, 0, 0]],
    shot: [[0, NZ, 4, 10, 0], [0, P2, 620, 7, 0], [50, P2, 410, 6, 0], [60, NZ, 6, 8, 0],
           [100, P2, 260, 4, 0], [140, NZ, 9, 5, 0], [160, P2, -1, 0, 0], [260, NZ, -1, 0, 0]],
    boom: [[0, NZ, 10, 12, 0], [0, P2, 330, 7, 0], [80, P2, 220, 6, 0], [150, NZ, 12, 10, 0],
           [160, P2, 147, 5, 0], [260, P2, -1, 0, 0], [350, NZ, 14, 7, 0], [600, NZ, 15, 4, 0],
           [800, NZ, -1, 0, 0]],
    capture: [[0, P1, 523, 6, 2], [70, P1, 659, 6, 2], [140, P1, 784, 6, 2], [210, P1, -1, 0, 0]],
    taken: [[0, P1, 784, 7, 2], [0, P2, 523, 5, 2], [100, P1, 1047, 7, 2], [100, P2, 659, 5, 2],
            [200, P1, 1319, 7, 2], [200, P2, 784, 5, 2], [380, P1, -1, 0, 0], [380, P2, -1, 0, 0]],
    build: [[0, P1, 392, 6, 1], [60, P1, 523, 6, 1], [120, P1, 784, 6, 1], [200, P1, -1, 0, 0]]
  }

  attr_reader :on

  # app: the FmrbApp; root: where the app's files are; on: play or not.
  def initialize(app, gfx, root, on)
    @gfx = gfx
    @root = root
    @on = on
    @tune = nil       # the scene's tune (a key of SLOT), played or not
    @synced = {}      # tunes already copied to CACHE
    @queue = []       # the effect's pending steps: [at, channel, freq, volume, duty]
    @audio = nil
    begin
      @audio = FmrbAudio.new(app)
    rescue => e
      puts "nova_front: no sound (#{e.message})"
    end
  end

  def on=(v)
    @on = v
    if v
      play_tune
    else
      quiet
    end
  end

  # The scene's tune; the one already playing goes on.
  def bgm(name)
    return if name == @tune
    @tune = name
    play_tune
  end

  def se(name)
    return unless @audio && @on
    silence_effects
    now = Machine.board_millis
    steps = SE[name]
    i = 0
    while i < steps.size
      s = steps[i]
      @queue << [now + s[0], s[1], s[2], s[3], s[4]]
      i += 1
    end
    tick(now)
  end

  # Runs the effect's steps that are due. From on_update, every frame.
  def tick(now)
    while !@queue.empty? && @queue[0][0] <= now
      s = @queue.shift
      if s[2] < 0
        @audio.note_off(s[1])
      else
        @audio.note_on_raw(s[1], s[2], s[3], s[4], 0)
      end
    end
  end

  def quiet
    return unless @audio
    silence_effects
    @audio.stop
  rescue => e
    puts "nova_front: stop: #{e.message}"
  end

  private

  def play_tune
    return unless @audio && @on && @tune
    dest = CACHE + @tune.to_s + ".fmsq"
    unless @synced[@tune]
      @gfx.sync_file(@root + "sounds/" + @tune.to_s + ".fmsq", dest: dest)
      @synced[@tune] = true
    end
    slot = SLOT[@tune]
    @audio.load_fmsq_file(slot, dest)    # again each time: another app may use the slot
    @audio.play_slot_raw(slot, FmrbAudio::MAIN)
  rescue => e
    puts "nova_front: bgm #{@tune}: #{e.message}"
  end

  def silence_effects
    @queue.clear
    ch = 0
    while ch < 4
      @audio.note_off(ch)
      ch += 1
    end
  end
end
