"""Shared steps for bringing a sculpted model into the game: weld, reduce,
split normals at hard edges, lay every part out on one texture, and bake the
source's colour onto it.

Colours are kept linear while they are mixed and written out as sRGB.
"""
import json
import struct

import fast_simplification
import numpy as np
import xatlas
from PIL import Image
from scipy.sparse import coo_matrix, csr_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree


def to_linear(c):
	c = np.asarray(c, dtype=np.float64)
	return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c):
	c = np.clip(np.asarray(c, dtype=np.float64), 0.0, 1.0)
	return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1.0 / 2.4) - 0.055)


def smoothstep(lo, hi, x):
	t = np.clip((np.asarray(x, dtype=np.float64) - lo) / (hi - lo), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


# ------------------------------------------------------------------ meshes

def weld(pos, tri, tol=1e-5):
	"""Joins vertices that sit on the same spot and drops collapsed triangles."""
	key = np.round(pos / tol).astype(np.int64)
	uniq, inv = np.unique(key, axis=0, return_inverse=True)
	inv = inv.reshape(-1)
	out = np.zeros((len(uniq), 3))
	out[inv] = pos
	t = inv[tri]
	ok = (t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])
	t = t[ok]
	used, back = np.unique(t, return_inverse=True)
	return out[used], back.reshape(-1, 3)


def pieces(n_verts, tri):
	"""Which connected piece each triangle belongs to."""
	rows = np.concatenate([tri[:, 0], tri[:, 1], tri[:, 2]])
	cols = np.concatenate([tri[:, 1], tri[:, 2], tri[:, 0]])
	graph = coo_matrix((np.ones(len(rows)), (rows, cols)), shape=(n_verts, n_verts))
	_count, label = connected_components(graph, directed=False)
	return label[tri[:, 0]]


def face_normals(pos, tri):
	n = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
	area = np.linalg.norm(n, axis=1) * 0.5
	return n / np.maximum(area[:, None] * 2.0, 1e-20), area


def reduce(pos, tri, target):
	"""Fewer triangles, by collapsing the edges that change the shape least."""
	if len(tri) <= target:
		return pos, tri
	p, t = fast_simplification.simplify(pos.astype(np.float32), tri.astype(np.int32), target_count=int(target), agg=5.0)
	p = np.asarray(p, dtype=np.float64)
	t = np.asarray(t, dtype=np.int64)
	return weld(p, t, 1e-7)


def box_of(pos, tri):
	"""The plain box around a bevelled one: 8 corners, 12 triangles."""
	n, area = face_normals(pos, tri)
	u = n[np.argmax(area)]
	side = np.abs(n @ u) < 0.3
	if not side.any():
		return None
	v = n[np.where(side)[0][np.argmax(area[side])]]
	v = v - u * (u @ v)
	v /= np.linalg.norm(v)
	w = np.cross(u, v)
	axes = np.stack([u, v, w])
	proj = pos @ axes.T
	lo, hi = proj.min(0), proj.max(0)
	corners = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]) @ axes
	quads = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
	out = []
	centre = corners.mean(0)
	for a, b, c, d in quads:
		for t in ((a, b, c), (a, c, d)):
			nn = np.cross(corners[t[1]] - corners[t[0]], corners[t[2]] - corners[t[0]])
			if nn @ (corners[list(t)].mean(0) - centre) < 0:
				t = (t[0], t[2], t[1])
			out.append(t)
	return corners, np.array(out, dtype=np.int64)


