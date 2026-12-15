# Make the tunes a game plays from their MML.
#
#   ruby apps/rd_engine/tools/make_music.rb GAME_DIR
#
# Reads the game's (apps/<id>) scenario/src/music/*.mml and writes scenario/sounds/<name>.fmsq with
# Family mruby's fmruby-core/tools/mml2fmsq.rb (FMRB_CORE names the
# fmruby-core checkout; by default the family-mruby checkout beside this one).
# First it checks that a tune's parts are equally long: a looping tune whose
# parts differ drifts apart a little more each time round. PC only.
APP = File.expand_path(ARGV[0] || abort("usage: make_music.rb GAME_DIR"))
CORE = ENV["FMRB_CORE"] || File.expand_path("../../../../family-mruby/fmruby-core", __dir__)
TOOL = File.join(CORE, "tools", "mml2fmsq.rb")
abort "no #{TOOL} (set FMRB_CORE to the fmruby-core checkout)" unless File.exist?(TOOL)
WHOLE = 96

# A part's length in clocks (the notes, rests and lengths mml2fmsq reads).
def clocks(text)
  len = 4
  total = 0
  text.scan(/([a-gr])([+#-]?)(\d*)(\.*)|l(\d+)|[ov<>](\d*)/) do |note, _acc, n, dots, l, _o|
    if l
      len = l.to_i
    elsif note
      base = WHOLE / (n.empty? ? len : n.to_i)
      step = base / 2
      dots.size.times { base += step; step /= 2 }
      total += base
    end
  end
  total
end

Dir[File.join(APP, "scenario", "src", "music", "*.mml")].sort.each do |src|
  parts = File.readlines(src, chomp: true).map(&:strip)
              .reject { |l| l.empty? || l.start_with?("#") || l =~ /\A(bpm|velocity|loop)\b/i }
  lengths = parts.map { |p| clocks(p.downcase) }
  abort "#{src}: the parts differ in length (#{lengths.join(', ')} clocks)" if lengths.uniq.size > 1
  out = File.join(APP, "scenario", "sounds", File.basename(src, ".mml") + ".fmsq")
  system("ruby", TOOL, src, out, exception: true)
  puts "#{File.basename(out)}: #{lengths[0] / WHOLE.to_f} whole notes, #{File.size(out)} bytes"
end
