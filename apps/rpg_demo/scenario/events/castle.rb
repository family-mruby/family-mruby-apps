# The castle's people and events (test content for step 2; the story comes
# in step 6). The language is in engine/event.rb.

person :gate_guard, look: "Soldier-Red", at: [8, 12], dir: :right do
  if flag?(:guard_greeted)
    say "兵士「北の部屋の宝箱には、\n鍵が入っているそうだ。」"
  elsif ask "兵士「旅の方か。城の中を\n見ていかれるか？」"
    set :guard_greeted
    say "兵士「どうぞ。扉は押せば開く。」"
  else
    say "兵士「そうか。気をつけてな。」"
  end
end

person :maid, look: "Mage-Red", at: [9, 6], walk: 3 do
  say "侍女「王さまは今、遠くの国へ\nお出かけです。」"
end

person :sage, look: "Character-Base", at: [5, 2], dir: :down do
  if has?("銅のかぎ")
    say "老人「その鍵で、東の扉が開く。」"
  else
    i = choose "老人「何を聞きたい？」", "宝箱", "鍵", "べつに"
    case i
    when 0 then say "老人「宝箱は、前に立って\n調べると開くぞ。」"
    when 1 then say "老人「鍵の扉は、鍵がなければ\n開かぬ。」"
    else say "老人「そうか。」"
    end
  end
end

chest at: [2, 2], item: "銅のかぎ"
chest at: [13, 2], gold: 120

search at: [3, 6] do
  say "松明が 燃えている。"
end

search at: [15, 12] do
  if flag?(:castle_herb)
    say "とくに 変わったものは ない。"
  else
    set :castle_herb
    give "やくそう"
    say "床のすきまに やくそうが 落ちていた。"
  end
end

step at: [9, 10] do
  unless flag?(:castle_entered)
    set :castle_entered
    say "ひんやりとした 石の城だ。"
  end
end
