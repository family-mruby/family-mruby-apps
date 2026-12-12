# 地下２階: the second floor. A stone warden guards the sealed door.
floor "地下２階", en: "B2F" do
  look :stone
  start 0, 0, :east
  intro "冷たい風が吹き抜けている……", en: "A cold wind blows through..."
  encounters 12,
    [[:kobold, 2, 3]],
    [[:ooze, 1, 2], [:bat, 1, 3]],
    [[:centipede, 1, 2]],
    [[:eater, 1, 2], [:kobold, 1, 2]],
    [[:shade, 1, 2]],
    [[:bones, 2, 3]]

  map <<~MAP
    +-+-+-+-+-+-+-+-+
    |u    |   D     |
    +-+-+ + +-+ +-+ +
    |  h  |   |   | |
    + +-+-+-+ +-+ + +
    |f  |      p| | |
    + + + +-+-+ + + +
    | |   |   | |   |
    + +-+-+ + + +-+D+
    |     | |   |   |
    + +-+ + +-+-+ + +
    |   |   |     | |
    + + +-+-+ +-+-+ +
    | |     |   |w  |
    + +-+-+ +-+ + + +
    |      x|m    | |
    +-+-+-+-+-+-+-+-+
  MAP

  zone :dark, 3, 3, 3, 2           # cells (3,3) to (5,4)
  zone :quiet, 4, 6, 2, 1          # the way into the warden's hall

  event :u, mark: :up do
    if ask :stairs_up
      go 0, 5, 5, :south
    else
      say :stay
    end
  end

  # An old adventurer resting by the stairs.
  event :h do
    talk "老いた冒険者", en: "Old adventurer" do
      if flag?(:warden_down)
        line "番人を倒したのか。見事だ。", en: "You beat the warden. Well done."
      else
        line "南の奥に石の番人がおる。", en: "A stone warden waits south."
        topic = choose "何を聞く？", ["番人のこと", "The warden"], ["何も", "Nothing"],
                       en: "Ask about?"
        if topic == 0
          line "二度打ってくる。守りを固めよ。", en: "It strikes twice. Guard well."
          line "Lv3はほしいところだ。", en: "Be level 3 at least."
        else
          line "気をつけてな。", en: "Take care."
        end
      end
    end
  end

  event :f do
    play :spring
  end

  # A way into the warden's hall, for those who search the east wall.
  event :x, search: :east, once: true do
    say "壁の石がずれた。隠し扉だ！", en: "A stone shifts. A hidden door!"
    open_side 3, 7, :east
  end

  event :p do
    spin
  end

  event :w do
    say "めまいがした。景色が変わった気がする。", en: "You feel dizzy. Things look different."
    warp 0, 1, :east
  end

  event :m, once: true do
    say "石像が動き出し、扉の前に立ちはだかった！", en: "A statue stirs and bars the door!"
    fight [:warden, 1, 1]           # fleeing ends the event here
    say "番人は崩れ、ただの石に戻った。", en: "The warden crumbles back into stone."
    say "古い封印の扉。この先へはまだ進めない。", en: "An old sealed door. No way on yet."
    set :warden_down
  end
end