def split_normals(pos, tri, crease_deg):
	"""Gives every corner a normal averaged over the neighbouring faces that
	lie within crease_deg of its own, then splits vertices where normals differ.
	Returns pos, normal, tri and, for each new vertex, the old one it came from."""
	fn, area = face_normals(pos, tri)
	n_f = len(tri)
	corner_v = tri.reshape(-1)
	corner_f = np.repeat(np.arange(n_f), 3)
	vert_face = csr_matrix((np.ones(n_f * 3), (corner_v, corner_f)), shape=(len(pos), n_f))
	corner_vert = csr_matrix((np.ones(n_f * 3), (np.arange(n_f * 3), corner_v)), shape=(n_f * 3, len(pos)))
	near = (corner_vert @ vert_face).tocoo()
	keep = np.einsum("ij,ij->i", fn[near.row // 3], fn[near.col]) > np.cos(np.radians(crease_deg))
	acc = np.zeros((n_f * 3, 3))
	np.add.at(acc, near.row[keep], fn[near.col[keep]] * area[near.col[keep], None])
	length = np.linalg.norm(acc, axis=1)
	bad = length < 1e-20
	acc[bad] = fn[corner_f[bad]]
	length[bad] = 1.0
	cn = acc / length[:, None]
	key = np.concatenate([corner_v[:, None], np.round(cn * 200.0).astype(np.int64)], axis=1)
	_uniq, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
	inv = inv.reshape(-1)
	return pos[corner_v[first]], cn[first], inv.reshape(-1, 3), corner_v[first]


# ------------------------------------------------------------------- atlas

def lay_out(parts, size, padding=4):
	"""Unwraps every part onto one square texture. Each part is a dict with
	pos, normal, tri and an optional 'texels' (how much finer than the rest its
	share of the texture should be). Adds uv, from 0 to 1, and remaps pos,
	normal, tri and any per-vertex arrays named in part['carry']. Returns the
	share of the texture that is used."""
	atlas = xatlas.Atlas()
	for part in parts:
		k = float(part.get("texels", 1.0))
		atlas.add_mesh((part["pos"] * k).astype(np.float32), part["tri"].astype(np.uint32), part["normal"].astype(np.float32))
	pack = xatlas.PackOptions()
	pack.resolution = size
	pack.padding = padding
	pack.bilinear = True
	pack.rotate_charts = True
	atlas.generate(chart_options=xatlas.ChartOptions(), pack_options=pack)
	assert atlas.atlas_count == 1, "the parts did not fit on one texture"
	for i, part in enumerate(parts):
		vmap, index, uv = atlas[i]
		vmap = np.asarray(vmap, dtype=np.int64)
		part["pos"] = part["pos"][vmap]
		part["normal"] = part["normal"][vmap]
		for key in part.get("carry", []):
			part[key] = part[key][vmap]
		part["tri"] = np.asarray(index, dtype=np.int64).reshape(-1, 3)
		part["uv"] = np.asarray(uv, dtype=np.float64)
	return atlas.utilization


class Source:
	"""Points scattered over a source surface, each with its colour, so that a
	texel of the new texture can ask what colour the original had there."""

	def __init__(self, seed=7):
		self.rng = np.random.default_rng(seed)
		self.points = []
		self.normals = []
		self.colours = []
		self.tree = None

	def add(self, pos, tri, uv, image, factor, density):
		"""image is a linear-light picture or None; factor a linear colour;
		density is samples per unit of area."""
		fn, area = face_normals(pos, tri)
		count = np.maximum(np.ceil(area * density).astype(np.int64), 1)
		face = np.repeat(np.arange(len(tri)), count)
		r1 = np.sqrt(self.rng.random(len(face)))
		r2 = self.rng.random(len(face))
		bary = np.stack([1.0 - r1, r1 * (1.0 - r2), r1 * r2], axis=1)
		p = np.einsum("ij,ijk->ik", bary, pos[tri[face]])
		if image is not None and uv is not None:
			st = np.einsum("ij,ijk->ik", bary, uv[tri[face]])
			colour = sample_image(image, st) * factor[None, :]
		else:
			colour = np.repeat(np.asarray(factor, dtype=np.float64)[None, :], len(face), axis=0)
		self.points.append(p)
		self.normals.append(fn[face])
		self.colours.append(colour)

	def build(self):
		self.points = np.concatenate(self.points)
		self.normals = np.concatenate(self.normals)
		self.colours = np.concatenate(self.colours)
		self.tree = cKDTree(self.points)

	def colour_at(self, p, n):
		"""The source colour nearest each point, preferring samples that face the same way."""
		k = 6
		dist, idx = self.tree.query(p, k=k, workers=-1)
		facing = np.einsum("ijk,ik->ij", self.normals[idx], n) > 0.1
		weight = facing / (dist + 1e-6) ** 2
		none = weight.sum(1) < 1e-12
		weight[none, 0] = 1.0
		weight /= weight.sum(1, keepdims=True)
		return np.einsum("ij,ijk->ik", weight, self.colours[idx])


def sample_image(image, uv):
	"""Bilinear lookup with wrap-around. uv (0, 0) is the picture's top-left."""
	h, w = image.shape[:2]
	x = uv[:, 0] * w - 0.5
	y = uv[:, 1] * h - 0.5
	x0 = np.floor(x).astype(np.int64)
	y0 = np.floor(y).astype(np.int64)
	fx = (x - x0)[:, None]
	fy = (y - y0)[:, None]
	x1 = (x0 + 1) % w
	y1 = (y0 + 1) % h
	x0 %= w
	y0 %= h
	top = image[y0, x0] * (1.0 - fx) + image[y0, x1] * fx
	bottom = image[y1, x0] * (1.0 - fx) + image[y1, x1] * fx
	return top * (1.0 - fy) + bottom * fy


def halve(image):
	"""A picture at half size, each texel the mean of four."""
	h, w = image.shape[0] // 2 * 2, image.shape[1] // 2 * 2
	i = image[:h, :w]
	return (i[0::2, 0::2] + i[1::2, 0::2] + i[0::2, 1::2] + i[1::2, 1::2]) * 0.25


def texels(part, width, height):
	"""Every texel a part's triangles cover: rows, cols, positions, normals,
	and whether the texel's centre is truly inside its triangle. A texel just
	outside an edge is listed too (inside False), so that smooth filtering at
	a chart's border finds real colour; paint those first and the true ones
	over them."""
	rows, cols, ps, ns, ins = [], [], [], [], []
	uv = part["uv"] * np.array([width, height])
	for a, b, c in part["tri"]:
		p0, p1, p2 = uv[a], uv[b], uv[c]
		lo = np.floor(np.minimum(np.minimum(p0, p1), p2) - 1.0).astype(int)
		hi = np.ceil(np.maximum(np.maximum(p0, p1), p2) + 1.0).astype(int)
		lo = np.maximum(lo, 0)
		hi = np.minimum(hi, [width - 1, height - 1])
		if hi[0] < lo[0] or hi[1] < lo[1]:
			continue
		d = (p1[1] - p2[1]) * (p0[0] - p2[0]) + (p2[0] - p1[0]) * (p0[1] - p2[1])
		if abs(d) < 1e-12:
			continue
		xs, ys = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
		xs = xs.reshape(-1)
		ys = ys.reshape(-1)
		qx = xs + 0.5
		qy = ys + 0.5
		w0 = ((p1[1] - p2[1]) * (qx - p2[0]) + (p2[0] - p1[0]) * (qy - p2[1])) / d
		w1 = ((p2[1] - p0[1]) * (qx - p2[0]) + (p0[0] - p2[0]) * (qy - p2[1])) / d
		w2 = 1.0 - w0 - w1
		# how far outside, in texels, past the nearest edge
		edge = np.array([np.linalg.norm(p1 - p2), np.linalg.norm(p2 - p0), np.linalg.norm(p0 - p1)])
		reach = abs(d) / np.maximum(edge, 1e-9)
		depth = np.minimum(np.minimum(w0 * reach[0], w1 * reach[1]), w2 * reach[2])
		keep = depth > -0.75
		if not keep.any():
			continue
		w = np.clip(np.stack([w0[keep], w1[keep], w2[keep]], axis=1), 0.0, 1.0)
		w /= w.sum(1, keepdims=True)
		nn = w @ part["normal"][[a, b, c]]
		rows.append(ys[keep])
		cols.append(xs[keep])
		ps.append(w @ part["pos"][[a, b, c]])
		ns.append(nn / np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-9))
		ins.append(depth[keep] >= 0.0)
	if not rows:
		return np.zeros(0, int), np.zeros(0, int), np.zeros((0, 3)), np.zeros((0, 3)), np.zeros(0, bool)
	return np.concatenate(rows), np.concatenate(cols), np.concatenate(ps), np.concatenate(ns), np.concatenate(ins)


def spread(image, filled, rounds):
	"""Grows the painted texels outward into the empty ones around them."""
	img = image.copy()
	have = filled.copy()
	for _ in range(rounds):
		if have.all():
			break
		acc = np.zeros_like(img)
		cnt = np.zeros(have.shape)
		for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
			shifted = np.roll(img * have[..., None], (dy, dx), axis=(0, 1))
			acc += shifted
			cnt += np.roll(have, (dy, dx), axis=(0, 1))
		grow = (~have) & (cnt > 0)
		img[grow] = acc[grow] / cnt[grow][:, None]
		have |= grow
	return img, have


def save_png(path, linear):
	Image.fromarray((to_srgb(linear) * 255.0 + 0.5).astype(np.uint8)).save(path)


# ------------------------------------------------------------------ output

def write_pack(path, header, arrays):
	"""One file for tools/models/pack.gd: 'RCM1', a JSON header that lists each
	array's kind, shape and place, then the arrays themselves."""
	blobs = []
	offset = 0
	listing = {}
	for name, a in arrays.items():
		a = np.ascontiguousarray(a, dtype=np.float32 if a.dtype.kind == "f" else np.int32)
		raw = a.tobytes()
		listing[name] = {"kind": "f" if a.dtype.kind == "f" else "i", "shape": list(a.shape), "offset": offset, "bytes": len(raw)}
		blobs.append(raw)
		offset += len(raw)
	head = dict(header)
	head["arrays"] = listing
	text = json.dumps(head).encode()
	with open(path, "wb") as f:
		f.write(b"RCM1")
		f.write(struct.pack("<I", len(text)))
		f.write(text)
		for b in blobs:
			f.write(b)
