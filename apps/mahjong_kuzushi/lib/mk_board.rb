# Mahjong Kuzushi: the pile of tiles and its rules. No drawing here, so it can
# be tried on the PC.
#
# A tile is a number from 0, in the order they are drawn: level by level from
# the bottom, row by row, left to right. Its place counts in half tiles. A
# tile can be taken when nothing lies on it and its left or its right side is
# free; how many tiles hinder it in each way is kept up to date as tiles go.

class MkBoard
  # kinds: 0-8 characters, 10-18 dots, 20-28 bamboos, 30-36 winds and dragons
  # (their cells in the tile sheets), 40-43 flowers, 44-47 seasons
  FLOWER = 40
  SEASON = 44
  PLAIN = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16, 17, 18,
           20, 21, 22, 23, 24, 25, 26, 27, 28, 30, 31, 32, 33, 34, 35, 36]
  TRIES = 200

  # size: tiles in the full pile; rest: those still there; xs, ys, zs: places;
  # kinds: what they show
  attr_reader :size, :rest, :xs, :ys, :zs, :kinds, :width, :height

  def initialize(text)
    spots = []
    text.split("\n").each do |l|
      next if l.start_with?(";") || l.strip.empty?
      z, y, x, last = l.split(" ").map { |t| t.to_i }
      while x <= last
        spots << [z, y, x]
        x += 2
      end
    end
    @size = spots.size
    raise "#{@size} tiles: an even number up to 144 is needed" if @size.odd? || @size > 144
    @zs = spots.map { |s| s[0] }
    @ys = spots.map { |s| s[1] }
    @xs = spots.map { |s| s[2] }
    @width = @xs.max + 2
    @height = @ys.max + 2
    @kinds = Array.new(@size, 0)
    @on = Array.new(@size, true)
    @over = Array.new(@size, 0)        # how many lie on it, to its left, right
    @left = Array.new(@size, 0)
    @right = Array.new(@size, 0)
    join
    @log = []
    @rest = @size
  end

  def there?(i) = @on[i]

  # Is its face in sight (nothing on it)?
  def open?(i) = @on[i] && @over[i] == 0

  def free?(i) = @on[i] && @over[i] == 0 && (@left[i] == 0 || @right[i] == 0)

  def match?(a, b) = group(@kinds[a]) == group(@kinds[b])

  # Flowers go with any flower, seasons with any season.
  def group(kind)
    return kind if kind < FLOWER
    kind < SEASON ? FLOWER : SEASON
  end

  # A new pile: all tiles back, dealt so that it can be solved.
  def deal
    i = 0
    while i < @size
      put(i) unless @on[i]
      i += 1
    end
    @log.clear
    lay(new_pairs(@size / 2)) or raise "no pile could be dealt"
  end

  # Takes two tiles. False when the rules do not let them go.
  def take(a, b)
    return false if a == b || !free?(a) || !free?(b) || !match?(a, b)
    remove(a)
    remove(b)
    @log << [a, b]
    true
  end

  # The last thing done is undone: the two tiles that come back, or [] after a
  # shuffle, nil when there is nothing.
  def undo
    was = @log.pop
    return nil unless was
    if was.size == @size
      @kinds = was
      return []
    end
    put(was[1])
    put(was[0])
    was
  end

  def undo? = !@log.empty?

  # The tiles that are left change places among themselves, so that what is
  # left can be solved. False when no such order was found.
  def shuffle
    was = @kinds.dup
    byg = {}
    i = 0
    while i < @size
      (byg[group(@kinds[i])] ||= []) << @kinds[i] if @on[i]
      i += 1
    end
    pairs = []
    byg.each_value { |l| pairs << l.pop << l.pop while l.size > 1 }
    unless lay(pairs)
      @kinds = was
      return false
    end
    @log << was
    true
  end

  # Every two tiles that can go now, [a, b, a, b, ...].
  def moves
    list = []
    a = 0
    while a < @size
      if free?(a)
        b = a + 1
        while b < @size
          list << a << b if free?(b) && match?(a, b)
          b += 1
        end
      end
      a += 1
    end
    list
  end

  def stuck? = @rest > 0 && moves.empty?

  # The uppermost tile with its face at a place; the block says whether a
  # tile's face covers it.
  def top
    i = @size - 1
    while i >= 0
      return i if @on[i] && yield(i)
      i -= 1
    end
    nil
  end

  private

  # Which tiles hinder which, once: for each tile those it lies on, and its
  # neighbours on both sides.
  def join
    @under = Array.new(@size) { [] }
    @at_left = Array.new(@size) { [] }
    @at_right = Array.new(@size) { [] }
    a = 0
    while a < @size
      b = 0
      while b < @size
        dx = @xs[b] - @xs[a]
        if (@ys[b] - @ys[a]).abs < 2
          @under[a] << b if @zs[b] == @zs[a] - 1 && dx.abs < 2
          if @zs[b] == @zs[a]
            @at_left[a] << b if dx == -2
            @at_right[a] << b if dx == 2
          end
        end
        b += 1
      end
      a += 1
    end
    i = 0
    while i < @size
      count(i, 1)
      i += 1
    end
  end

  # Tile i is there (by 1) or gone (by -1), for those it hinders.
  def count(i, by)
    @under[i].each { |b| @over[b] += by }
    @at_left[i].each { |b| @right[b] += by }
    @at_right[i].each { |b| @left[b] += by }
  end

  def remove(i)
    @on[i] = false
    @rest -= 1
    count(i, -1)
  end

  def put(i)
    @on[i] = true
    @rest += 1
    count(i, 1)
  end

  # n pairs of kinds, flat: four of each plain kind, the flowers, the seasons;
  # of a smaller pile as many as it takes.
  def new_pairs(n)
    all = []
    PLAIN.each { |k| all << [k, k] << [k, k] }
    all << [40, 41] << [42, 43] << [44, 45] << [46, 47]
    mix(all)
    all.first(n).flatten
  end

  def mix(list)
    i = list.size - 1
    while i > 0
      j = rand(i + 1)
      list[i], list[j] = list[j], list[i]
      i -= 1
    end
  end

  # Gives the pairs to the tiles that are there: takes two free tiles at
  # random, again and again until none is left, and each two taken together
  # get a pair. So that way at least leads to the end. False when it came to
  # nothing TRIES times.
  def lay(pairs)
    two = []
    i = 0
    while i < pairs.size
      two << [pairs[i], pairs[i + 1]]
      i += 2
    end
    TRIES.times do
      mix(two)
      gone = []
      two.each do |p|
        f = []
        i = 0
        while i < @size
          f << i if free?(i)
          i += 1
        end
        break if f.size < 2
        a = f.delete_at(rand(f.size))
        b = f[rand(f.size)]
        @kinds[a] = p[0]
        @kinds[b] = p[1]
        remove(a)
        remove(b)
        gone << a << b
      end
      done = gone.size == pairs.size
      gone.each { |t| put(t) }
      return true if done
    end
    false
  end
end
