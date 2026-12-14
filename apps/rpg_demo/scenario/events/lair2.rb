# The dragon's lair, the deep floor: the dragon waits in its hall.
music :dungeon
outside :field, 30, 4, :down
encounter every: 14, foes: [:lizard, :venom, :bison, :knight, :wyrm]

step at: [13, 9] do
  unless flag?(:dragon_sealed)
    say "ゴゴゴゴ……\n竜が 目を ひらいた！"
    say "ガンクリュウ「ちいさき ものどもよ、\nまた わしを ねむらせに きたか！」"
    if battle(:dragon, boss: true)
      say "ミナ「いまよ！ 封印の ことばを！」"
      say "封印の石が まばゆく ひかった！\nガンクリュウは 石の なかへ\nすいこまれていった……。"
      take "封印の石"
      set :dragon_sealed
      say "山の ゆれが ぴたりと やんだ。\nさあ、王さまに しらせに かえろう。"
      warp :field, 30, 4, :down
    end
  end
end

search at: [17, 6] do
  if flag?(:dragon_sealed)
    say "ふるい 封印の まほうじんだ。\nもう なにも おこらない。"
  else
    say "ふるい 封印の まほうじんが\nあやしく ひかっている。"
  end
end
