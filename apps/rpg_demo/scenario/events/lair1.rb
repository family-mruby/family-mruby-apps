# The dragon's lair, the upper floor.
music :dungeon
outside :field, 30, 4, :down
encounter every: 14, foes: [:lizard, :ember, :venom, :bison, :golem]

chest at: [9, 10], item: "上やくそう"
chest at: [20, 10], gold: 400
