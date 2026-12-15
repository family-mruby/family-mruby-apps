# The field, in three lands. Each gatehouse's guard stands in its gateway
# until he lets the party by (then he is gone, for good: gone:). The dragon's
# lair opens at the northern peaks' foot, but lets the party in only with
# the seal stone.
music :field

# The monsters: the north beyond the range, the south-west over the river,
# the south-east round the highland, and the middle (everything else).
encounter every: 18, foes: [:bee, :snake, :spider, :lizard], area: [0, 0, 47, 12]
encounter every: 18, foes: [:fox, :snail, :bee, :snake], area: [0, 14, 12, 39]
encounter every: 18, foes: [:snake, :spider, :candle, :bloodbat], area: [28, 21, 47, 39]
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

# The northern gatehouse, in the pass: only the bearer of the seal stone,
# with the pass's warrant (taken to the eastern watchtower by the dragon's men).
person :north_guard, look: "Soldier-Red", at: [23, 13], dir: :down, gone: :north_gate do
  if has?("封印の石") && !has?("峠の通行手形")
    say "兵士「それは 封印の石……！\nだが 峠の 通行手形が なければ\n門は あけられぬ きまりだ。」"
    say "兵士「手形は 東の 物見の塔に\nあずけてあったが、竜の 手下に\nのっとられて しまったのだ。」"
    say "兵士「塔は 東の 高台の 上だ。\n高台へは 東がわの 石段から\nのぼれる。」"
  elsif has?("封印の石")
    say "兵士「封印の石と 峠の 通行手形……！\n王の おことばどおりだ。」"
    say "兵士「竜の巣は 山の むこう、\n川を わたって 西だ。\nどうか ぶじで。」"
    set :north_gate
    leave :north_guard
  else
    say "兵士「北の山の 関所だ。\n竜が めざめて あぶない。\n封印の石を もつ者しか とおせぬ。」"
    say "兵士「それに 峠の 通行手形も\nいるのだ。」"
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

# What the dead ends hold (tools/gen_field.rb puts the chests, signs and
# stones there): a chest or a hidden find, and a word from a sign or a
# stone, which tells of the hidden ones.
chest at: [20, 38], item: "上やくそう"
chest at: [3, 37], item: "どくけしそう"
chest at: [39, 34], item: "いにしえの剣"

search at: [17, 28] do
  say "立て札に こう 書いてある。\n「この さき 海。\nなにも ないぞ。」"
end

search at: [29, 28] do
  say "古い 石碑だ。\n「高台の 物見は、竜の くるを\n火で しらせる ために たてられた」"
end

search at: [2, 11] do
  say "古い 石碑だ。\n「この 山なみが 千年の あいだ\n竜の ねむりを まもってきた」"
end

search at: [45, 6] do
  say "苔むした 石碑だ。\n「森の 南の はずれ、海を のぞむ\n草の 根もとに 星を うめる」"
end

search at: [45, 11] do
  if flag?(:found_crown)
    say "とくに 変わったものは ない。"
  else
    set :found_crown
    give "星のかんむり"
    say "草の 根もとに なにか うまっている。\nユウは 星のかんむりを 見つけた！"
  end
end

search at: [3, 3] do
  say "石碑に きざまれている。\n「狩人 ここに ねむる。\n竜に 弓を ひいた ただ ひとりの 者」"
  say "「その 弓は 西の はしに\nいまも ねむる」"
end

search at: [1, 3] do
  if flag?(:found_bow)
    say "とくに 変わったものは ない。"
  else
    set :found_bow
    give "銀の弓"
    say "土の 中に 細長い 包みが ある。\nユウは 銀の弓を 見つけた！"
  end
end

search at: [45, 37] do
  say "朽ちかけた 立て札だ。\n「灯台守の 小屋 あと。\nたくわえは 足もとに」"
end

search at: [43, 38] do
  if flag?(:found_jar)
    say "とくに 変わったものは ない。"
  else
    set :found_jar
    gold 200
    say "土の 中に 古い つぼが ある。\n200ゴールドを 手に入れた！"
  end
end
