# frozen_string_literal: true

# Records a device's screen to an mp4 (no sound: the remote desktop sends the
# picture only). Two ways in, both of the board's remote desktop:
#
#   :h264   the /ws_video WebSocket, encoded by the board's hardware. The
#           default: a running game loses little speed to it.
#   :mjpeg  /stream, one JPEG a picture. For a board whose
#           [remote_desktop] mode is "mjpeg".
#
# The board sends at most fps_cap pictures a second (15 unless its
# system_conf.toml says otherwise). Each picture is shown for as long as the
# time it came with says. Needs ffmpeg on the PC.

require "tmpdir"
require_relative "device"

module FmrbDev
  class Recorder
    TIMEOUT = 5              # seconds without a picture before giving up
    STALL = 2                # after so many the H.264 stream is asked for anew
    START_CODE = "\0\0\0\1".b
    SOI = "\xFF\xD8".b
    EOI = "\xFF\xD9".b

    # pictures: the JPEGs, or the H.264 access units; times in seconds;
    # sizes: of each H.264 picture, [w, h] to show of a wider encoded one (nil:
    # not told). It changes when a fullscreen app starts or ends.
    # joins: how often the stream had to be asked for again
    Take = Struct.new(:mode, :pictures, :times, :sizes, :note, :joins)
    # The board sends no more pictures: one that could not be sent (while an
    # app loads, say) ends its stream, with the connection left open.
    class Stalled < StandardError; end

    def initialize(link)
      @link = link
    end

    # Takes seconds' worth of pictures. Ctrl-C, or the board going away,
    # ends it early with what came.
    def take(seconds, mode: :h264)
      t = Take.new(mode, [], [], [], nil, 0)
      open(mode)
      start = clock
      @until = start + seconds
      begin
        while clock < @until
          begin
            mode == :h264 ? take_h264(t) : take_jpeg(t, start)
          rescue Stalled
            t.joins += 1
            open_again(mode)
          end
        end
      rescue Interrupt
        t.note = "stopped by hand"
      rescue Error => e
        raise if t.times.size < 2
        t.note = e.message
      end
      raise Error, "no pictures came" if t.times.size < 2
      t
    ensure
      @s&.close
    end

    # Writes a take to out, each dot scale dots wide.
    def write(take, out, scale: 3)
      Dir.mktmpdir do |dir|
        ext = take.mode == :h264 ? "png" : "jpg"
        if take.mode == :h264
          decode(take, dir)
        else
          take.pictures.each_with_index { |j, i| File.binwrite(File.join(dir, "#{i}.jpg"), j) }
        end
        n = Dir[File.join(dir, "*.#{ext}")].size
        list = File.join(dir, "list")
        File.write(list, self.class.concat_list(take.times.first(n), ext))
        ffmpeg("-f", "concat", "-i", list, "-vf",
               "scale=iw*#{scale}:ih*#{scale}:flags=neighbor,crop=trunc(iw/2)*2:trunc(ih/2)*2,fps=30,format=yuv420p",
               "-c:v", "libx264", "-crf", "18", "-movflags", "+faststart", out)
      end
      out
    end

    # The runs of pictures of one size: [first, how many, size].
    def self.runs(sizes)
      at = 0
      sizes.chunk_while { |a, b| a == b }.map do |r|
        at += r.size
        [at - r.size, r.size, r[0]]
      end
    end

    # The H.264 pictures as 0.png, 1.png, ... all of one size: the one most of
    # them have. Each run of a size is a stream of its own (the encoder starts
    # anew); one of another size is brought to it, black round it.
    def decode(take, dir)
      runs = self.class.runs(take.sizes)
      w, h = runs.group_by(&:last).max_by { |_, r| r.sum { |x| x[1] } }[0]
      runs.each do |first, n, size|
        raw = File.join(dir, "v.h264")
        File.binwrite(raw, take.pictures[first, n].join)
        vf = size ? ["crop=#{size[0]}:#{size[1]}:0:0"] : []
        if w && size != [w, h]
          vf << "scale=#{w}:#{h}:force_original_aspect_ratio=decrease" << "pad=#{w}:#{h}:(ow-iw)/2:(oh-ih)/2"
        end
        # -vsync: the name every ffmpeg knows (-fps_mode is 5.1 and later),
        # and it grumbles about the times of pictures it only counts: fatal
        ffmpeg("-v", "fatal", "-f", "h264", "-i", raw, *(vf.empty? ? [] : ["-vf", vf.join(",")]), "-vsync", "0",
               "-start_number", first.to_s, File.join(dir, "%d.png"))
      end
    end

    def self.concat_list(times, ext)
      times.each_with_index.map do |t, i|
        d = times[i + 1] ? times[i + 1] - t : 0.066
        "file '#{i}.#{ext}'\nduration #{format('%.4f', d)}\n"
      end.join
    end

    def self.check_ffmpeg
      return if system("ffmpeg", "-version", out: File::NULL, err: File::NULL)
      raise Error, "recording needs ffmpeg on this PC (e.g. sudo apt install ffmpeg)"
    end

    private

    def open(mode)
      @s = @link.open_stream(mode == :h264 ? "/ws_video" : "/stream", websocket: mode == :h264)
      @buf = "".b
      @seen = clock            # when the last picture came
      @fresh = true            # none of this connection's yet
    end

    def open_again(mode)
      @s.close
      begin
        open(mode)
      rescue Error, SystemCallError
        raise if clock > @until
        sleep 0.5
        retry
      end
    end

    # A message is type (1), flags (bit 0: a key frame), the encoded width
    # and the time in ms; then the size to show and the encoded height
    # (firmware before 2026-12 has not these six bytes); then the picture,
    # from its first start code on.
    def take_h264(t)
      m = message
      return if m.nil? || m.bytesize < 12
      type, flags, _, ms = m.unpack("CCvV")
      at = m.index(START_CODE, 8)
      return if type != 1 || at.nil?
      return if @fresh && flags & 1 == 0     # begin at a key frame
      # the board counts from the start of its stream; a new one goes on
      # where this PC's clock says
      if @fresh
        @zero = clock - ms / 1000.0 if t.times.empty?
        @shift = t.times.empty? ? 0 : [clock - @zero, t.times[-1] + 0.01].max - ms / 1000.0
      end
      @fresh = false
      @seen = clock
      t.sizes << (at >= 14 ? m.unpack("x8vv") : nil)
      t.pictures << m.byteslice(at..)
      t.times << ms / 1000.0 + @shift
    end

    def take_jpeg(t, start)
      loop do
        if (a = @buf.index(SOI)) && (b = @buf.index(EOI, a + 2))
          t.pictures << @buf.slice!(0, b + 2).byteslice(a..)
          t.times << clock - start
          @seen = clock
          return
        end
        fill
      end
    end

    # The next binary WebSocket message; nil when the time is up first (a
    # screen that stands still sends no pictures, only other messages).
    def message
      loop do
        op, len = bytes(2).unpack("C2")
        len &= 0x7F
        len = bytes(2).unpack1("n") if len == 126
        len = bytes(8).unpack1("Q>") if len == 127
        data = bytes(len)
        raise Error, "the board closed the stream" if op & 15 == 8
        return data if op & 15 == 2
        return nil if clock > @until
        raise Stalled if clock - @seen > STALL
      end
    end

    def bytes(n)
      fill while @buf.bytesize < n
      @buf.slice!(0, n)
    end

    def fill
      until IO.select([@s], nil, nil, 0.5)
        raise Stalled if @zero && clock - @seen > STALL && clock < @until
        raise Error, "nothing from the board for #{TIMEOUT} s" if clock - @seen > TIMEOUT
      end
      @buf << @s.readpartial(65_536)
    rescue EOFError, SystemCallError
      raise Error, "the board closed the stream"
    end

    def ffmpeg(*args)
      system("ffmpeg", "-v", "error", "-y", *args) or raise Error, "ffmpeg failed"
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  class Devices
    # Records the screen for seconds into out (an .mp4).
    def record(seconds, out, device: nil, mode: :h264, scale: 3)
      raise Error, "record needs how many seconds (a number over 0)" unless seconds.is_a?(Numeric) && seconds.positive?
      raise Error, "the scale is 1 to 8" unless (1..8).cover?(scale)
      Recorder.check_ffmpeg
      name, l, _d, st = link(device)
      raise Error, "#{name} has no remote desktop (/status mode none)" if st["mode"] == "none"
      rec = Recorder.new(l)
      t = rec.take(seconds, mode: mode)
      FileUtils.mkdir_p(File.dirname(out))
      rec.write(t, out, scale: scale)
      span = t.times[-1] - t.times[0]
      { device: name, file: out, mode: mode, seconds: span.round(1),
        pictures_a_second: ((t.times.size - 1) / span).round(1),
        longest_gap_ms: (t.times.each_cons(2).map { |a, b| b - a }.max * 1000).round,
        joined_again: t.joins.positive? ? t.joins : nil, note: t.note }.compact
    end
  end
end
