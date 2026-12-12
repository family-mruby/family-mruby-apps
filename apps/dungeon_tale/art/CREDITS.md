# Art credits

Every texture here is **CC0** (public domain dedication). Nothing else may be
added to this folder: dungeon_tale takes CC0 textures only.

## Source

Everything here is from "Dungeon Crawl 32x32 tiles" (Dungeon Crawl Stone Soup), maintainer
Chris Hamons, submitted by MedicineStorm, licence CC0:
https://opengameart.org/content/dungeon-crawl-32x32-tiles
(package `crawl-tiles Oct-5-2010.zip`; its `utility/FilteredList.txt`
lists the many artists). The page says no attribution is required; this
note is a courtesy.

## stone/

| file | original |
|---|---|
| wall.png | dc-dngn/wall/brick_gray0.png |
| floor.png | dc-dngn/floor/rect_gray0.png |
| ceiling.png | dc-dngn/floor/grey_dirt0.png |
| door.png | dc-dngn/dngn_closed_door.png |
| gate.png | dc-dngn/vaults/grate.png |

`scenario/gfx/look_stone.png` is made from these by
`tools/bake_look.rb stone`.

## monsters/

Renamed to the monster ids of `scenario/monsters.json`; the names in the game
are our own.

| file | original |
|---|---|
| rat.png | dc-mon/animals/grey_rat.png |
| bat.png | dc-mon/animals/giant_bat.png |
| cap.png | dc-mon/fungi_plants/wandering_mushroom.png |
| goblin.png | dc-mon/goblin.png |
| bones.png | dc-mon/undead/skeletal_warrior.png |
| kobold.png | dc-mon/kobold.png |
| ooze.png | dc-mon/jelly.png |
| centipede.png | dc-mon/animals/giant_centipede.png |
| eater.png | dc-mon/undead/ghoul.png |
| shade.png | dc-mon/undead/wraith.png |
| warden.png | dc-mon/nonliving/gargoyle.png |

`scenario/gfx/monsters.png` is made from these by `tools/bake_monsters.rb`.

## town/

| file | original |
|---|---|
| grass.png | dc-dngn/floor/grass/grass0.png |
| flowers.png | dc-dngn/floor/grass/grass_flowers_yellow1.png |
| path.png | dc-dngn/floor/pebble_brown0.png |
| wall.png | dc-dngn/wall/brick_brown0.png |
| marble.png | dc-dngn/floor/marble_floor1.png |
| fountain.png | dc-dngn/dngn_blue_fountain.png |
| arch.png | dc-dngn/gateways/dngn_stone_arch.png |
| altar.png | dc-dngn/altars/dngn_altar_shining_one.png |
| stairs.png | dc-dngn/gateways/stone_stairs_down.png |

`scenario/gfx/town.png` is laid out by `town.json` and made by `tools/bake_town.rb`.
