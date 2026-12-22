# Rope and Ruins: where the pictures are in data/gfx. Made by
# tools/bake_gfx.rb; do not edit.

module RrArt
  # squares of tiles.png, 32 a row
  EARTH = 1
  STONE = 17
  PEBBLE = 33
  PEBBLE2 = 34
  FLOOR = 35
  FLOOR2 = 36
  SPIKES = 37
  HOOK = 38
  FLAG_OFF = 239
  # a character of a stage's file => first square, squares wide, squares high
  STAND = {
    "F" => [39, 1, 2],
    "G" => [41, 2, 3],
    "T" => [47, 8, 7],
    "P" => [103, 5, 11],
    "p" => [158, 6, 9],
    "b" => [212, 3, 2],
    "r" => [218, 2, 1],
    "s" => [220, 1, 1],
    "m" => [221, 1, 1],
    "i" => [222, 2, 2],
    "K" => [226, 2, 2],
    "k" => [230, 2, 2],
    "c" => [234, 1, 1],
    "C" => [235, 2, 2]
  }
  # hero.png: 34x32 a picture, facing right, below facing left
  HERO_W = 34
  HERO_H = 32
  IDLE = 0
  RUN = 4
  UP = 10
  DOWN = 11
  SWING = 12
  WHIP = 13
  HURT = 14
  GLAD = 15
end
