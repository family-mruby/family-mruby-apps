# Swing Adventure: shows the guardian (RrBoss), its waves and stones, and how
# many blows it still takes.

class RrBossView
  OFF = -600
  BW = RrArt::BODY_W
  AW = RrArt::ARM_W
  BH = RrArt::BOSS_H
  AH = RrArt::ARM_H          # and where the pictures facing left begin
  WAVE_R = [9, 9, 14, 14]
  ROCK_R = [6, 6, 20, 20]
  ORB_R = [11, 11, 10, 10]

  # sheet, items: SpriteImages
  def initialize(canvas, sheet, items)
    @body = SpriteInstance.new(canvas, sheet, x: OFF, y: OFF, z: 3)
    @arm = SpriteInstance.new(canvas, sheet, x: OFF, y: OFF, z: 4)
    @waves = Array.new(RrBoss::WAVES) { part(canvas, items, RrArt::WAVE, WAVE_R, 5) }
    @rocks = Array.new(RrBoss::ROCKS) { part(canvas, items, RrArt::ROCK, ROCK_R, 5) }
    @marks = Array.new(RrBoss::HP) { part(canvas, items, RrArt::ORB, ORB_R, 20) }
    @cell = -1
    @shown = false
  end

  def part(canvas, items, n, r, z)
    s = SpriteInstance.new(canvas, items, x: OFF, y: OFF, z: z)
    s.source_rect = [n * 32 + r[0], r[1], r[2], r[3]]
    s
  end

  def hide
    return unless @shown
    @shown = false
    [@body, @arm].each { |s| s.move(OFF, OFF) }
    [@waves, @rocks, @marks].each { |l| l.each { |s| s.move(OFF, OFF) } }
  end

  def show(b, vx, vy)
    x = b.x / 16 - vx
    return hide if b.state == RrBoss::GONE || x < -90 || x > 516
    @shown = true
    y = b.foot - BH - vy
    s = b.state
    t = b.t
    body = s == RrBoss::HIT || s == RrBoss::DIE ? (t & 4 == 0 ? 2 : 0) : (s == RrBoss::WALK ? t / 8 & 1 : 0)
    arm = s == RrBoss::RAISE && t > 6 || s == RrBoss::HOLD ? 1 : (s == RrBoss::SLAM ? 2 : 0)
    c = body * 10 + arm + (b.face < 0 ? 100 : 0)
    if c != @cell
      @cell = c
      top = b.face < 0 ? AH : 0
      @body.source_rect = [body * BW, top, BW, BH]
      @arm.source_rect = [BW * 3 + arm * AW, top, AW, AH]
    end
    shake = s == RrBoss::SLAM && t > 4 && t < 14 || s == RrBoss::DIE ? (t & 2) - 1 : 0
    @body.move(x - BW / 2, y + shake)
    @arm.move(b.face < 0 ? x - AW + 16 : x - 16, y + BH - AH + shake)
    show_thrown(b, vx, vy)
    i = 0
    while i < @marks.size
      @marks[i].move(s != RrBoss::SLEEP && i < b.hp ? 191 + i * 15 : OFF, 8)
      i += 1
    end
  end

  def show_thrown(b, vx, vy)
    w = b.waves
    i = 0
    while i < @waves.size
      if w[i * 2 + 1] != 0
        @waves[i].move(w[i * 2] - 7 - vx, b.foot - 14 - vy + (b.t & 1))
      else
        @waves[i].move(OFF, OFF)
      end
      i += 1
    end
    r = b.rocks
    i = 0
    while i < @rocks.size
      t = r[i * 3 + 2]
      if t >= 0                # first it only looks over the edge, trembling
        @rocks[i].move(r[i * 3] - 10 - vx + (t < RrBoss::WARN ? (t & 2) - 1 : 0), r[i * 3 + 1] - 10 - vy)
      else
        @rocks[i].move(OFF, OFF)
      end
      i += 1
    end
  end
end
