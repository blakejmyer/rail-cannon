"""Turns the sculpted Tanker (an unrigged T-pose of 48,000 triangles in
fourteen meshes) into the game's player figure: about 8,000 triangles, one
texture, and skin weights for the kit's skeleton.

    python3 tools/models/tanker.py Tanker-Refined.glb out_dir

writes out_dir/tanker.rcm (for tools/models/pack.gd) and out_dir/tanker.png.

The sculpt stands one unit tall, faces +Z, left arm along +X. Every number
below that places a joint or a blend is in those units and was read off the
sculpt's cross-sections.
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meshtools as mt
from glb import Glb

HEIGHT = 1.95            # metres, boots to helmet top
ATLAS = 1024
SWATCH = 20              # texels across one flat-colour square

# Where each joint of the kit skeleton sits in the sculpt. Left side; the
# right is the mirror image.
JOINTS = {
	"Hips": (0.0, 0.515, 0.020),
	"Spine": (0.0, 0.555, 0.020),
	"Spine1": (0.0, 0.605, 0.020),
	"Spine2": (0.0, 0.650, 0.020),
	"Neck": (0.0, 0.745, 0.000),
	"Head": (0.0, 0.775, 0.000),
	"HeadTop_End": (0.0, 0.996, -0.010),
	"LeftShoulder": (0.050, 0.760, -0.005),
	"LeftArm": (0.165, 0.752, -0.006),
	"LeftForeArm": (0.280, 0.746, -0.006),
	"LeftHand": (0.395, 0.743, -0.005),
	"LeftHandThumb1": (0.405, 0.740, 0.018),
	"LeftHandThumb2": (0.425, 0.740, 0.029),
	"LeftHandThumb3": (0.440, 0.740, 0.033),
	"LeftHandThumb4": (0.455, 0.740, 0.035),
	"LeftHandIndex1": (0.452, 0.742, -0.004),
	"LeftHandIndex2": (0.468, 0.742, -0.004),
	"LeftHandIndex3": (0.484, 0.741, -0.004),
	"LeftHandIndex4": (0.500, 0.740, -0.004),
	"LeftUpLeg": (0.080, 0.490, 0.016),
	"LeftLeg": (0.083, 0.300, 0.018),
	"LeftFoot": (0.083, 0.090, 0.012),
	"LeftToeBase": (0.086, 0.025, 0.075),
	"LeftToe_End": (0.086, 0.020, 0.113),
}

# How many triangles each soft part keeps.
KEEP = {"body": 5200, "hood": 140, "face": 620, "seal": 150, "cheek": 36, "trim": 36}
# Hard plates smaller than this (a bolt head, a rivet) are left out.
SMALLEST_PLATE = 0.0085
HELMET = np.array([0.0, 0.875, -0.010])
# Points scattered over each sculpted part to carry its colour across.
SAMPLES = {"body": 2.2e6, "face": 0.4e6}


def bone_table():
	here = os.path.dirname(os.path.abspath(__file__))
	bones = json.load(open(os.path.join(here, "kit_skeleton.json")))["bones"]
	return [b["name"].replace("mixamorig_", "") for b in bones]


def joint(name):
	"""A joint's place in the sculpt; right-side joints mirror the left."""
	if name.startswith("Right"):
		x, y, z = JOINTS["Left" + name[5:]]
		return np.array([-x, y, z])
	return np.array(JOINTS[name])


