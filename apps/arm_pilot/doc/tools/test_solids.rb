# Host test of the arm's 3D picture (solids.rb): the hand is where the arm's
# own calculation puts it, what is nearer is drawn later, and nothing that
# looks away is drawn. No screen.
#
#   ruby apps/arm_pilot/doc/tools/test_solids.rb [DIR]
#
# DIR: where asterism's examples/arm is (default: ../asterism beside this
# repository); without it the comparison with lib/kinematics.rb is skipped.
require "minitest/autorun"

load File.expand_path("../../solids.rb", __dir__)
ARM_DIR = ARGV.shift || File.expand_path("../../../../../asterism/examples/arm", __dir__)
KINEMATICS = File.join(ARM_DIR, "lib/kinematics.rb")

class TestArmSolids < Minitest::Test
  RANGES = [167, 119, 149, 144, 155, 179].freeze
  READY = [17.97, -15.19, -82.25, 7.44, 0.0, 17.97].freeze
  # Each part and thing has a color of its own, the same in every light.
  OWN = (0...ArmSolids::ARM).flat_map { |i| [i] * 4 }.freeze

  def setup
    @s = ArmSolids.new(OWN)
    @s.view(400, 300)
    @s.look(-0.6, -0.5)
    @random = Random.new(1)
  end

  def postures = [[0.0] * 6, READY] + Array.new(18) { RANGES.map { |r| @random.rand(-r.to_f..r.to_f) } }

  def test_the_hand_is_where_the_arm_says
    skip "no #{KINEMATICS}" unless File.exist?(KINEMATICS)
    require KINEMATICS
    k = Arm::Kinematics.new
    worst = postures.map do |a|
      @s.pose(a, 50)
      k.tool(a).zip(@s.tool).map { |x, y| (x * 1000 - y).abs }.max
    end.max
    puts "farthest from kinematics.rb: #{worst} mm"
    assert_operator worst, :<, 0.01
    @s.pose(READY, 50)
    f = k.frames(READY)
    6.times { |i| f[i][0].zip(@s.point(i + 1, 0, 0, 0)).each { |x, y| assert_in_delta x * 1000, y, 0.01 } }
  end

  def test_the_fingers_close_on_the_tool_point
    far = [0, 100].map do |g|
      @s.pose(READY, g)
      a, b = [10, 11].map { |p| @s.m[12 * p, 3] }
      Math.sqrt(a.zip(b).sum { |x, y| (x - y)**2 })
    end
    assert_operator far[0], :<, 16   # 9 mm of it is finger
    assert_operator far[1], :>, 45
  end

  # The part whose triangle was drawn last over a dot, against the part a ray
  # through that dot meets first.
  def test_what_is_nearer_covers
    wrong = seen = 0
    postures.each_with_index do |a, i|
      @s.look(i * 0.7, -0.1 - (i % 5) * 0.25)
      @s.put_things([thing("box", [0.2, 0.0, 0.02]), thing("cylinder", [0.0, 0.2, 0.02])], [20] * 4 + [21] * 4)
      @s.pose(a, 60)
      n = @s.paint
      400.times do
        x = @random.rand(400)
        y = @random.rand(300)
        top = (0...n).reverse_each.find { |t| inside?(t, x, y) }
        near = ray(x, y)
        next if top.nil? || near.nil?
        seen += 1
        wrong += 1 if (@s.tint[top] >= 20 ? @s.tint[top] - 8 : @s.tint[top]) != near
      end
    end
    puts "#{wrong} of #{seen} dots show another part than the nearest"
    assert_operator wrong, :<, seen * 0.04
  end

  def test_only_faces_that_look_here
    @s.pose(READY, 50)
    n = @s.paint
    # A box shows three faces at most, a post four sides and one end.
    assert_operator n, :<=, 10 * 6 + 2 * (8 + 6)
    n.times do |t|
      x0, y0, x1, y1, x2, y2 = @s.tri[6 * t, 6]
      # y goes down on the screen; a dot of rounding is allowed
      assert_operator (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0), :<=, 60
    end
  end

  # stand (what draw_mesh gets) against the axes, turned roll, pitch, yaw as
  # components/fmrb_gfx/fmrb_gfx3d.c of the firmware does.
  def test_the_angles_for_the_meshes
    postures.each do |a|
      @s.pose(a, 30)
      ArmSolids::ARM.times do |p|
        x, y, z, *turns = @s.stand(p)
        sy, sp, sr = turns.map { |t| Math.sin(t / 512.0 * Math::PI) }
        cy, cp, cr = turns.map { |t| Math.cos(t / 512.0 * Math::PI) }
        r = [[cy * cr - sy * sp * sr, -cy * sr - sy * sp * cr, sy * cp], [cp * sr, cp * cr, sp],
             [-sy * cr - cy * sp * sr, sy * sr - cy * sp * cr, cy * cp]]
        m = @s.m[12 * p, 12]
        assert_in_delta m[1] * -10, x, 1
        assert_in_delta m[2] * 10, y, 1
        assert_in_delta m[0] * 10, z, 1
        want = [m[6, 3].map(&:-@), m[9, 3], m[3, 3]].map { |v| [-v[1], v[2], v[0]] }.transpose
        r.flatten.zip(want.flatten).each { |u, v| assert_in_delta v, u, 0.012 }
      end
    end
  end

  def test_a_ball_and_a_picture_without_the_arm
    @s.put_things([thing("sphere", [0.1, 0.1, 0.02])], [7] * 4)
    @s.pose(READY, 50)
    n = @s.paint
    ball = (0...n).find { |t| @s.tint[t] == -8 }
    refute_nil ball
    assert_equal @s.spot(100, 100, 20), @s.tri[6 * ball, 2]
    assert_in_delta 20 * @s.focal / 1100, @s.tri[6 * ball + 2], 3
  end

  private

  def thing(shape, pos) = { "shape" => shape, "size" => [0.04, 0.04, 0.04], "pos" => pos, "quat" => [1.0, 0.0, 0.0, 0.0] }

  def inside?(t, x, y)
    c = @s.tri[6 * t, 6].each_slice(2).to_a
    s = 3.times.map { |i| (c[(i + 1) % 3][0] - c[i][0]) * (y - c[i][1]) - (c[(i + 1) % 3][1] - c[i][1]) * (x - c[i][0]) }
    s.all? { |v| v > 0 } || s.all? { |v| v < 0 }
  end

  # The part (posts as their boxes) that is met first from the eye through a dot.
  def ray(x, y)
    d = [(x - 200) / @s.focal, (150 - y) / @s.focal, 1.0]
    v = @s.instance_variable_get(:@v)
    best = nil
    @s.n.times do |p|
      c = v[12 * p, 3]
      near = -1e9
      far = 1e9
      3.times do |j|
        a = v[12 * p + 3 + 3 * j, 3]
        along = d.zip(a).sum { |q, r| q * r }
        at = c.zip(a).sum { |q, r| q * r }
        h = @s.h[3 * p + j]
        t = [(at - h) / along, (at + h) / along].minmax
        near = [near, t[0]].max
        far = [far, t[1]].min
      end
      best = [near, p] if near < far && (best.nil? || near < best[0])
    end
    best && best[1]
  end
end
