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
  CRUMBLE = 37
  CRACKED = 38
  SPIKES = 39
  HOOK = 40
  FLAG_OFF = 241
  # a character of a stage's file => first square, squares wide, squares high
  STAND = {
    "F" => [41, 1, 2],
    "G" => [43, 2, 3],
    "T" => [49, 8, 7],
    "P" => [105, 5, 11],
    "p" => [160, 6, 9],
    "b" => [214, 3, 2],
    "r" => [220, 2, 1],
    "s" => [222, 1, 1],
    "m" => [223, 1, 1],
    "i" => [224, 2, 2],
    "K" => [228, 2, 2],
    "k" => [232, 2, 2],
    "c" => [236, 1, 1],
    "C" => [237, 2, 2]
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
  # things.png: 40x42 a picture, facing left, below facing right
  THING_W = 40
  THING_H = 42
  FROG = 0
  FROG_HOP = 4
  RUNNER = 6
  EAGLE = 12
  PUFF = 16
  # the nearer scenery begins this far down the screen
  MID_TOP = 86
  # items.png: 32x32 a picture
  COIN = 0
  CHERRY = 4
  JEWEL = 9
  GLINT = 13
  HEART = 17
  NO_HEART = 18
  NO_JEWEL = 19
end
