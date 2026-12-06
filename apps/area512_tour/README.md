# AREA512 tour

A walk through the AREA512 Ruby API, one scene per part: Display, Sprite,
BandedSprite, the keys (STDIN.getch), RNG and Machine, SD, Widget,
WidgetList and WidgetTextView, a Sprite as a box of pixels, Dot (.a5d
images and the dot editor), QuaternarySprite, File and Dir, IO's class
methods and the rest of Display, Sandbox, and Area512.run_next. It is written with the AREA512 API only, so
the same files run on AREA512 itself (M5Stack Cardputer) and on Family
mruby's area512_runner, and the two screens can be compared.

## Controls

- `n` / `RIGHT`: next scene, `p` / `LEFT`: previous scene, `q`: quit
- DISPLAY: `f` fills the screen
- KEYS: any key shows the bytes getch returns (arrows are ESC [ A..D)
- RNG+MACHINE: `r` draws new random values
- TEXT: `m` moves the marquee
- INDICATORS, CHARTS: `h` / `l` change the value
- CONTROLS: `j` / `k` move the focus, `space` changes the focused part
- WIDGETLIST: `j` / `k` move, `m` marks, `x` clears
- WIDGETTEXTVIEW: `j` / `k` scroll
- MODALS: `space` opens the menu of modals
- DOT: `h` / `l` move the second heart (overlap? changes), `e` opens the dot
  editor (`Dot.edit`) on `/tour/edit.a5d`; save there with `s`, leave with
  `q`, and the saved image is loaded and shown
- IO + DISPLAY: `c` clears the screen (`IO.clear_screen`), `s` calls
  `Display.full_screen`
- RUN NEXT: `r` asks `Area512.run_next("/tour/next.rb")` (a one-screen
  script the tour writes), `c` cancels it; it runs when the tour quits

The SD scene writes `/tour/note.txt` on the card
(`/home/area512/tour/note.txt` on Family mruby). The DOT scene writes
`/tour/heart.a5d`, a 16x16 heart the tour makes from the text in
`scenes_picture.rb`, and the dot editor saves `/tour/edit.a5d`. FILE + DIR
works in `/tour/files/`, SANDBOX writes `/tour/sb/`, RUN NEXT writes
`/tour/next.rb`.
