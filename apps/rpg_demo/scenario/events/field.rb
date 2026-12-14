# The field: weak monsters roam it. The dragon's lair opens in the northern
# mountains, but lets the party in only with the seal stone.
music :field
encounter every: 20, foes: [:jelly, :bat, :fox, :snail, :bee, :snake]

step at: [30, 3] do
  if flag?(:dragon_sealed)
    say "ほら穴は しずまりかえっている。"
  elsif has?("封印の石")
    say "封印の石が かすかに ひかった……"
    warp :lair1, 2, 3, :down
  else
    say "おくから おそろしい うなり声が\nひびいてくる。\n封印の石が なければ……。"
  end
end
