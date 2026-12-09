# Writing a Dungeon Tale scenario

A scenario is the `scenario/` directory: the tables (`scenario.json`,
`monsters.json`, `items.json`), the pictures (`gfx/`), one Ruby file
per floor (`floors/*.rb`, listed in order in `scenario.json`'s `"floors"`),
and the scenes any floor may play (`common.rb`, named by `"common"`).
The engine (`engine/`) never needs to change for a new story.

Check it on the PC before running it:

```
ruby apps/dungeon_tale/tools/check_scenario.rb      # ja
ruby apps/dungeon_tale/tools/check_scenario.rb en
```

It loads every floor, walks every event down every branch, and reports
maps out of shape, letters with no event, unknown monsters / items /
floors, cells off the map, and text too wide for the message box (240px:
20 full-width characters) or a button.

## A floor

```ruby
floor "地下１階", en: "B1F" do
  look :stone                      # scenario/gfx/look_stone.png
  start 0, 0, :south               # where the party arrives from town
  intro "冷たい風が……", en: "A cold wind..."   # said on arriving (optional)
  encounters 10,                   # % a step, then the possible battles:
    [[:rat, 2, 4]],                #   2..4 rats
    [[:cap, 1, 2], [:rat, 1, 2]]   #   two groups

  map <<~MAP
    +-+-+-+
    |u  D |
    + +-+#+
    |  g  |
    +-+-+-+
  MAP

  zone :dark, 3, 3, 3, 2           # cells x, y, w wide, h high
  zone :quiet, 4, 6, 2, 1

  event :u, mark: :up do ... end
end
```

The map is two characters a cell: `+` corners; `-` `|` walls, `D` a door,
`#` an iron gate (blocks, but can be seen through), a space for open; a
letter in a cell places the event of that name. `(0, 0)` is the top left;
directions are `:north` `:east` `:south` `:west`. Cell x is the map's
column 2x+1, cell y its row 2y+1.

Zones give cells a nature:

| zone | |
|---|---|
| `:dark` | the view is black and the cells are not mapped |
| `:quiet` | no spells, in battle or in camp |

The party is told once on stepping in (`"dark"`, `"quiet"` texts).

## Events

```ruby
event :k, once: true do ... end     # runs to its end only once, ever
event :g, bump: :east do ... end    # runs on walking into that side
event :d, mark: :down do ... end    # stairs, drawn in the view and map
event :t, search: true do ... end   # runs on 探す in the cell
event :x, search: :east do ... end  # ... only facing that side
```

An event with `bump:` or `search:` does not run on entering its cell.
探す anywhere else says `"found_nothing"`, and so does a `once:` search
event already done.

The block is plain Ruby. Text is a String with an optional `en:`, or a
Symbol naming a text of `scenario.json` (`:stay`, `:stairs_down`, ...).

| words | |
|---|---|
| `say "..."` | a line in the messages |
| `talk "名前" do ... end` | someone speaks: inside, `line "..."` shows one line and waits for 次へ |
| `if ask "..."` | a yes / no question: true or false |
| `i = choose "...", "A", ["B", "B en"]` | a choice of up to six: the index chosen (0 first) |

| questions (answered at once) | |
|---|---|
| `flag?(:name)` | a flag is set |
| `count(:name)` | a counter (0 until added to) |
| `has?(:item)` | the bag holds the item |
| `gold?(100)` | the party has that much gold |
| `level?(3)` | someone alive is at least that level |

| deeds | |
|---|---|
| `set :name` / `clear :name` | flags, kept in the save (`clear` also zeroes a counter) |
| `add :name` / `add :name, -2` | a counter, kept in the save |
| `recover` | the living get back all HP and MP, and are well |
| `play :spring` | a scene (below), as if written here |
| `give :item` / `take :item` | the bag (ids of `items.json`) |
| `gold 100` / `gold(-50)` | gold, never below none |
| `fight [:warden, 1, 1], run: false` | a battle; what follows runs only if it is won (losing or fleeing ends the event) |
| `go 1, 0, 0, :east` | to floor 1 (0 is the first), cell and facing |
| `warp 0, 1, :east` | elsewhere on this floor (facing optional) |
| `open_side 4, 6, :east` | that side becomes open, for good |
| `spin` / `back` / `town` | face a random way / step back / return to town |

### When things happen

The block runs from the top down, and each line does its work as it is
reached: after `set :x`, `flag?(:x)` is true. Whatever needs the player
-- `ask`, `choose`, `fight`, a talk's `line` -- waits there for them, and
the block goes on with the answer:

```ruby
event :m, once: true do
  say "石像が動き出した！"
  fight [:warden, 1, 1]            # fleeing ends the event here
  say "番人は崩れた。"
  set :warden_down
end
```

When more lines are said than the message box holds (4), it waits for
次へ before showing the rest, so nothing scrolls away unread.

## Scenes

A scene is words and deeds kept under a name, for events that would
otherwise repeat them. `common.rb` holds those of every floor:

```ruby
scene :spring do
  if count(:spring) >= 3
    say "泉は涸れていた。", en: "The spring has run dry."
  else
  elsif ask "澄んだ泉がある。水を飲みますか？"
    ...
  end
end
```

and a floor's file may have its own (`scene` beside its `event`s), found
first. An event plays one with `play :spring`. A scene takes no
arguments; what differs between places goes in the event around it.

## Memory

A floor's file is compiled each time the party enters it, and the floor
made from it -- map, events, code -- exists only while the party is there
(about 11KB for B2's 2.3KB file). `common.rb` is compiled once at start
and kept for the whole game, so keep it short.

The compiler runs on the device's C stack, deeper the more blocks and
`if`s are nested: B2 used about 22KB of the app's 32KB. Keep events
shallow; split a long one into scenes.
