"""Turns the sculpted rail cannon into the game's: about 2,000 triangles and
one texture, in three meshes so that the hatch and the cassette on its top
rail can move.

    python3 tools/models/cannon.py Rail-Cannon-Refined.glb out_dir

writes out_dir/cannon_body.rcm, cannon_hatch.rcm, cannon_cassette.rcm (for
tools/models/pack.gd) and out_dir/cannon.png.

The sculpt is one unit long with its muzzle along +X. The game's cannon points
along -Z, is LENGTH metres long, and has its origin where the hand holds the
grip. The places things attach to are worked out here and kept with the body
mesh.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meshtools as mt
from glb import Glb

LENGTH = 1.5
ATLAS = 512
BODY_TRIANGLES = 1900
# In the sculpt's units.
GRIP = np.array([-0.190, 0.030, 0.0])
SOCKETS = {
	"muzzle": (0.500, 0.135, 0.0),      # the bore, at the mouth
	"breech": (-0.050, 0.135, 0.0),     # the bore, where the shot starts
	"mount": (0.000, 0.058, 0.0),       # under the receiver, where a strut carries it
	"under": (0.110, 0.062, 0.0),       # the underside of the barrel housing
	"butt": (-0.500, 0.110, 0.0),
	"rail": (0.090, 0.215, 0.0),        # the middle of the top rail
	"rail_back": (-0.089, 0.215, 0.0),
	"rail_front": (0.269, 0.215, 0.0),
	"panel": (0.085, 0.132, 0.058),     # the pale plate on the side of the housing
}
# Which glow slot of the game's surface shader each moving part's dark strips use.
GLOW = {"hatch": 1.0, "cassette": 2.0}


def to_game(p):
	"""Sculpt units to game metres: muzzle to -Z, origin at the grip."""
	q = (np.asarray(p, dtype=np.float64) - GRIP) * LENGTH
	return np.stack([q[..., 2], q[..., 1], -q[..., 0]], axis=-1)


def turn(n):
	return np.stack([n[..., 2], n[..., 1], -n[..., 0]], axis=-1)


def boxes(src):
	"""A part made of bevelled boxes, each made a plain box."""
	pos, tri = mt.weld(src["pos"], src["tri"])
	label = mt.pieces(len(pos), tri)
	ps, ts = [], []
	base = 0
	for c in np.unique(label):
		t = tri[label == c]
		used, back = np.unique(t, return_inverse=True)
		p = pos[used]
		t = back.reshape(-1, 3)
		box = mt.box_of(p, t)
		if box is not None and len(t) <= 60:
			p, t = box
		ps.append(p)
		ts.append(t + base)
		base += len(p)
	return np.concatenate(ps), np.concatenate(ts)


def main():
	source, out_dir = sys.argv[1], sys.argv[2]
	os.makedirs(out_dir, exist_ok=True)
	glb = Glb(source)
	parts = glb.parts()
	by_name = {p["name"]: p for p in parts[1:]}

	# each piece: which mesh it joins, the sculpted part it is made from
	pieces = []
	pos, tri = mt.weld(parts[0]["pos"], parts[0]["tri"])
	pos, tri = mt.reduce(pos, tri, BODY_TRIANGLES)
	pieces.append({"mesh": "body", "src": parts[0], "pos": pos, "tri": tri, "crease": 40.0, "glow": 0.0})
	for name, src in by_name.items():
		mesh = name.split("/")[0].strip().lower()
		dark = name.endswith("dark")
		pos, tri = boxes(src)
		pieces.append({
			"mesh": "body" if mesh == "housing" else mesh, "src": src, "pos": pos, "tri": tri, "crease": 30.0,
			"glow": GLOW.get(mesh, 0.0) if dark else 0.0,
		})
	for piece in pieces:
		piece["pos"], piece["normal"], piece["tri"], _origin = mt.split_normals(piece["pos"], piece["tri"], piece["crease"])
		piece["texels"] = 1.0

	used = float(np.max(mt.lay_out(pieces, ATLAS)))
	image = np.zeros((ATLAS, ATLAS, 3))
	have = np.zeros((ATLAS, ATLAS), dtype=bool)
	spent = sum(mt.face_normals(q["pos"], q["tri"])[1].sum() for q in pieces)
	ours = ATLAS * ATLAS * used / spent
	for piece in pieces:
		src = piece["src"]
		picture = mt.to_linear(glb.image(src["tex"]))
		area = mt.face_normals(src["pos"], src["tri"])[1].sum()
		while (picture.shape[0] / 2) ** 2 * 0.7 / max(area, 1e-9) >= ours and picture.shape[0] > 64:
			picture = mt.halve(picture)
		samples = mt.Source()
		samples.add(src["pos"], src["tri"], src["uv"], picture, src["factor"], density=ours * 6.0)
		samples.build()
		rows, cols, ps, ns, inside = mt.texels(piece, ATLAS, ATLAS)
		colour = samples.colour_at(ps, ns)
		for mask in (~inside, inside):
			image[rows[mask], cols[mask]] = colour[mask]
			have[rows[mask], cols[mask]] = True
	image, have = mt.spread(image, have, 40)
	image[~have] = image[have].mean(0)
	mt.save_png(os.path.join(out_dir, "cannon.png"), image)
	print("texture", ATLAS, "square,", round(used * 100), "% used")

	sockets = {k: [float(v) for v in to_game(np.array(at))] for k, at in SOCKETS.items()}
	total = 0
	for mesh in ("body", "hatch", "cassette"):
		mine = [q for q in pieces if q["mesh"] == mesh]
		pos, normal, uv, tri, glow = [], [], [], [], []
		base = 0
		for q in mine:
			pos.append(to_game(q["pos"]))
			normal.append(turn(q["normal"]))
			uv.append(q["uv"])
			tri.append(q["tri"] + base)
			glow.append(np.repeat(np.array([[q["glow"], 0.0]]), len(q["pos"]), axis=0))
			base += len(q["pos"])
		pos = np.concatenate(pos)
		tri = np.concatenate(tri)
		meta = {"sockets": sockets, "length": LENGTH} if mesh == "body" else {}
		mt.write_pack(os.path.join(out_dir, "cannon_%s.rcm" % mesh), {"name": "cannon_" + mesh, "meta": meta}, {
			"pos": pos, "normal": np.concatenate(normal), "uv": np.concatenate(uv), "glow": np.concatenate(glow),
			"index": tri.reshape(-1),
		})
		total += len(tri)
		print(mesh, len(tri), "triangles,", len(pos), "vertices, from", np.round(pos.min(0), 3), "to", np.round(pos.max(0), 3))
	print("cannon:", total, "triangles")


if __name__ == "__main__":
	main()
