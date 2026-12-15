# The eastern watchtower, the top: Gaz, the dragon's lizard captain, keeps
# the pass's warrant here. Beating him gets it back.
music :dungeon
outside :field, 32, 29, :right
encounter every: 14, foes: [:ember, :lizard, :venom, :golem]

step at: [10, 5] do
  unless flag?(:gaz_beaten)
    say "トカゲの 戦士が たちはだかった！"
    say "ガズ「ガンクリュウさまの めざめを\nじゃまする ものは、この ガズが\nゆるさん！」"
    if battle(:gaz, boss: true)
      set :gaz_beaten
      say "ガズ「ぐっ……ガンクリュウさまが\nおまえたちなど……」\nガズは にげていった。"
      give "峠の通行手形"
      say "ユウは 峠の通行手形を とりかえした！"
    end
  end
end

search at: [10, 3] do
  say "竜の しるしが ゆかに\nきざまれている。"
end

chest at: [14, 2], gold: 300
