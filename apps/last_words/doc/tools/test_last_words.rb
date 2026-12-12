# Quick check of the rules for last_words, run on the PC:
#   ruby apps/last_words/doc/tools/test_last_words.rb [seed]
# Plays one family for 30 generations and checks what must always hold.
class FmrbApp; end
load File.expand_path("../../last_words.app.rb", __dir__)

srand(ARGV[0].to_i) if ARGV[0]
g = LwGame.new({})
steps_all = []
depths = []
30.times do
  steps = 0
  while !g.dead && steps < 4000
    g.step
    g.take_events
    steps += 1
  end
  raise "never died" unless g.dead
  steps_all << steps
  depths << g.depth
  w = g.last_words
  raise "bad words #{w}" unless w.size == 3 && w.compact.uniq.size == w.compact.size
  g.inherit(w[rand(3)])
  raise "creed too long" if g.creed.size > LwGame::CREED_MAX
  raise "too many instincts" if g.instincts.size > LwGame::INSTINCT_MAX
  raise "gene out of range" unless g.genes.all? { |v| v >= 1 && v <= LwGame::GENE_MAX }
  # what the app saves comes back (the purse is left out: a new life
  # spends it on potions as soon as it starts)
  data = g.to_data
  copy = {}
  data.each { |k, v| copy[k] = v.is_a?(Array) ? v.dup : v }
  back = LwGame.new(copy).to_data
  data.each_key do |k|
    next if k == "purse"
    raise "save/load lost #{k}" unless back[k] == data[k]
  end
  g.new_life
end
avg = steps_all.sum / steps_all.size
puts "steps: #{steps_all.inspect}"
puts "avg steps #{avg} (~#{avg * 160 / 1000}s at 160ms)"
puts "depths: #{depths.inspect}"
puts "genes #{g.genes.inspect} instincts #{g.instincts.inspect} creed #{g.creed.inspect} purse #{g.purse}"
puts "ok"
