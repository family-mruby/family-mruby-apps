# Host test of the 3D picture's angles between two readings (ArmGlide in
# picture.rb): it keeps up with the arm and rests when the arm does, whichever
# comes more often, readings or pictures.
#
#   ruby apps/arm_pilot/doc/tools/test_glide.rb
require "minitest/autorun"

eval File.read(File.expand_path("../../picture.rb", __dir__))[/^class ArmGlide.*?^end/m]

class TestArmGlide < Minitest::Test
  RATE = 0.03 # deg/ms, until 1000 ms

  def arm(ms) = [ms, 1000].min * RATE

  # [ms, shown angle] of each picture
  def pictures(readings, every)
    g = ArmGlide.new
    out = []
    (0..2000).each do |ms|
      g.take([arm(ms)], ms, ms < 1000) if ms % readings == 0
      out << [ms, g.now[0]] if ms % every == 7 && (g.go(ms) || true)
    end
    out
  end

  def test_keeps_up_and_rests
    [[100, 90], [50, 90], [20, 90], [20, 180], [20, 40]].each do |readings, every|
      all = pictures(readings, every)
      all.each { |ms, v| assert_operator (arm(ms) - v) / RATE, :<=, readings + 45, "#{readings}/#{every} at #{ms}" }
      late = all.select { |ms, _| ms > 1000 + readings * 2 + every }
      late.each { |_, v| assert_in_delta 30.0, v, 1e-9, "#{readings}/#{every}" }
    end
  end

  def test_go_tells_when_there_is_something_new
    g = ArmGlide.new
    refute g.go(0)
    g.take([1.0], 10)
    assert g.go(10)
    refute g.go(20)
    g.take([1.0], 30) # the same again
    refute g.go(40)
    g.take([2.0], 60)
    g.take([2.0], 200) # it got there between two pictures
    assert g.go(210)
    assert_equal [2.0], g.now
    refute g.go(220)
  end
end
