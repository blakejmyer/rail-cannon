# 2am PS1 kit

Reusable pieces for low-poly, late-90s console style games in Godot 4.5
(Compatibility renderer). Pulled out of *Phantom Protocol* so new projects
can start from the same look and feel.

The repository root is a Godot addon folder. It lives in a game at
`addons/ps1_kit/`.

## What's in it

### Shaders (`shaders/`)

All 3D shaders share the PS1 vertex snap, driven by the global uniform
`ps1_wobble` (1 on, 0 off).

| Shader | Type | What it does |
| --- | --- | --- |
| `world` | spatial | Static level geometry: atlas texture x baked vertex light, vertex snap, affine texture warp, linear fog, wet sheen, up to 8 dynamic point lights |
| `actor` | spatial | Vertex-coloured low-poly props and box figures lit from an atlas, with optical camo, hit flash and fade |
| `toon` | spatial | Cel-shaded skinned characters with a pixel texture, two light bands, camo, and hair and cloth sway |
| `emit` | spatial | Flat self-lit colour (lights, lasers, tracers, markers) |
| `xray` | spatial | Second pass: dithered silhouette where a character is behind walls |
| `thermal` | spatial | Second pass: heat key colour through walls, turned into false colour by `post` |
| `overlay` | spatial | Ground decals such as vision cones, with a sensor scanline |
| `puddle` | spatial | Standing water over a mirrored world, rain ripples |
| `rain` | spatial | One-draw-call rain box that follows the camera target |
| `fall` | spatial | Falling water ribbon |
| `post` | canvas_item | 15-bit colour with 4x4 ordered dither, plus the thermal-vision ramp |
| `blit` | canvas_item | Sharp-bilinear upscale of the low-res image (`src` sets its size, 480x270 by default), with optional soft analog or CRT pass |

The intended setup is to render the 3D world into a small `SubViewport`
(Phantom Protocol uses 480x270), put a `ColorRect` with `post` on a
`CanvasLayer` inside it, and draw the viewport texture to the window through
a `TextureRect` with `blit`.

### Mixamo clips and rig (`mixamo/`)

- `mixamo/female/`: 23 clips on one Mixamo skeleton (idle, walk, run, crouch,
  sneak, pistol aim and walk, rifle fire, roll, wall press and sidle, carry and
  being carried, choke and being choked, hit, death, kneel, pet, phone).
  `idle.fbx` is the rigged base figure, exported with its skin.
- `mixamo/male/`: male idle, walk and run on the same skeleton.
- `mixamo_library.gd` (`class_name MixamoLibrary`):
  - `MixamoLibrary.load_dir(dir, loops, pinned)` builds an `AnimationLibrary`
    with one clip per FBX, looping and hip-pinning the clips you name, so the
    game moves the body and the animation stays on the spot.
  - `load_clip(path, loop, pin)`, `pin_hips(anim)` and `hips_track(anim)`
    (root travel of a one-shot such as a roll, read before pinning).
  - `hand_grip(skeleton)` gives a node on the right hand bone for a prop
    modelled barrel +X, top +Y.

The clips come from Mixamo. Keep this repository private: Mixamo's terms
allow them in your games, not shared on their own.

### Character pipeline (`tools/`)

1. **Model** a figure in Python with `tools/lowpoly_mesh.py`: a `Mesh` that
   lofts cross-section rings and boxes into a T-pose (metres, Y up, facing +Z,
   arms along X), mapped into a 256px pixel atlas laid out by `RECTS`. Write
   it with `Mesh.write()` as an OBJ plus a PNG atlas you paint with PIL.
   Phantom Protocol's `tools/make_sena.py` and `tools/make_cast.py` are full
   examples.
2. **Rig** it, either by uploading the OBJ to Mixamo's auto-rigger, or, for a
   figure with the same joint landmarks as the base, without leaving Godot:

   ```sh
   godot --headless --path . --script addons/ps1_kit/tools/bake_skin.gd -- \
       --dir=res://assets/characters/ guard_a guard_b
   ```

   This reads `<dir><name>/<name>_tpose.obj` and writes
   `<dir><name>/<name>_skin.res`, skinned onto the kit's skeleton by copying
   bone weights from the nearest points of the base figure. `<dir>cast.json`
   (or `--meta=`) gives each name a `girth`.
3. **Play** clips: put the skin mesh on the base figure's `MeshInstance3D`,
   add a `MixamoLibrary` library to its `AnimationPlayer`, and draw it with
   `Ps1Kit.material("toon")`.

### Generic base body and figures (`body/`, `mixamo/kit_figure.gd`)

`body/base/` is a ready-rigged generic character built the same way as
Phantom Protocol's Sena: lofted low-poly body, 256px pixel atlas, choppy
hair locks and a cropped jacket, without her personal kit. It is skinned
onto the kit's Mixamo skeleton, so it plays every clip.

Make new looks with `tools/make_body.py`. A small JSON overrides colours
(`skin`, `hair`, `eyes`, `top`, `trousers`, `boots`, `jacket_color`, as
`[r, g, b]` in 0..1), `jacket` (true or false), `hair_length` (extra metres
down the back) and `face` (`pixel` or `clean`):

