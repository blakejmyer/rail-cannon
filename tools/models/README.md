# Model tools

These turn the two sculpted models into what the game loads. The sculpts
themselves (`Tanker-Refined.glb`, `Rail-Cannon-Refined.glb`) are not kept in
this repository; pass their paths.

```
pip install numpy scipy pillow fast-simplification xatlas

python3 tools/models/tanker.py /path/Tanker-Refined.glb /tmp/models
python3 tools/models/cannon.py /path/Rail-Cannon-Refined.glb /tmp/models
cp /tmp/models/tanker.png /tmp/models/cannon.png assets/tex/
godot --headless --path . --import
for m in tanker cannon_body cannon_hatch cannon_cassette; do
	godot --headless --path . --script tools/models/pack.gd -- in=/tmp/models/$m.rcm out=res://assets/models/$m.res
done
```

- `glb.py` reads a `.glb` with numpy alone.
- `meshtools.py` holds the shared steps: weld, reduce, split normals at hard
  edges, unwrap onto one texture, bake the sculpt's colour across.
- `tanker.py` makes the player figure: 48,000 triangles become about 10,000,
  hard plates become plain boxes, and every vertex gets skin weights for the
  kit's skeleton from where it sits in the T-pose. The joint positions and the
  blend bands are at the top of the file.
- `cannon.py` makes the rail cannon in three meshes (body, hatch, cassette)
  and records where things attach.
- `kit_skeleton.json` is the kit skeleton's bone list, written by
  `dump_skeleton.gd`.
- `pack.gd` packs a tool's `.rcm` output into a Godot mesh resource.

To look at the results: `SCENE=res://tools/dev/figure.tscn tools/dev/look.sh pose=walking t=0.4`
(or `show=cannon`).
