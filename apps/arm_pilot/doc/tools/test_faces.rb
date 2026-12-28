# Host test of the faces worked out by the app itself (faces.rb,
# face_data.rb): the triangles, their order and their colors against those of
# the firmware's fill_meshes, whose C is compiled here. No screen.
#
#   ruby apps/arm_pilot/doc/tools/test_faces.rb [DIR]
#
# DIR: where fmruby-core is (default: ../fmruby-core beside this repository);
# without it, or without gcc, there is nothing to compare with.
require "minitest/autorun"
require "open3"
require "tmpdir"

APP = File.expand_path("../..", __dir__)
CORE = ARGV.shift || File.expand_path("../../../../../fmruby-core", __dir__)
%w[solids shapes face_data faces shown triangles].each { |f| load "#{APP}/#{f}.rb" }

module Machine
  def self.board_millis = (@ms = (@ms || 0) + 1)
end

class TestFaces < Minitest::Test
  Cam = Struct.new(:x, :y, :z, :yaw, :pitch, :roll, :focal, :cx, :cy)
  RANGES = [167, 119, 149, 144, 155, 179].freeze
  READY = [17.97, -15.19, -82.25, 7.44, 0.0, 17.97].freeze
  LIGHT = [-50, 80, -45, 40, 4].freeze
  SIZES = [[97, 100], [393, 289]].freeze

  # Takes what fill_triangles is given.
  class Paper
    attr_reader :list

    def initialize = @list = []

    def fill_triangles(xy, colors)
      raise "not one command" unless xy.size == 60 && colors.size == 10
      colors.each_with_index { |c, i| @list << [*xy[6 * i, 6], c] }
    end
  end

  MAIN = <<~C
    #include <stdio.h>
    #include <stdlib.h>
    #include "fmrb_gen/fmrb_boundary.h"
    #include "fmrb_gfx3d.h"
    static int32_t w, h;
    int32_t fmrb_bnd_gfx_draw_lines_max(void) { return 4096; }
    int32_t fmrb_bnd_gfx_area_width(int32_t g) { return w; }
    int32_t fmrb_bnd_gfx_area_height(int32_t g) { return h; }
    int32_t fmrb_bnd_gfx_draw_lines_raw(int32_t g, const uint8_t *a, int32_t n, const uint8_t *c, int32_t m) { return 0; }
    int32_t fmrb_bnd_gfx_fill_triangles_raw(int32_t g, const uint8_t *a, int32_t n, const uint8_t *c, int32_t m)
    {
        for (int i = 0; i < n / 12; i++) {
            for (int j = 0; j < 6; j++) printf("%d ", (int16_t)(a[12 * i + 2 * j] | a[12 * i + 2 * j + 1] << 8));
            printf("%d\\n", c[m == 1 ? 0 : i]);
        }
        return n / 12;
    }
    static int32_t in(void) { int v; if (scanf("%d", &v) != 1) exit(2); return v; }
    static uint8_t *bytes(int32_t n, int size)
    {
        uint8_t *b = malloc(n * size + 1);
        for (int i = 0; i < n; i++) { const int32_t v = in(); for (int j = 0; j < size; j++) b[size * i + j] = (uint8_t)(v >> (8 * j)); }
        return b;
    }
    int main(void)
    {
        const int32_t n = in();
        fmrb_g3d_shape_t *s = calloc(n, sizeof(*s));
        int32_t faces = 0;
        for (int i = 0; i < n; i++) {
            const int32_t np = in();
            s[i].points = bytes(np, 4);
            s[i].points_len = 4 * np;
            const int32_t nf = in();
            s[i].faces = bytes(nf, 2);
            s[i].faces_len = 2 * nf;
            s[i].fcolors = bytes(1, 1);
            s[i].fcolors_len = 1;
            uint8_t *cull = malloc(65536);
            s[i].cull = cull;
            s[i].cull_len = fmrb_g3d_cull_build(s[i].points, np / 3, NULL, 0, s[i].faces, s[i].faces_len, cull, 65536);
            faces += fmrb_g3d_cull_faces(cull, s[i].cull_len);
        }
        fmrb_g3d_face_ref_t *refs = malloc(faces * sizeof(*refs));
        for (int k = in(); k > 0; k--) {
            w = in();
            h = in();
            uint8_t *cam = bytes(15, 4), *light = bytes(5, 4);
            for (int i = 0; i < n; i++) for (int j = 0; j < 8; j++) s[i].pose[j] = in();
            if (fmrb_gfx3d_fill_shapes(0, cam, 60, s, n, light, 20, refs, faces) < 0) return 3;
            printf("end\\n");
        }
        return 0;
    }
  C

  def test_as_the_firmware_does_it
    skip "no fmruby-core at #{CORE}" unless File.exist?("#{CORE}/components/fmrb_gfx/fmrb_gfx3d.c")
    ArmShapes.kind = ArmShape
    arm = ArmShapes.arm(0xFF, 0x49)
    solids = ArmSolids.new
    data = ArmFaceData.new(arm)
    told = [["box", [0.025] * 3, [0.2, 0.0, 0.0125]], ["cylinder", [0.06, 0.06, 0.09], [0.1, 0.2, 0.045]],
            ["sphere", [0.04] * 3, [0.15, -0.1, 0.02]]]
    things = told.zip([0xEC, 0x59, 0xEF]).map { |(shape, size, _), color| ArmShapes.thing(shape, size, color) }
    places = solids.places + told.map { |_, _, pos| ArmSolids.thing_place("pos" => pos, "quat" => [0.96, 0.0, 0.0, 0.28]) }
    data.put_things(things)
    faces = ArmFaces.new(data, 7)

    text = [arm.size + things.size]
    (arm + things).each do |s|
      list = s.faces.flat_map { |f| [f.size, *f] }
      text << s.points.size << s.points << list.size << list << s.color
    end
    random = Random.new(1)
    shots = SIZES.flat_map { |size| ([READY] + Array.new(39) { RANGES.map { |r| random.rand(-r.to_f..r.to_f) } }).map { |a| [size, a] } }
    text << shots.size
    mine = shots.each_with_index.map do |((w, h), angles), i|
      cam = camera(solids, w, h, i * 0.37, -0.1 - (i % 10) * 0.15)
      yaw = i * 0.37
      light = [(-50 * Math.cos(yaw) - 45 * Math.sin(yaw)).round, 80, (-45 * Math.cos(yaw) + 50 * Math.sin(yaw)).round, 40, 4]
      solids.pose(angles, i % 101)
      text << w << h << cam.to_a << [100, 0, 0, 0, 0, 8] << light << places.map { |p| [*p[1, 6], 256, -1] }
      data.look(cam, w, h, light)
      data.put_places(places)
      faces.start
      paper = Paper.new
      steps = 1
      steps += 1 until faces.step(paper, i.even? ? nil : 0)
      assert_operator steps, i.even? ? :== : :>, i.even? ? 1 : 20
      # but for what fills up the last batch
      extra = paper.list.size - faces.sent
      assert_operator extra, :<, 10
      assert_equal [paper.list[-1]], paper.list.last(extra + 1).uniq
      paper.list.first(faces.sent)
    end
    want = firmware(text.flatten.join(" "))
    assert_equal shots.size, want.size
    different = mine.zip(want).count { |a, b| a != b }
    puts "#{mine.sum(&:size)} triangles in #{shots.size} pictures (#{mine.map(&:size).minmax.join(' to ')}), #{different} pictures differ"
    mine.zip(want).each_with_index { |(a, b), i| assert_equal b, a, "picture #{i}" }
  end

  # The one that is machine code gives nil; as it stands it is Ruby.
  def test_tells_what_it_is = assert_equal(false, ArmFaces.new(ArmFaceData.new([]), 1).machine?)

  private

  # As ArmPicture#turn sets it.
  def camera(solids, w, h, yaw, pitch)
    solids.view(w, h)
    solids.look(yaw, pitch)
    m = ArmSolids::MIDDLE
    e = ArmSolids::EYE * 10
    cp = Math.cos(pitch)
    Cam.new((-10 * m[1] - e * Math.sin(yaw) * cp).round, (10 * m[2] - e * Math.sin(pitch)).round,
            (10 * m[0] - e * Math.cos(yaw) * cp).round, (yaw * ArmSolids::TURN).round, (pitch * ArmSolids::TURN).round, 0,
            solids.focal.round, w / 2, h / 2)
  end

  def firmware(input)
    Dir.mktmpdir do |dir|
      File.write("#{dir}/main.c", MAIN)
      ok = system("gcc", "-std=gnu11", "-O1", "-I#{CORE}/test/gfx3d/stub", "-I#{CORE}/components/fmrb_gfx",
                  "-I#{CORE}/components/fmrb_common/include", "-o", "#{dir}/fill", "#{dir}/main.c",
                  "#{CORE}/components/fmrb_gfx/fmrb_gfx3d.c", "#{CORE}/main/app/fmrb_boundary_gfx3d.c")
      assert ok, "gcc"
      out, status = Open3.capture2("#{dir}/fill", stdin_data: input)
      assert status.success?, status.to_s
      out.split("end\n").map { |shot| shot.lines.map { |l| l.split.map(&:to_i) } }
    end
  end
end
