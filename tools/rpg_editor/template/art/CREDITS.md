# Art credits

Every picture in this directory is under **CC0 1.0** (public domain dedication). They came with the
new-game template of the RPG editor (copied from apps/rpg_demo/art/). The game ships baked copies of
them (screen colours, cut into sheets) in `scenario/gfx/`; the engine's tools
(`apps/rd_engine/tools/make_maps.rb`, `bake_gfx.rb`) make those from the files here.

| Directory | Asset | Author | Source | License |
|---|---|---|---|---|
| `world/` | 16x16 Puny World Tileset (`punyworld-overworld-tileset.png`) | Shade | https://opengameart.org/content/16x16-puny-world-tileset | CC0 |
| `characters/` | Puny Characters (the sheets from `puny-characters.zip`) | Shade | https://opengameart.org/content/puny-characters | CC0 |
| `monsters/` | 50+ Monsters Pack 2D, front views (`mNN.png` = "Monster #NN Front Normal Color Palette") | isaiah658 | https://opengameart.org/node/167826 | CC0 (see `monsters/Credits.txt`) |

Notes:

- The Puny zips carry no LICENSE file. The OpenGameArt pages say CC0; the author's itch.io
  page shows CC BY 4.0 in its metadata. We go by the OpenGameArt release (CC0) and credit
  Shade anyway, which satisfies either.
- The game's credits screen (scenario/game.json "credits") names Shade and isaiah658.
