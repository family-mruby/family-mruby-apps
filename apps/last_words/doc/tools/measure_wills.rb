# Balance check for last_words, run on the PC:
#   ruby apps/last_words/doc/tools/measure_wills.rb
# (1) each rule held as an instinct: average depth over 400 lives, against
#     none; (2) 40 families of 60 generations, taking the first words
#     offered ("pick") or any ("rand"): depth averaged per 10 generations.
class FmrbApp; end
load File.expand_path("../../last_words.app.rb", __dir__)

def life(g)
  s = 0
  while !g.dead && s < 4000
    g.step
    g.take_events
    s += 1
  end
  raise "stuck" unless g.dead
  s
end

N = 400
def avg_depth(fam)
  srand(42)
  g = LwGame.new(fam)
  t = 0
  N.times { life(g); t += g.depth; g.new_life }
  t.to_f / N
end
base = avg_depth({})
printf("%-14s %.2f\n", "(none)", base)
LwGame::WILLS.each_with_index do |w, i|
  d = avg_depth({ "instinct" => [i] })
  printf("%-14s %.2f (%+.2f)\n", w.rule, d, d - base)
end

[["pick", 0], ["rand", nil]].each do |name, pick|
  buckets = Array.new(6, 0)
  steps = 0
  runs = 40
  runs.times do |r|
    srand(r + 1)
    g = LwGame.new({})
    60.times do |gen|
      steps += life(g)
      buckets[gen / 10] += g.depth
      words = g.last_words
      g.inherit(words[pick || rand(3)])
      g.new_life
    end
  end
  puts "#{name}: depth by 10 gens #{buckets.map { |b| (b.to_f / runs / 10).round(1) }.inspect}  avg steps #{steps / runs / 60}"
end
srand(7)
g = LwGame.new({})
60.times { life(g); g.inherit(g.last_words[0]); g.new_life }
puts "after 60 (pick): genes #{g.genes.inspect} instincts #{g.instincts.inspect} creed #{g.creed.inspect}"
