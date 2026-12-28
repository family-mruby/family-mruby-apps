# Host test of the arm's 3D picture (solids.rb, shapes.rb): the hand is where the
# arm's own calculation puts it, the shapes are closed and look outward, and
# with the faces put in order as the firmware's fill_meshes does, what is nearer
# is what is seen. No screen.
#
#   ruby apps/arm_pilot/doc/tools/test_solids.rb [DIR]
#
# DIR: where asterism's examples/arm is (default: ../asterism beside this
# repository); without it the comparison with lib/kinematics.rb is skipped.
require "minitest/autorun"

# What shapes.rb needs of the firmware: a Mesh that keeps what it is given.
module FmrbGfx
  Mesh = Struct.new(:points, :lines, :color, :faces) do
    def initialize(points, lines, color, faces:) = super(points, lines, color, faces)
  end
end
load File.expand_path("../../solids.rb", __dir__)
load File.expand_path("../../shapes.rb", __dir__)
ARM_DIR = ARGV.shift || File.expand_path("../../../../../asterism/examples/arm", __dir__)
KINEMATICS = File.join(ARM_DIR, "lib/kinematics.rb")

class TestArmSolids < Minitest::Test
  RANGES = [167, 119, 149, 144, 155, 179].freeze
  READY = [17.97, -15.19, -82.25, 7.44, 0.0, 17.97].freeze
  WIDTH = 400
  HEIGHT = 300

  def setup
    @s = ArmSolids.new
    @s.view(WIDTH, HEIGHT)
    @s.look(-0.6, -0.5)
    @arm = ArmShapes.arm(1, 2)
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
    gap = [0, 100].map do |g|
      @s.pose(READY, g)
      a, b = [12, 13].map { |p| @s.places[p][1, 3] }
      Math.sqrt(a.zip(b).sum { |x, y| (x - y)**2 }) / 10 - 2 * 19 # the pads' insides
    end
    assert_operator gap[0], :<, 8
    assert_operator gap[1], :>, 35
  end

  # The angles the firmware gets, against the frames' axes.
  def test_the_places_turn_as_the_frames
    postures.each do |a|
      @s.pose(a, 30)
      8.times do |frame|
        [[0, 0, 0], [100, 0, 0], [0, 100, 0], [0, 0, 100]].each do |p|
          want = @s.point(frame, *p)
          world(@s.places[frame], p).zip(want).each { |x, y| assert_in_delta y, x, 0.8 }
        end
      end
      # the pads' tips keep to the tool point's height over the palm
      mid = world(@s.places[12], [12.5, 38.6, -8.2]).zip(world(@s.places[13], [-12.5, 38.6, -8.2])).map { |x, y| (x + y) / 2 }
      off = mid.zip(@s.tool).map { |x, y| x - y }
      assert_operator Math.sqrt(off.sum { |v| v * v }), :<, 25
    end
  end

  def test_a_thing_turned
    c = Math.sqrt(0.5)
    [[1.0, 0, 0, 0], [c, 0, 0, c], [c, 0, c, 0], [c, 0, -c, 0], [0.5, 0.5, 0.5, 0.5], [0.8, 0.0, 0.6, 0.0], [0.36, 0.48, 0.64, 0.48]].each do |q|
      place = ArmSolids.thing_place("pos" => [0.1, 0.2, 0.05], "quat" => q)
      w, x, y, z = q
      [[10, 0, 0], [0, 10, 0], [0, 0, 10]].each do |p|
        t = [2 * (y * p[2] - z * p[1]), 2 * (z * p[0] - x * p[2]), 2 * (x * p[1] - y * p[0])]
        want = [p[0] + w * t[0] + y * t[2] - z * t[1] + 100, p[1] + w * t[1] + z * t[0] - x * t[2] + 200, p[2] + w * t[2] + x * t[1] - y * t[0] + 50]
        world(place, p).zip(want).each { |u, v| assert_in_delta v, u, 0.2, q.inspect }
      end
    end
  end

  # Every side of a face is walked the other way by one other face; only the
  # open ends of the tubes have eight that are not. And the shape is not
  # inside out.
  def test_the_shapes_look_outward
    things = %w[box cylinder sphere].map { |n| ArmShapes.thing(n, [0.04, 0.05, 0.06], 1) }
    open = (@arm + things).map do |m|
      sides = Hash.new(0)
      volume = 0
      p = m.points.each_slice(3).to_a
      m.faces.each do |f|
        f.each_with_index { |v, i| sides[[v, f[(i + 1) % f.size]]] += 1 }
        (1..f.size - 2).each do |i|
          a, b, c = [f[0], f[i], f[i + 1]].map { |v| p[v] }
          volume += a[0] * (b[1] * c[2] - b[2] * c[1]) + a[1] * (b[2] * c[0] - b[0] * c[2]) + a[2] * (b[0] * c[1] - b[1] * c[0])
        end
      end
      assert_equal 1, sides.values.max
      # the firmware's axes are left-handed: outward is below 0
      assert_operator volume, :<, 0
      sides.keys.count { |a, b| !sides.key?([b, a]) } / 8
    end
    assert_equal [0, 2, 1, 2, 2, 3, 1, 0] + [0] * 9, open
    assert_operator (@arm + things).flat_map(&:faces).map(&:size).max, :<=, 8
  end

  # What is drawn last over a dot against what is nearest there, for dots where
  # the two are more than 4 mm apart.
  def test_what_is_nearer_covers
    things = [["box", [0.2, 0.0, 0.02]], ["cylinder", [0.0, 0.2, 0.02]]].map do |shape, pos|
      [ArmShapes.thing(shape, [0.04] * 3, 3), ArmSolids.thing_place("pos" => pos)]
    end
    other = wrong = seen = 0
    postures.each_with_index do |a, i|
      @s.look(i * 0.7, -0.1 - (i % 5) * 0.25)
      @s.pose(a, 60)
      faces = in_order(@arm.zip(@s.places) + things)
      400.times do
        x = @random.rand(WIDTH)
        y = @random.rand(HEIGHT)
        over = faces.select { |f| inside?(f[:dots], x, y) }
        next if over.empty?
        seen += 1
        near = over.min_by { |f| depth(f, x, y) }
        next if near[:part] == over[-1][:part]
        other += 1
        wrong += 1 if depth(over[-1], x, y) - depth(near, x, y) > 4
      end
    end
    puts "#{other} of #{seen} dots show another part than the nearest, #{wrong} of them one more than 4 mm behind"
    assert_operator other, :<, seen * 0.04
  end

  private

  # A point of a part (mm) in the world, put and turned as the firmware does
  # (components/fmrb_gfx/fmrb_gfx3d.c).
  def world(place, p)
    q = [-p[1], p[2], p[0]]
    sy, sp, sr = place[4, 3].map { |t| Math.sin(t / 512.0 * Math::PI) }
    cy, cp, cr = place[4, 3].map { |t| Math.cos(t / 512.0 * Math::PI) }
    r = [[cy * cr - sy * sp * sr, -cy * sr - sy * sp * cr, sy * cp], [cp * sr, cp * cr, sp],
         [-sy * cr - cy * sp * sr, sy * sr - cy * sp * cr, cy * cp]]
    x, y, z = r.each_with_index.map { |row, i| row.zip(q).sum { |a, b| a * b } + place[1 + i] / 10.0 }
    [z, -x, y]
  end

  # The faces that look here, from the farthest to the nearest: the middle of
  # their points' depths.
  def in_order(parts)
    e = @s.instance_variable_get(:@eye)
    list = []
    parts.each_with_index do |(m, place), part|
      seen = m.points.each_slice(3).map do |p|
        w = world(place, [p[2] / 10.0, p[0] / -10.0, p[1] / 10.0])
        3.times.map { |k| w.zip(e[3 * k, 3]).sum { |a, b| a * b } + e[9 + k] }
      end
      m.faces.each do |f|
        c = f.map { |v| seen[v] }
        n = [0, 0, 0]
        c.each_with_index do |a, i|
          b = c[(i + 1) % c.size]
          3.times { |k| n[k] -= (a[(k + 1) % 3] - b[(k + 1) % 3]) * (a[(k + 2) % 3] + b[(k + 2) % 3]) }
        end
        d = n.zip(c[0]).sum { |a, b| a * b }
        next if d >= 0
        dots = c.map { |x, y, z| [WIDTH / 2 + x * @s.focal / z, HEIGHT / 2 - y * @s.focal / z] }
        list << { part: part, n: n, d: d, dots: dots, z: c.sum { |p| p[2] } / c.size }
      end
    end
    list.each_with_index.sort_by { |f, i| [-f[:z], i] }.map(&:first)
  end

  def depth(f, x, y)
    n = f[:n]
    f[:d] / (n[0] * (x - WIDTH / 2) / @s.focal - n[1] * (y - HEIGHT / 2) / @s.focal + n[2])
  end

  def inside?(c, x, y)
    s = c.each_with_index.map { |a, i| b = c[(i + 1) % c.size]; (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]) }
    s.all? { |v| v > 0 } || s.all? { |v| v < 0 }
  end
end