def region_weights(p, names):
	"""Skin weights for points of the T-pose, from where they are: the trunk
	blends up the spine by height, each arm outward along X, each leg down by
	height. The helmet and the backpack ride the chest."""
	idx = {n: i for i, n in enumerate(names)}
	x, y, z = p[:, 0], p[:, 1], p[:, 2]
	ax = np.abs(x)
	s = mt.smoothstep
	w = np.zeros((len(p), len(names)))

	helmet = 1.0 - s(0.128, 0.142, np.linalg.norm(p - HELMET, axis=1))

	# ---- arm: 1 from where the sleeve leaves the pauldron. Underneath, where
	# the sleeve runs in to the armpit, the arm takes over sooner.
	under = 1.0 - s(0.715, 0.765, y)
	start = 0.235 - 0.050 * under
	arm = s(start, start + 0.032 + 0.020 * under, ax) * s(0.690, 0.705, y) * (1.0 - helmet)
	# ---- pauldron and collar bone
	shoulder = s(0.112, 0.156, ax) * s(0.690, 0.712, y) * (1.0 - helmet) * (1.0 - arm)

	# ---- leg: below a line that climbs from the crotch to the outside of the hip
	line = 0.445 + 0.085 * s(0.0, 0.14, ax)
	leg = 1.0 - s(line - 0.020, line + 0.060, y)

	trunk = np.clip(1.0 - arm - shoulder - leg, 0.0, 1.0)

	# ---- trunk, by height
	t1 = s(0.530, 0.580, y)
	t2 = s(0.582, 0.628, y)
	t3 = s(0.628, 0.672, y)
	w[:, idx["Hips"]] = trunk * (1.0 - t1)
	w[:, idx["Spine"]] = trunk * t1 * (1.0 - t2)
	w[:, idx["Spine1"]] = trunk * t2 * (1.0 - t3)
	w[:, idx["Spine2"]] = trunk * t3

	for side, sign in (("Left", 1.0), ("Right", -1.0)):
		here = (x * sign) >= 0.0
		# ---- arm chain
		elbow = s(0.262, 0.298, ax)
		wrist = s(0.383, 0.407, ax)
		thumb = s(0.019, 0.025, z) * s(0.402, 0.412, ax) * (1.0 - s(0.458, 0.462, ax))
		th2 = s(0.421, 0.429, ax)
		th3 = s(0.436, 0.444, ax)
		f1 = s(0.446, 0.458, ax) * (1.0 - thumb)
		f2 = s(0.463, 0.473, ax)
		f3 = s(0.479, 0.489, ax)
		a = arm * here
		w[:, idx[side + "Shoulder"]] += shoulder * here
		w[:, idx[side + "Arm"]] += a * (1.0 - elbow)
		w[:, idx[side + "ForeArm"]] += a * elbow * (1.0 - wrist)
		hand = a * wrist
		w[:, idx[side + "Hand"]] += hand * (1.0 - thumb) * (1.0 - f1)
		w[:, idx[side + "HandThumb1"]] += hand * thumb * (1.0 - th2)
		w[:, idx[side + "HandThumb2"]] += hand * thumb * th2 * (1.0 - th3)
		w[:, idx[side + "HandThumb3"]] += hand * thumb * th3
		w[:, idx[side + "HandIndex1"]] += hand * f1 * (1.0 - f2)
		w[:, idx[side + "HandIndex2"]] += hand * f1 * f2 * (1.0 - f3)
		w[:, idx[side + "HandIndex3"]] += hand * f1 * f3
		# ---- leg chain
		knee = s(0.272, 0.328, y)
		ankle = s(0.072, 0.112, y)
		toe = s(0.060, 0.090, z) * (1.0 - s(0.060, 0.085, y))
		l = leg * here
		w[:, idx[side + "UpLeg"]] += l * knee
		w[:, idx[side + "Leg"]] += l * (1.0 - knee) * ankle
		foot = l * (1.0 - knee) * (1.0 - ankle)
		w[:, idx[side + "Foot"]] += foot * (1.0 - toe)
		w[:, idx[side + "ToeBase"]] += foot * toe
	return w / w.sum(1, keepdims=True)


def smooth_weights(w, tri, rounds=2, pull=0.5):
	"""Evens weights out over the surface so no crease follows a blend's edge."""
	n = len(w)
	rows = np.concatenate([tri[:, 0], tri[:, 1], tri[:, 2], tri[:, 1], tri[:, 2], tri[:, 0]])
	cols = np.concatenate([tri[:, 1], tri[:, 2], tri[:, 0], tri[:, 0], tri[:, 1], tri[:, 2]])
	from scipy.sparse import coo_matrix
	adj = coo_matrix((np.ones(len(rows)), (rows, cols)), shape=(n, n)).tocsr()
	adj.data[:] = 1.0
	deg = np.maximum(np.asarray(adj.sum(1)).reshape(-1), 1.0)
	for _ in range(rounds):
		w = w * (1.0 - pull) + (adj @ w) / deg[:, None] * pull
	return w / w.sum(1, keepdims=True)


def top4(w):
	order = np.argsort(-w, axis=1)[:, :4]
	val = np.take_along_axis(w, order, axis=1)
	val[val < 0.02] = 0.0
	val /= val.sum(1, keepdims=True)
	order[val == 0.0] = 0
	return order, val


def soft_part(src, keep):
	pos, tri = mt.weld(src["pos"], src["tri"])
	return mt.reduce(pos, tri, keep)


