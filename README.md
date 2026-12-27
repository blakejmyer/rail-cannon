# RailCannon

A one-room vertical slice: a heavy astronaut, three waves of robots, and one
enormous laser cannon. Heat is the only resource.

Built in Godot 4.5 for the web. Played in a phone browser, in landscape, with
a Backbone controller. A keyboard and mouse work on a desktop.

Keep this repository private. `addons/ps1_kit` carries Mixamo animation
clips, which Mixamo's terms allow inside a game but not shared on their own.

## Playing

| Control | Does |
| --- | --- |
| Left stick | Drive. She turns like a tank: the hull follows the stick slowly. |
| Right stick | Look. The cannon swings after the camera, slower the more it is charged. |
| L2 | Aim over the shoulder |
| R2 | Hold to charge through three stages, let go to fire |
| X (Square) | Hold to vent heat. Tap R2 while the bar is in the bright band to finish at once. |
| A (Cross) | Dash. Burns 25 heat, so a cold cannon cannot dash. |
| B (Circle) | Cancel a charge |
| R3 | Tap to swap shoulders, hold to zoom |
| Menu | Pause, tuning, options |

Desktop: WASD, mouse, left button to charge, right button to aim, F to vent,
Space to dash, C to cancel, V to swap shoulders, Z to zoom, Esc to pause.

## Layout

- `src/sim/` The rules and nothing else: cannon, heat, movement, robots,
  waves. No nodes, so tests and the test bot run it without a window.
- `src/view/` Draws what the rules say. Meshes are built in code.
- `src/audio/` Plays the sounds in `assets/sfx`.
- `src/ui/` HUD, title, pause menu, tuning page, room-clear card.
- `src/input/` The controller, the setup screen for an unknown one, and the
  keyboard and mouse.
- `src/tuning.gd` Every number that affects feel. Ten of them are sliders on
  the pause menu's tuning page; the Copy button there gives the values as text.
- `src/main.gd` The order of play.
- `web/shell.html` The page round the game: start cover, notch insets, Add to
  Home Screen tags.

## Building and checking

```
tools/web/build.sh                      # web export into build/web (fetches Godot if GODOT is not set)
tools/test/run.sh /path/to/godot        # 74 headless checks of the rules; a bot clears the room on three seeds
node tools/shots/bot_run.js             # the bot plays the web build in headless Chromium
node tools/shots/states.js              # screenshots of every state through a simulated gamepad
python3 tools/make_textures.py          # regenerate assets/tex
python3 tools/audio/make_sounds.py      # regenerate assets/sfx
tools/dev/look.sh what=room+astro+robot # render parts of the game to a PNG while working on them
```

Vercel runs `tools/web/build.sh` on each deployment (see `vercel.json`).

Options for testing go on the page address, or after `--` on the command
line: `skip`, `god`, `nowaves`, `dummy=7`, `heat=80`, `bot`, `seed=2`,
`lines=360`, `set=vent_rate:5`. They are listed in `src/core/debug_drive.gd`.
