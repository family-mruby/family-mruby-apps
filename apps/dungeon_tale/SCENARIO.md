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
| `ask "..." do \|yes\| ... end` | a yes / no question |
| `choose "...", "A", ["B", "B en"] do \|i\| ... end` | a choice of up to six |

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
| `fight [:warden, 1, 1], run: false do ... end` | a battle; the block runs only if it is won (fleeing ends the event) |
| `go 1, 0, 0, :east` | to floor 1 (0 is the first), cell and facing |
| `warp 0, 1, :east` | elsewhere on this floor (facing optional) |
| `open_side 4, 6, :east` | that side becomes open, for good |
| `spin` / `back` / `town` | face a random way / step back / return to town |

### When things happen

The block runs at once and queues what it says and does; then the queue is
played in order. Anything that waits for the player -- `ask`, `choose`,
`fight`, a talk's `line` -- takes what follows its answer as a block, run
when the answer comes.

So a question like `flag?` is answered as its block starts: after
`set :x`, `flag?(:x)` in the same block still says false. Put what depends
on a deed in the next block, or test the state you already know.

## Scenes

A scene is words and deeds kept under a name, for events that would
otherwise repeat them. `common.rb` holds those of every floor:

```ruby
scene :spring do
  if count(:spring) >= 3
    say "泉は涸れていた。", en: "The spring has run dry."
  else
    ask "澄んだ泉がある。水を飲みますか？" do |yes| ... end
  end
end
```

and a floor's file may have its own (`scene` beside its `event`s), found
first. An event plays one with `play :spring`. A scene takes no
arguments; what differs between places goes in the event around it.

## Memory

A floor's file is compiled the first time the party enters it, and the
compiled code is kept for the rest of the game (the device's `eval` never
gives back what it compiled, so compiling on every visit would use up the
memory). The floor made from it -- map, events -- exists only while the
party is there. So every floor visited costs its compiled size once:
about 11KB for B2's 2.3KB file. Keep floors short; put what several
floors say in a scene of `common.rb` (compiled once at start) rather than
writing it out on each.
