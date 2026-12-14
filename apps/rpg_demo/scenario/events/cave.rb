# The cave (test content for step 3): stronger monsters, and a boss to try
# a battle that cannot be fled.
outside :field, 8, 22, :down
encounter every: 16, foes: [:candle, :spider, :spikes, :bloodbat, :golem]

step at: [17, 6] do
  unless flag?(:dragon_beaten)
    say "地の底から うなり声が する……"
    if battle(:dragon, boss: true)
      set :dragon_beaten
      say "どうくつが しずかに なった。"
    end
  end
end
