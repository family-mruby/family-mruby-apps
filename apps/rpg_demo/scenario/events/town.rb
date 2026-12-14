# The town of Kona: Mina joins here. The shops stand before their houses.
music :town

person :mina, look: "Mage-Cyan", at: [14, 12], dir: :down do
  say "ミナ「あなたたち、お城の 人？\n竜を 封じに いくのね。」"
  say "ミナ「封印の ことばは わたしの 家に\nつたわっているの。\nわたしも いっしょに いく！」"
  join :mina
end

person :fisher, look: "Soldier-Blue", at: [12, 9], dir: :down do
  if flag?(:dragon_sealed)
    say "男「ゆれが やんだら、池に\n魚が もどってきたよ。」"
  else
    say "男「ゆれの せいで、池の 魚が\nみんな にげちまった。」"
  end
end

person :girl, look: "Archer-Purple", at: [5, 6], walk: 3 do
  if in_party?(:rita)
    say "娘「リタ、ぶじだったのね！」"
  else
    say "娘「ゆみの じょうずな リタが\n南西の ほら穴へ いったきり\nもどらないの。」"
  end
end

person :boy, look: "Soldier-Yellow", at: [18, 14], walk: 2 do
  if flag?(:dragon_sealed)
    say "少年「竜を 封じたって ほんと？\nすごいや！」"
  else
    say "少年「北の山から ときどき\nうなり声が きこえるんだ。」"
  end
end

person :old, look: "Warrior-Red", at: [3, 12], dir: :right do
  say "老人「南西の ほら穴は 町の\n南を ずっと いった さきじゃ。\nどくけしそうを わすれずにな。」"
end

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