```sh
python3 addons/ps1_kit/tools/make_body.py --out=assets/characters/runner --name=runner --look=runner.json
godot --headless --path . --import
godot --headless --path . --script addons/ps1_kit/tools/bake_skin.gd -- \
    --dir=res://assets/characters/ --meta=res://assets/characters/bodies.json runner
```

Then in a scene:

```gdscript
var f := KitFigure.make(load("res://assets/characters/runner/runner_skin.res"),
                        load("res://assets/characters/runner/runner.png"))
add_child(f)
f.play("fast_run")
f.wind = Vector3(10, 0, 0)     # hair and jacket stream in the wind
```

`KitFigure.make()` with no arguments gives the base body.

**Hair and jacket physics**: `mixamo/spring_sway.gd` (`class_name SpringSway`)
runs two damped springs, one for the hair and one for the jacket. Moving,
turning, stopping and wind swing them, and the toon shader bends the locks
and jacket hem to follow. `hair_gain` and `cloth_gain` scale how far they
swing; `max_speed` is the speed above which movement is read as a teleport
and ignored (raise it for a figure that really travels that fast). `KitFigure` runs one for you; for your own rigs call
`sway.update(dt, global_transform, wind)` and `sway.apply(toon_material)`
each frame.

### Camera (`camera/`)

`ps1_camera_rig.gd` (`class_name Ps1CameraRig`) drives one `Camera3D`:

- `follow(want, dt, rate)`: eased focus point (add movement lead or a peek
  toward the aim to `want`).
- `top_down(pitch, distance, dt)`: the overhead view, with `add_shake()`.
  Then `level(pitch)` to point it down.
- `shoulder(from_pos, from_look, shake, ground, aim_angle, crouched, back_room, side_room)`:
  swings in over the right shoulder by `shoulder_k` (ease it 0..1 while the
  aim button is held). Pass the clear space behind and to the side from a
  raycast so it never goes through walls.
- `orbit(center, look, zoom, dt)` and `fly(move, look, rise, dt)`: orbit and
  free cameras; `Ps1CameraRig.yaw_behind(aim_angle)` keeps the orbit behind
  a figure that is aiming.

Phantom Protocol's levels use pitch 1.10, distance 23 and a 28 degree lens.

### Controls (`input/`)

`input_remap.gd` (`class_name InputRemap`): rebindable actions with keyboard
and pad defaults, overrides kept in a plain Dictionary you save however you
like, and button prompts that follow the pad in use.

```gdscript
var remap := InputRemap.new({
    "interact": ["Interact", KEY_E, JOY_BUTTON_A],   # label, key, pad button (or -1)
    "crouch": ["Crouch", KEY_C, JOY_BUTTON_X],
})
remap.extra_keys = {"crouch": [KEY_CTRL]}   # kept while crouch has its default key
remap.binds = settings["binds"]             # edited in place by rebind() and reset()
remap.apply()
remap.rebind("crouch", "key", KEY_Z)
prompt.text = remap.glyph("crouch", using_pad)   # "Z", or "□" / "(X)" / "(Y)" on a pad
```

Set `remap.last_pad = event.device` from `_input` so prompts follow the pad
last touched, or `remap.style` to force PlayStation (1), Xbox (2) or
Nintendo (3) names. `InputRemap.act()`, `key()`, `btn()`, `axis()` and
`mouse()` set up the fixed actions (sticks, triggers, menus).

### Quick item pick (`items/`)

`quick_pick.gd` (`class_name QuickPick`): one slot for everything carried.
Tap the item button for the next thing; hold it to open the pick (slow the
world and draw the row while `open`), move with left and right, let go to
keep the choice. `tick(dt, owned)` returns `"opened"`, `"moved"`, `"closed"`
or `""` so the game can play sounds and change time scale. Action names and
the hold time are settable.

### Script

`ps1_kit.gd` (`class_name Ps1Kit`):

- `Ps1Kit.setup()` declares `ps1_wobble` if the project has not. Call it once
  at start-up.
- `Ps1Kit.set_wobble(k)` turns vertex snapping on or off everywhere.
- `Ps1Kit.material("world")` returns a `ShaderMaterial` on a kit shader.

## Using it in a project

The kit is shared with git subtree, so a game keeps a full copy of the files
and builds without any extra setup.

Add it to a new project:

```sh
git remote add ps1-kit https://github.com/blakejmyer/2am-ps1-kit.git
git subtree add --prefix=addons/ps1_kit ps1-kit main
```

Get the latest kit:

```sh
git subtree pull --prefix=addons/ps1_kit ps1-kit main
```

Send changes made inside a game back to the kit:

```sh
git subtree push --prefix=addons/ps1_kit ps1-kit main
```

## Games built on the kit

- Everblue, a one-thumb momentum runner, lives in its own repository
  (`blakejmyer/everblue`) with its own copy of the kit in `addons/ps1_kit`.
