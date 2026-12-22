# Swing Adventure: where the pictures are in data/gfx. Made by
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
  CLOUD = 45
  CLOUD2 = 46
  CLOUD_THIN = 47
  GATE = 48
  FLAG_OFF = 249
  # a character of a stage's file => first square, squares wide, squares high
  STAND = {
    "F" => [49, 1, 2],
    "G" => [51, 2, 3],
    "T" => [57, 8, 7],
    "P" => [113, 5, 11],
    "p" => [168, 6, 9],
    "b" => [222, 3, 2],
    "r" => [228, 2, 1],
    "s" => [230, 1, 1],
    "m" => [231, 1, 1],
    "i" => [232, 2, 2],
    "K" => [236, 2, 2],
    "k" => [240, 2, 2],
    "c" => [244, 1, 1],
    "C" => [245, 2, 2]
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
  WISP = 22
  WISP_UP = 23
  WAVE = 24
  ROCK = 26
  ORB = 27
  # boss.png: bodies, then arms; facing right, below facing left
  BODY_W = 72
  ARM_W = 56
  BOSS_H = 96
  ARM_H = 124
end
