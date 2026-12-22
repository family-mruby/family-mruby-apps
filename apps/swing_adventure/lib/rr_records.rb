# Swing Adventure: what is kept from one day to the next, in the app's
# settings file: how far they came, the jewels found, and each stage's best.
#
# reached: stages one may begin at. By stage (n from 1): jewels_n a bit for
# each found, time_n seconds, coins_n of all_n, best ever.

class RrRecords
  attr_reader :reached

  # app: for its settings; stages: how many there are
  def initialize(app, stages)
    @app = app
    @n = stages
    s = app.app_settings
    @reached = s["reached"].to_i.clamp(1, stages)
    @jewels = Array.new(stages) { |i| s["jewels_#{i + 1}"].to_i }
    @time = Array.new(stages) { |i| s["time_#{i + 1}"].to_i }        # 0: never got through
    @coins = Array.new(stages) { |i| s["coins_#{i + 1}"].to_i }
    @all = Array.new(stages) { |i| s["all_#{i + 1}"].to_i }
  end

  def jewels(i) = @jewels[i]
  def time(i) = @time[i]
  def coins(i) = @coins[i]
  def all_coins(i) = @all[i]

  # How many of a stage's three are found.
  def found(i)
    b = @jewels[i]
    (b & 1) + (b >> 1 & 1) + (b >> 2 & 1)
  end

  # Stage i was got through. The time before, 0 when there was none.
  def cleared(i, time, coins, all, jewels)
    was = @time[i]
    @time[i] = time if was == 0 || time < was
    @coins[i] = coins if coins > @coins[i]
    @all[i] = all
    @jewels[i] |= jewels
    @reached = i + 2 if @reached < i + 2 && i + 2 <= @n
    k = i + 1
    ok = @app.save_app_settings({ "reached" => @reached, "time_#{k}" => @time[i], "coins_#{k}" => @coins[i], "all_#{k}" => @all[i], "jewels_#{k}" => @jewels[i] })
    puts "swing_adventure: the record was not saved" unless ok
    was
  end
end
