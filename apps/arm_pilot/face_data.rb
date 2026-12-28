# What faces.rb works on: the shapes of shapes.rb as rows of numbers, and the
# rows it writes. Made when a way to work the faces out is chosen that needs it;
# the firmware's own keeps its shapes itself (FmrbGfx::Mesh).

# A shape as shapes.rb makes it, in place of FmrbGfx::Mesh.
class ArmShape
  attr_reader :points, :color, :faces, :planes

  def initialize(points, lines, color, faces:)
    @points = points.map { |v| v.round }
    @color = color
    @faces = faces
    @planes = []
    faces.each { |f| plane(f) }
  end

  # Four numbers a face: the direction it looks in, 16384 long, and how far
  # out it is that way. Whole numbers cut toward 0, as the firmware does it
  # (fmrb_g3d_face_plane), so that the same faces show and as bright.
  def plane(face)
    p = @points
    o = 3 * face[0]
    ox = p[o]
    oy = p[o + 1]
    oz = p[o + 2]
    x = y = z = 0
    a = 3 * face[-1]
    i = 0
    while i < face.size
      b = 3 * face[i]
      ax = p[a] - ox
      ay = p[a + 1] - oy
      az = p[a + 2] - oz
      bx = p[b] - ox
      by = p[b + 1] - oy
      bz = p[b + 2] - oz
      x += (ay - by) * (az + bz)
      y += (az - bz) * (ax + bx)
      z += (ax - bx) * (ay + by)
      a = b
      i += 1
    end
    l = Math.sqrt(x * x + y * y + z * z).to_i
    if l == 0
      @planes << 0 << 0 << 0 << -1 # no front: always seen
      return
    end
    x = (x * -16384.0 / l).to_i
    y = (y * -16384.0 / l).to_i
    z = (z * -16384.0 / l).to_i
    @planes << x << y << z << x * ox + y * oy + z * oz
  end
end

class ArmFaceData
  # The class of faces.rb, shown.rb and triangles.rb, made anew from the same files: with way :aot its marked
  # methods are machine code, where the firmware makes that (when a file is
  # required), and with :ruby they are Ruby (it leaves a loaded one alone).
  def self.read_faces(dir, way)
    Object.__send__(:remove_const, :ArmFaces) if Object.const_defined?(:ArmFaces)
    ["faces", "shown", "triangles"].each do |name|
      path = "#{dir}/#{name}.rb"
      GC.start # room for the compiler
      if way == :aot
        $LOADED_FEATURES.delete(path)
        require path
      else
        load path
      end
    end
    ArmFaces
  end

  attr_reader :arrays, :parts

  # arm, things: ArmShapes. Only their rows are kept: the shapes themselves would
  # be as large again.
  def initialize(arm, things = [])
    @sine = Array.new(257) { |i| (16384 * Math.sin(i * Math::PI / 512)).round } + []
    @eye = zeros(11)
    @light = zeros(6)
    @rows = [[], [], [], [], [0], [0], [0]]
    add(arm)
    GC.start # the longer rows it began with
    @arm = @rows.map { |r| r.size }
    put_things(things)
  end

  # A number takes 16 bytes. A row made by * or + has just its size; << and
  # Array.new leave it up to twice that.
  def zeros(n) = [0] * n

  # The rows for the arm and the things on the desk (ArmShapes).
  def put_things(things)
    @arrays = nil
    @rows.each_with_index { |r, i| r.pop while r.size > @arm[i] }
    add(things)
    points, planes, corners, tone, first_corner, first_point, first_face = @rows
    @parts = tone.size
    @places = zeros(6 * @parts)
    @arrays = {
      "@sine" => @sine, "@eye" => @eye, "@light" => @light, "@places" => @places,
      "@r" => zeros(18), "@view" => zeros(18),
      "@first_point" => first_point, "@first_face" => first_face, "@first_corner" => first_corner,
      "@tone" => tone, "@points" => points, "@planes" => planes, "@corners" => corners
    }
    work_rows(true)
  end

  # The rows the work is done in, 30 KB: made, or let go while the next way is
  # read, when there is little room.
  def work_rows(there)
    n = @rows[0].size / 3
    f = @rows[4].size - 1
    ["@x", "@y", "@z"].each { |k| @arrays[k] = there ? zeros(n) : nil }
    ["@depth", "@color", "@order"].each { |k| @arrays[k] = there ? zeros(f) : nil }
  end

  # Puts shapes at the end of the rows: the points, the planes, the faces' corners
  # (numbers of points), the colors, and where each face's corners and each
  # shape's points and faces end.
  def add(shapes)
    return if shapes.empty?
    points, planes, corners, tone, first_corner, first_point, first_face = @rows
    shapes.each do |s|
      k = points.size / 3
      points.concat(s.points)
      planes.concat(s.planes)
      s.faces.each do |f|
        i = 0
        while i < f.size
          corners << f[i] + k
          i += 1
        end
        first_corner << corners.size
      end
      tone << s.color
      first_point << points.size / 3
      first_face << first_corner.size - 1
    end
    @rows = @rows.map { |r| r + [] }
  end

  # The camera, and the light as fill_meshes takes it.
  def look(cam, w, h, light)
    e = @eye
    e[0] = cam.x
    e[1] = cam.y
    e[2] = cam.z
    e[3] = cam.yaw
    e[4] = cam.pitch
    e[5] = cam.roll
    e[6] = cam.focal
    e[7] = cam.cx
    e[8] = cam.cy
    e[9] = w
    e[10] = h
    l = @light
    x = l[0] = light[0] * 256
    y = l[1] = light[1] * 256
    z = l[2] = light[2] * 256
    l[3] = Math.sqrt(x * x + y * y + z * z).to_i
    l[4] = light[3]
    l[5] = light[4]
  end

  # Where the parts are: as fill_meshes takes them.
  def put_places(list)
    i = 0
    k = 0
    while i < @parts
      p = list[i]
      j = 1
      while j < 7
        @places[k] = p[j]
        k += 1
        j += 1
      end
      i += 1
    end
  end
end
