# 地下１階: the first floor. A rusty key opens the gate to the stairs down.
floor "地下１階", en: "B1F" do
  look :stone
  start 0, 0, :south
  encounters 10,
    [[:rat, 2, 4]],
    [[:bat, 1, 3]],
    [[:cap, 1, 2], [:rat, 1, 2]],
    [[:goblin, 1, 3]],
    [[:bones, 1, 2]]

  map <<~MAP
    +-+-+-+-+-+-+-+-+-+-+
    |u    |       D     |
    + +-+ + +-+-+-+ +-+ +
    | |f|   |     | |k| |
    + + +-+-+ +-+ + + + +
    |   |     | |   |   |
    +-+ + +-+-+ +-+-+-+D+
    |   | |         |   |
    + +-+ + +-+-+-+ + +-+
    |     Ds|     | |   |
    +-+-+-+ + +-+ + +-+ +
    |       | |d|   |   |
    + +-+-+-+ + +-+-+ + +
    | |     |g# |     | |
    + + +-+ +-+-+ +-+-+ +
    | | | |       |     |
    + + + +-+-+D+-+ +-+-+
    |   |   |     |     |
    +-+ +-+ + +-+ +-+-+ +
    |       D   |      t|
    +-+-+-+-+-+-+-+-+-+-+
  MAP

  event :u, mark: :up do
    ask :stairs_town do |yes|
      yes ? town : say(:stay)
    end
  end

  event :s do
    say "石碑「鍵は北東の行き止まりに眠る」", en: "A stone: the key sleeps north-east."
  end

  event :k, once: true do
    say "錆びた鍵を見つけた！", en: "You found a rusty key!"
    set :rusty_key
  end

  # The gate east of this cell.
  event :g, bump: :east do
    if flag?(:rusty_key)
      say "錆びた鍵で鉄格子が開いた。", en: "The rusty key opens the gate."
      open_side 4, 6, :east
    else
      say "鉄格子に鍵がかかっている。", en: "An iron gate is locked."
    end
  end

  event :f do
    play :spring
  end

  # Found only by searching the corner.
  event :t, search: true, once: true do
    say "壁の隙間に薬草が挟まっていた。", en: "A herb is tucked in a crack."
    give :herb
  end

  event :d, mark: :down do
    ask :stairs_down do |yes|
      yes ? go(1, 0, 0, :east) : say(:stay)
    end
  end
end
