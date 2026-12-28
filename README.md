# RailCannon

A one-room vertical slice: a heavy astronaut in an armoured suit, three waves
of robots, and one rail cannon that fires one shot for each press of the
trigger.

Built in Godot 4.5 for the web. Played in a phone browser, in landscape, with
a Backbone controller. A keyboard and mouse work on a desktop.

Keep this repository private. `addons/ps1_kit` carries Mixamo animation
clips, which Mixamo's terms allow inside a game but not shared on their own.

## Playing

| Control | Does |
| --- | --- |
| Left stick | Move. Walking free she turns like a tank; with the cannon ready she strafes. |
| Right stick | Look |
| L2 | Hold to ready the cannon over her shoulder |
| R2 | Press to fire one shot. Holding it never fires a second. |
| X (Square) | Reload |
| R1 | Precision, while the cannon is ready |
| R3 | Swap shoulder. The point under the reticle stays put. |
| L3 | Sprint. Lowers the cannon. |
| Menu | Pause, tuning, options |

Desktop: WASD, mouse, right button to ready, left button to fire, R to reload,
F or the middle button for precision, Q to swap shoulders, Shift to sprint,
Esc to pause.

The cannon holds 4 rounds with 12 spare, and takes 0.85 s to seat the next
round. A press up to 80 ms early is kept; one earlier than that is dropped.
The shot goes from the muzzle to the point under the reticle. If the barrel
is through a wall, or cover stands between the muzzle and that point, the
reticle shows a barred cross, and a press fires nothing and spends nothing.

Two kinds of robot. A scout is disabled by one shot to the body, and the shot
carries on through it into one more. A shield carrier holds a shield across
its front: a shot on the shield stops there, staggers the carrier for 1.1 s
and breaks off its attack, and the third breaks the shield. The joint that
holds the shield shows beside its edge, and one shot there drops it. The
carrier fires a bolt after a 1.4 s wind-up; keep moving and it misses.

Options: aim assistance (manual, assisted, body lock), aim as hold or toggle,
reload when empty, reduced camera kick and shake, inverted look, and a debug
overlay that draws what the firing rules are deciding.

## Layout

- `src/sim/` The rules and nothing else: cannon, camera, movement, robots,
  waves. No nodes, so tests and the test bot run it without a window.
- `src/view/` Draws what the rules say. The room and the robots are built in
  code; she and the cannon are converted sculpts (see `tools/models`).
- `tools/models/` Turns the two source sculpts into game meshes: reduces
  them, bakes one texture each, and works out her skin weights for the kit's
  skeleton. The sculpts themselves are not in the repository.
- `src/audio/` Plays the sounds in `assets/sfx`.
- `src/ui/` HUD, title, pause menu, tuning page, room-clear card.
- `src/input/` The controller, the setup screen for an unknown one, and the
  keyboard and mouse.
- `src/tuning.gd` Every number that affects feel, in one place. Ten of them
  are sliders on the pause menu's tuning page (field of view, shoulder
  offset, aim blend, minimum raise, stick response, correction cap, slowdown,
  recoil, cycle, buffer), with a reset; Copy gives the values as text.
- `src/main.gd` The order of play.
- `web/shell.html` The page round the game: start cover, notch insets, Add to
  Home Screen tags.

## Building and checking

```
tools/web/build.sh                      # web export into build/web (fetches Godot if GODOT is not set)
tools/test/run.sh /path/to/godot        # 183 headless checks: the twelve acceptance tests of the gunplay brief, then the rest; a bot clears the room on three seeds
node tools/shots/bot_run.js             # the bot plays the web build in headless Chromium
node tools/shots/states.js              # screenshots of every state through a simulated gamepad
python3 tools/make_textures.py          # regenerate assets/tex
python3 tools/audio/make_sounds.py      # regenerate assets/sfx
tools/dev/look.sh what=room+astro+robot # render parts of the game to a PNG while working on them
```

Vercel runs `tools/web/build.sh` on each deployment (see `vercel.json`).

Options for testing go on the page address, or after `--` on the command
line: `skip`, `god`, `nowaves`, `dummy=7`, `carrier`, `calm`, `mag=1,0`,
`bot`, `seed=2`, `lines=360`, `set=cycle:1.2`. They are listed in `src/core/debug_drive.gd`.
