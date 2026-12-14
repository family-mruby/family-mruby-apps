# The town's people (test content for step 2; the story comes in step 6).

person :fisher, look: "Soldier-Blue", at: [12, 9], dir: :down do
  say "男「この池には、昔は魚が\nたくさんいたんだがなあ。」"
end

person :girl, look: "Archer-Purple", at: [5, 6], walk: 3 do
  say "娘「北の城には、もう\n行ってみた？」"
end

person :boy, look: "Soldier-Yellow", at: [18, 14], walk: 2 do
  if flag?(:castle_entered)
    say "少年「お城の中、どうだった？\nいいなあ。」"
  else
    say "少年「お城に入ってみたいなあ。」"
  end
end

person :old, look: "Warrior-Red", at: [3, 12], dir: :right do
  say "老人「町を出て北へ行けば、\n王さまの城じゃ。」"
end

# The town's services (test content for step 4): they stand before their houses.
person :smith, look: "Warrior-Red", at: [3, 3], dir: :down do
  say "武器屋「ぶきと ぼうぐの みせだよ。」"
  shop "こんぼう", "銅のつるぎ", "短い弓", "かしのつえ", "皮のよろい", "旅人のローブ", "皮のたて", "皮のぼうし"
end

person :grocer, look: "Mage-Red", at: [5, 3], dir: :down do
  shop "やくそう", "上やくそう", "どくけしそう"
end

person :innkeeper, look: "Soldier-Blue", at: [9, 3], dir: :down do
  inn 3
end

person :priest, look: "Character-Base", at: [17, 3], dir: :down do
  church
end
