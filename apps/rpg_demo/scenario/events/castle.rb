# Milde castle: the king's hall (the opening and the ending), the store
# room behind the locked door, the sage, the merchant and the healer.
# The language is in engine/event.rb.
music :town

# The opening: Yuu stands before the king when the game starts.
# The ending: back in the castle after the dragon is sealed.
arrive do
  if !flag?(:quest)
    say "ゆれが つづく ミルデの くに。\nユウは ハルト王に よばれた。"
    say "王「よく きてくれた、ユウ。\nこの ゆれは 北の山の 竜、\nガンクリュウが 目を さましたからだ。」"
    say "王「むかし 竜は 封印の石で\nねむらされた。その石は 南西の\nほら穴の おくに ある。」"
    say "王「石を さがしだし、竜の巣で\nふたたび 封じてくれ。\nコナの町の ミナが 封印の ことばを\nしっている はずだ。」"
    gold 100
    say "ユウは 100ゴールドを うけとった。"
    say "王「兵士の ガロを つれてゆけ。\nたのんだぞ。」"
    join :garo
    set :quest
  elsif flag?(:dragon_sealed) && !flag?(:ending)
    set :ending
    say "城の みんなが ユウたちを むかえた。"
    say "王「ゆれが おさまった。\nよくぞ 竜を 封じてくれた！」"
    say "王「ミルデの くには そなたたちを\nわすれぬ。ほんとうに ありがとう。」"
    say "こうして ミルデの くにに\nしずかな 日々が もどった。"
    ending
  end
end

person :king, look: "Warrior-Red", at: [12, 2], dir: :down do
  if flag?(:dragon_sealed)
    say "王「そなたたちは ミルデの ほこりだ。」"
  elsif has?("封印の石")
    say "王「封印の石を みつけたか！\n竜の巣は 北の山の ほら穴だ。\nきを つけてゆけ。」"
  else
    say "王「封印の石は 南西の ほら穴の\nおくだ。たのんだぞ。」"
  end
end

person :garo, look: "Soldier-Red", at: [14, 3], dir: :left do
  say "ガロ「王さま、おまかせを。」"
end

person :minister, look: "Character-Base", at: [10, 3], dir: :right do
  if flag?(:dragon_sealed)
    say "大臣「ゆれが おさまって、\nやっと ねむれるわい。」"
  else
    say "大臣「たびの したくは 町で するとよい。\nコナの町は 城の 南西じゃ。」"
  end
end

person :sage, look: "Mage-Red", at: [20, 2], dir: :down do
  i = choose "老人「なにを ききたい？」", "竜", "封印", "べつに"
  case i
  when 0 then say "老人「ガンクリュウは ひを はく。\nたいりょくを たかめてから いけ。」"
  when 1 then say "老人「石を もって 竜を たおせば、\n封印の ことばが とどくはずじゃ。」"
  else say "老人「そうか。」"
  end
end

person :merchant, look: "Soldier-Yellow", at: [4, 12], dir: :right do
  say "商人「城の 鍛冶の しなじなだよ。」"
  shop "鉄のやり", "魔法のつえ", "鋼のつるぎ", "大きな弓", "くさりかたびら", "魔法のローブ", "鉄のたて", "鉄かぶと"
end

person :healer, look: "Archer-Purple", at: [20, 12], dir: :left do
  if ask "シスター「おつかれでしょう。\nやすんで いきますか？」"
    recover
    say "みんなの キズが いえた。"
  else
    say "シスター「どうぞ ごぶじで。」"
  end
end

person :gate_guard, look: "Soldier-Blue", at: [10, 17], dir: :right do
  if flag?(:dragon_sealed)
    say "兵士「えいゆうの おかえりだ！」"
  else
    say "兵士「城を 出て 南西へ ゆけば\nコナの町だ。」"
  end
end

person :soldier, look: "Soldier-Blue", at: [6, 8], walk: 3 do
  say "兵士「ひがしの 部屋の シスターは\nただで キズを なおしてくれるぞ。」"
end

chest at: [2, 2], item: "鉄のたて"
chest at: [5, 2], gold: 300