def plates(src, names):
	"""The hard plates of one material: each is its own closed piece. A
	bevelled box becomes a plain box, anything else is reduced, and each is
	bound whole to the one bone its middle belongs to."""
	pos, tri = mt.weld(src["pos"], src["tri"])
	label = mt.pieces(len(pos), tri)
	colour = src["factor"] * src.get("mean", 1.0)
	out = []
	for c in np.unique(label):
		t = tri[label == c]
		used, back = np.unique(t, return_inverse=True)
		p = pos[used]
		t = back.reshape(-1, 3)
		if (p.max(0) - p.min(0)).max() < SMALLEST_PLATE:
			continue
		volume = abs(np.einsum("ij,ij->i", p[t[:, 0]], np.cross(p[t[:, 1]], p[t[:, 2]])).sum()) / 6.0
		box = mt.box_of(p, t)
		done = False
		if box is not None:
			corners, faces = box
			e = [np.linalg.norm(corners[4] - corners[0]), np.linalg.norm(corners[2] - corners[0]), np.linalg.norm(corners[1] - corners[0])]
			if volume > 0.8 * e[0] * e[1] * e[2] and len(t) <= 60:
				p, t = corners, faces
				done = True
		if not done:
			p, t = mt.reduce(p, t, max(20, len(t) // (7 if len(t) > 500 else 3)))
		p2, n2, t2, _origin = mt.split_normals(p, t, 35.0)
		centre = p.mean(0)[None, :]
		bone = int(np.argmax(region_weights(centre, names)[0]))
		out.append({"pos": p2, "normal": n2, "tri": t2, "bone": bone, "colour": colour})
	return out


def main():
	source, out_dir = sys.argv[1], sys.argv[2]
	os.makedirs(out_dir, exist_ok=True)
	names = bone_table()
	glb = Glb(source)
	parts = glb.parts()
	by_name = {p["name"]: p for p in parts[1:]}
	body_src = parts[0]

	# ------------------------------------------------- the soft, textured parts
	soft = []
	for key, src, crease, texels, head in (
		("body", body_src, 48.0, 1.0, False),
		("face", by_name["Pilot"], 60.0, 2.6, True),
	):
		pos, tri = soft_part(src, KEEP[key])
		if head:
			w = np.zeros((len(pos), len(names)))
			w[:, names.index("Head")] = 1.0
		else:
			w = smooth_weights(region_weights(pos, names), tri)
		pos, normal, tri, origin = mt.split_normals(pos, tri, crease)
		soft.append({"key": key, "src": src, "pos": pos, "normal": normal, "tri": tri, "w": w[origin], "carry": ["w"], "texels": texels})
		print(key, len(tri), "triangles,", len(pos), "vertices")

	# ------------------------------------------------- flat-coloured parts
	flat = []     # dicts: pos, normal, tri, bone, colour
	for key, name, crease, head in (
		("hood", "Inner hood", 50.0, False),
		("seal", "Pressure seal", 50.0, True),
		("cheek", "Cheek channels", 40.0, True),
		("trim", "Titanium trim", 40.0, True),
	):
		src = by_name[name]
		pos, tri = soft_part(src, KEEP[key])
		pos, normal, tri, _origin = mt.split_normals(pos, tri, crease)
		bone = names.index("Head") if head else names.index("Spine2")
		flat.append({"pos": pos, "normal": normal, "tri": tri, "bone": bone, "colour": src["factor"]})
		print(key, len(tri), "triangles")
	for name, src in by_name.items():
		if not name.startswith("Shell"):
			continue
		if src["tex"] is not None:
			# a textured plate takes the average colour of what it shows
			picture = mt.halve(mt.halve(mt.to_linear(glb.image(src["tex"]))))
			src["mean"] = mt.sample_image(picture, src["uv"][src["tri"]].mean(1)).mean(0)
		got = plates(src, names)
		print(name, len(got), "plates,", sum(len(g["tri"]) for g in got), "triangles")
		flat.extend(got)
	colours = {}
	for part in flat:
		key = tuple(int(v) for v in np.round(mt.to_srgb(part["colour"]) * 255.0))
		colours.setdefault(key, []).append(part)

	# ------------------------------------------------- one texture
	# Every flat colour gets a small square of it. A blank card is unwrapped
	# along with the soft parts to keep room for those squares.
	spent = sum(mt.face_normals(q["pos"], q["tri"])[1].sum() * q["texels"] ** 2 for q in soft)
	across = int(np.ceil(np.sqrt(len(colours))))
	down = int(np.ceil(len(colours) / across))
	cell = SWATCH * 1.3 / np.sqrt(0.7 * ATLAS * ATLAS / spent)
	card = {
		"pos": np.array([[0, 0, 0], [across * cell, 0, 0], [across * cell, down * cell, 0], [0, down * cell, 0]], dtype=np.float64),
		"normal": np.repeat(np.array([[0.0, 0.0, 1.0]]), 4, axis=0),
		"tri": np.array([[0, 1, 2], [0, 2, 3]]),
	}
	used = float(np.max(mt.lay_out(soft + [card], ATLAS)))
	width = height = ATLAS
	print("texture", ATLAS, "square,", round(used * 100), "% used")
	image = np.zeros((height, width, 3))
	have = np.zeros((height, width), dtype=bool)
	ours = ATLAS * ATLAS * used / spent      # texels of ours on one square unit of surface
	for part in soft:
		src = part["src"]
		picture = mt.to_linear(glb.image(src["tex"]))
		area = mt.face_normals(src["pos"], src["tri"])[1].sum()
		# where the sculpt's picture is much finer than ours, average it down
		# first, so the bake does not pick single texels out of it
		while (picture.shape[0] / 2) ** 2 * 0.7 / area >= ours * part["texels"] ** 2:
			picture = mt.halve(picture)
		samples = mt.Source()
		samples.add(src["pos"], src["tri"], src["uv"], picture, src["factor"], density=SAMPLES[part["key"]] / area)
		samples.build()
		rows, cols, ps, ns, inside = mt.texels(part, width, height)
		colour = samples.colour_at(ps, ns)
		for mask in (~inside, inside):
			image[rows[mask], cols[mask]] = colour[mask]
			have[rows[mask], cols[mask]] = True
		print(part["key"], "baked", len(rows), "texels from", len(samples.points), "samples of a", picture.shape[0], "picture")
	image, have = mt.spread(image, have, 3)

	lo = card["uv"].min(0) * [width, height]
	hi = card["uv"].max(0) * [width, height]
	if (hi[0] - lo[0]) < (hi[1] - lo[1]) and across > down or (hi[0] - lo[0]) > (hi[1] - lo[1]) and across < down:
		across, down = down, across      # the card was laid on its side
	step = (hi - lo) / [across, down]
	assert step.min() >= SWATCH * 0.9, "the squares for flat colours came out too small: %s" % step
	for i, (key, group) in enumerate(colours.items()):
		c0 = lo + step * [i % across, i // across]
		r0, r1 = int(np.floor(c0[1])), int(np.ceil(c0[1] + step[1]))
		k0, k1 = int(np.floor(c0[0])), int(np.ceil(c0[0] + step[0]))
		image[r0:r1, k0:k1] = mt.to_linear(np.array(key) / 255.0)
		have[r0:r1, k0:k1] = True
		middle = (c0 + step * 0.5) / [width, height]
		for part in group:
			part["uv"] = np.repeat(middle[None, :], len(part["pos"]), axis=0)
	print(len(colours), "flat colours, squares of", np.round(step, 1), "texels")

	image, have = mt.spread(image, have, 40)
	image[~have] = image[have].mean(0)
	mt.save_png(os.path.join(out_dir, "tanker.png"), image)

	# ------------------------------------------------- one mesh
	pos, normal, uv, tri, bones, weights = [], [], [], [], [], []
	base = 0
	for part in soft:
		b, w = top4(part["w"])
		pos.append(part["pos"]); normal.append(part["normal"]); uv.append(part["uv"])
		tri.append(part["tri"] + base); bones.append(b); weights.append(w)
		base += len(part["pos"])
	for part in flat:
		n = len(part["pos"])
		b = np.zeros((n, 4), dtype=np.int64)
		b[:, 0] = part["bone"]
		w = np.zeros((n, 4))
		w[:, 0] = 1.0
		pos.append(part["pos"]); normal.append(part["normal"]); uv.append(part["uv"])
		tri.append(part["tri"] + base); bones.append(b); weights.append(w)
		base += n
	pos = np.concatenate(pos)
	scale = HEIGHT / (pos[:, 1].max() - pos[:, 1].min())
	floor = pos[:, 1].min()
	pos = (pos - [0.0, floor, 0.0]) * scale
	tri = np.concatenate(tri)
	joints = {"mixamorig_" + n: [float(v) for v in (joint(n) - [0.0, floor, 0.0]) * scale] for n in names}
	header = {"name": "tanker", "meta": {"joints": joints, "height": HEIGHT, "scale": float(scale)}}
	mt.write_pack(os.path.join(out_dir, "tanker.rcm"), header, {
		"pos": pos, "normal": np.concatenate(normal), "uv": np.concatenate(uv), "index": tri.reshape(-1),
		"bones": np.concatenate(bones), "weights": np.concatenate(weights),
	})
	print("tanker:", len(tri), "triangles,", len(pos), "vertices, scale", round(scale, 4))


if __name__ == "__main__":
	main()
