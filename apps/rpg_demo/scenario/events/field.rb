# The field, in three lands. Each gatehouse's guard stands in its gateway
# until he lets the party by (then he is gone, for good: gone:). The dragon's
# lair opens at the northern peaks' foot, but lets the party in only with
# the seal stone.
music :field

# The monsters: the north beyond the range, the south-west over the river,
# and the middle (everything else).
encounter every: 18, foes: [:bee, :snake, :spider, :lizard], area: [0, 0, 47, 12]
encounter every: 18, foes: [:fox, :snail, :bee, :snake], area: [0, 14, 12, 39]
encounter every: 20, foes: [:jelly, :bat, :fox, :snail]

# The western gatehouse, over the bridge at the valley's mouth: the cave of
# the seal lies beyond.
person :west_guard, look: "Soldier-Blue", at: [6, 26], dir: :up, gone: :west_gate do
  if in_party?(:mina)
    say "兵士「おお、コナの ミナどのも\nいっしょか。封印の いえの\nかたなら まちがいない。」"
    say "兵士「とおるが よい。\nほら穴は 谷を ぬけた さきだ。」"
    set :west_gate
    leave :west_guard
  else
    say "兵士「この さきは 魔物の 谷。\n封印の ほら穴に いくなら\nコナの町で したくを ととのえよ。」"
  end
end

# The northern gatehouse, in the pass: only the bearer of the seal stone.
person :north_guard, look: "Soldier-Red", at: [23, 13], dir: :down, gone: :north_gate do
  if has?("封印の石")
    say "兵士「それは 封印の石……！\n王の おことばどおりだ。」"
    say "兵士「竜の巣は 山の むこう、\n川を わたって 西だ。\nどうか ぶじで。」"
    set :north_gate
    leave :north_guard
  else
    say "兵士「北の山の 関所だ。\n竜が めざめて あぶない。\n封印の石を もつ者しか とおせぬ。」"
  end
end

step at: [8, 3] do
  if flag?(:dragon_sealed)
    say "ほら穴は しずまりかえっている。"
  elsif has?("封印の石")
    say "封印の石が かすかに ひかった……"
    warp :lair1, 2, 3, :down
  else
    say "おくから おそろしい うなり声が\nひびいてくる。\n封印の石が なければ……。"
  end
end
