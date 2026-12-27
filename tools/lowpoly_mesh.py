"""Low-poly character meshes lofted from cross-section rings, for Mixamo.

Shared by the body generators of the 2am PS1 kit's games. A figure is built in
metres, Y up, facing +Z, arms along X (the T-pose Mixamo's auto-rigger wants),
and written as an OBJ with every face mapped into a 256px pixel atlas laid out
by RECTS. The atlas layout is part of the contract with the kit's toon shader
(its hair_rect and cloth_rect sway regions), so keep it when making new bodies.

    from lowpoly_mesh import Mesh, RECTS, TEX, X, Y, Z, mirror
"""
import math

import numpy as np

TEX = 256

X = np.array([1.0, 0.0, 0.0])
Y = np.array([0.0, 1.0, 0.0])
Z = np.array([0.0, 0.0, 1.0])

# ---------------------------------------------------------------- atlas
# name: (x, y, w, h) in pixels
RECTS = {
    "face": (0, 0, 96, 64),
    "haircap": (96, 0, 64, 32),
    "lock": (160, 0, 32, 64),
    "black": (192, 0, 32, 32),
    "skin": (224, 0, 32, 32),
    "strap": (192, 32, 32, 32),
    "pack": (224, 32, 32, 32),
    "collar": (96, 32, 64, 32),
    "torso": (0, 64, 64, 64),
    "jacket": (64, 64, 128, 64),
    "belt": (192, 64, 64, 16),
    "holster": (192, 80, 32, 48),
    "sole": (224, 80, 32, 48),
    "sleeve": (0, 128, 64, 48),
    "glove": (64, 128, 64, 48),
    "boot": (128, 128, 64, 48),
    "pants": (0, 176, 96, 80),
    "hips": (96, 176, 96, 48),
}


