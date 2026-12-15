# The cave of the seal: Rita is beset in the first hall; the seal stone lies
# at the end of the eastern passage, and its stone guardian wakes on the
# way in.
music :dungeon
outside :field, 5, 36, :down
encounter every: 16, foes: [:candle, :spider, :spikes, :bloodbat, :golem]

person :rita, look: "Archer-Green", at: [11, 4], dir: :left do
  say "リタ「あぶない！ まものが くる！」"
  if battle(:spider, :spider)
    say "リタ「たすかった……。わたしは リタ。\n封印の石を さがしに きたの？」"
    say "リタ「わたしも つれていって。\nキズの てあてなら まかせて！」"
    join :rita
  end
end

step at: [28, 7] do
  unless flag?(:guardian_beaten)
    say "いしの かべが うごきだした！\n「石を もとめる ものよ、\nちからを しめせ……」"
    if battle(:guardian, boss: true)
      set :guardian_beaten
      say "いしの ばんにんは くずれおちた。"
    end
  end
end

chest at: [4, 9], item: "銅のかぎ"
chest at: [28, 10], item: "封印の石"
