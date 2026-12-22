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
  TRACK = 41
  TRACK_V = 42
  WATER_TOP = 43
  WATER = 44
  FLAG_OFF = 245
  # a character of a stage's file => first square, squares wide, squares high
  STAND = {
    "F" => [45, 1, 2],
    "G" => [47, 2, 3],
    "T" => [53, 8, 7],
    "P" => [109, 5, 11],
    "p" => [164, 6, 9],
    "b" => [218, 3, 2],
    "r" => [224, 2, 1],
    "s" => [226, 1, 1],
    "m" => [227, 1, 1],
    "i" => [228, 2, 2],
    "K" => [232, 2, 2],
    "k" => [236, 2, 2],
    "c" => [240, 1, 1],
    "C" => [241, 2, 2]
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
  BAT = 22
  # the nearer scenery begins this far down the screen
  MID_TOP = 86
  # items.png: 32x32 a picture
  LEDGE = 0
  RUNNING_HOOK = 1
  COIN = 2
  CHERRY = 6
  JEWEL = 11
  GLINT = 15
  HEART = 19
  NO_HEART = 20
  NO_JEWEL = 21
end