class Mesh:
    def __init__(self):
        self.v = []      # positions
        self.vt = []     # uvs
        self.vn = []     # normals (filled in at the end)
        self.faces = []  # (material, [(vi, ti), ...], centre hint)
        self.smooth_groups = []  # lists of face indices sharing smooth normals

    def _uv(self, rect, u, t):
        x, y, w, h = RECTS[rect]
        # half-texel inset keeps nearest sampling inside the rect
        px = x + 0.5 + u * (w - 1.0)
        py = y + 0.5 + t * (h - 1.0)
        self.vt.append((px / TEX, 1.0 - py / TEX))
        return len(self.vt) - 1

    def _add_face(self, mat, idx, hint, group):
        # wind every face so it points away from its part's centre line
        p = [np.array(self.v[i[0]]) for i in idx]
        n = np.cross(p[1] - p[0], p[2] - p[0])
        c = sum(p) / len(p)
        if np.dot(n, c - hint) < 0:
            idx = idx[::-1]
        self.faces.append((mat, idx))
        group.append(len(self.faces) - 1)

    def loft(self, rings, n, rect, mat="sena_body", a=X, b=Z, cap0=False, cap1=False,
             arc=None, double=False, power=2.0, xf=None):
        """rings: (centre, ra, rb[, t]). Point = c + a*ra*sin(th) - b*rb*cos(th).
        th=0 is the seam (-b side), th=pi the +b side. arc=(th0, th1) leaves it open."""
        group = []
        dup = {}
        th0, th1 = arc if arc else (0.0, 2.0 * math.pi)
        # cumulative length for v, unless every ring carries its own t
        ts = []
        if all(len(r) > 3 and r[3] is not None for r in rings):
            ts = [r[3] for r in rings]
        else:
            acc = [0.0]
            for k in range(1, len(rings)):
                d = np.linalg.norm(np.array(rings[k][0]) - np.array(rings[k - 1][0]))
                d = max(d, abs(rings[k][1] - rings[k - 1][1]))
                acc.append(acc[-1] + d)
            ts = [x / acc[-1] for x in acc]
        grid = []
        for k, r in enumerate(rings):
            c = np.array(r[0], dtype=float)
            row = []
            for i in range(n + 1):
                f = i / n
                th = th0 + (th1 - th0) * f
                s, co = math.sin(th), math.cos(th)
                pw = r[4] if len(r) > 4 else power
                if pw != 2.0:
                    e = 2.0 / pw
                    s = math.copysign(abs(s) ** e, s)
                    co = math.copysign(abs(co) ** e, co)
                p = c + a * r[1] * s - b * r[2] * co
                if xf:
                    p = xf(p)
                if i == n and not arc:
                    vi = row[0][0]  # close the loop on the same position
                else:
                    self.v.append(tuple(p))
                    vi = len(self.v) - 1
                row.append((vi, self._uv(rect, f, ts[k])))
            grid.append(row)
        cs = [xf(np.array(r[0], dtype=float)) if xf else np.array(r[0], dtype=float) for r in rings]
        for k in range(len(rings) - 1):
            hint = (cs[k] + cs[k + 1]) * 0.5
            for i in range(n):
                quad = [grid[k][i], grid[k][i + 1], grid[k + 1][i + 1], grid[k + 1][i]]
                # drop degenerate edges
                seen, q2 = set(), []
                for q in quad:
                    if q[0] not in seen:
                        seen.add(q[0])
                        q2.append(q)
                if len(q2) < 3:
                    continue
                self._add_face(mat, q2, hint, group)
                if double:
                    # the lining gets its own vertices, so its normals face inwards
                    back = []
                    for vi, ti in self.faces[-1][1][::-1]:
                        if vi not in dup:
                            self.v.append(self.v[vi])
                            dup[vi] = len(self.v) - 1
                        back.append((dup[vi], ti))
                    self.faces.append((mat, back))
        for flag, k, inward in ((cap0, 0, 1), (cap1, len(rings) - 1, -1)):
            if not flag:
                continue
            c = cs[k]
            self.v.append(tuple(c))
            ci = len(self.v) - 1
            ct = self._uv(rect, 0.5, ts[k])
            other = cs[k + inward] if 0 <= k + inward < len(cs) else c
            hint = c + (other - c) * 0.5
            for i in range(n):
                self._add_face(mat, [grid[k][i], grid[k][i + 1], (ci, ct)], hint, group)
        self.smooth_groups.append(group)
        return group

    def box(self, c, h, rect, mat="sena_body", xf=None):
        c = np.array(c, dtype=float)
        h = np.array(h, dtype=float)
        for axis in range(3):
            for sign in (-1.0, 1.0):
                u_ax, v_ax = [(2, 1), (0, 2), (0, 1)][axis]
                corners = []
                for du, dv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    p = c.copy()
                    p[axis] += sign * h[axis]
                    p[u_ax] += du * h[u_ax]
                    p[v_ax] += dv * h[v_ax]
                    if xf:
                        p = xf(p)
                    self.v.append(tuple(p))
                    corners.append((len(self.v) - 1, self._uv(rect, (du + 1) / 2, (1 - dv) / 2)))
                g = []
                self._add_face(mat, corners, xf(c) if xf else c, g)
                self.smooth_groups.append(g)

    def finish(self):
        """Smooth normals within each part, flat between parts."""
        self.fn = [None] * len(self.faces)
        acc = {}
        for fi, (_, idx) in enumerate(self.faces):
            p = [np.array(self.v[i[0]]) for i in idx]
            n = np.cross(p[1] - p[0], p[2] - p[0])
            for i in idx:
                acc.setdefault(i[0], np.zeros(3))
                acc[i[0]] += n
        # positions are unique per part (boxes per face), so per-position is per-part
        self.vn = []
        self.vn_of = {}
        for vi, n in acc.items():
            ln = np.linalg.norm(n)
            n = n / ln if ln > 1e-12 else Y
            self.vn.append(tuple(n))
            self.vn_of[vi] = len(self.vn) - 1

    def write(self, path, mtl, name="body", mats=("sena_body", "sena_hair"), header=None):
        """Writes the mesh as an OBJ, one group per material in mats. Returns the triangle count."""
        tris = 0
        with open(path, "w") as f:
            f.write("# %s\n" % (header or "%s, T-pose base mesh" % name))
            f.write("mtllib %s\no %s\n" % (mtl, name))
            for p in self.v:
                f.write("v %.5f %.5f %.5f\n" % p)
            for t in self.vt:
                f.write("vt %.5f %.5f\n" % t)
            for n in self.vn:
                f.write("vn %.4f %.4f %.4f\n" % n)
            for mat in mats:
                f.write("usemtl %s\ns 1\n" % mat)
                for m, idx in self.faces:
                    if m != mat:
                        continue
                    tris += len(idx) - 2
                    f.write("f " + " ".join("%d/%d/%d" % (i + 1, t + 1, self.vn_of[i] + 1) for i, t in idx) + "\n")
        return tris


def mirror(p):
    return np.array([-p[0], p[1], p[2]])

