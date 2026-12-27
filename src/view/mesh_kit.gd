class_name MeshKit
extends RefCounted
## Builds low-poly meshes from code: boxes, tubes, hoses, domes and plates,
## each coloured per vertex and box-mapped onto a tiling texture. Everything
## in the game (room, suit, cannon, robot) is put together with this.
##
## Set color, glow, bone and xf, then add shapes: each shape takes the state
## as it stands. Faces are given by their outward normal, so winding is never
## a concern at the call site.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var colors := PackedColorArray()
var bones := PackedInt32Array()
var indices := PackedInt32Array()

## Vertex colour of what is added next.
var color := Color.WHITE
## Glow slot of what is added next (see Shaders.lit), and its gauge position.
var glow := 0
var glow_v := 0.0
## Skeleton bone what is added next is rigidly fixed to (skinned meshes only).
var bone := 0
## Placement of what is added next.
var xf := Transform3D.IDENTITY
## Texture repeats per metre.
var uv_scale := 0.5
## Darkens each shape toward its underside, as baked shading would.
var shade := 0.0

var _stack: Array[Transform3D] = []


func push(t: Transform3D) -> void:
	_stack.append(xf)
	xf = xf * t


func pop() -> void:
	xf = _stack.pop_back()


func at(pos: Vector3, euler_deg := Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z))), pos)


## Sets the colour of what is added next and, optionally, its glow slot.
func paint(c: Color, glow_slot := 0, gauge_at := 0.0) -> void:
	color = c
	glow = glow_slot
	glow_v = gauge_at


func tri_count() -> int:
	return indices.size() / 3


# ---------------------------------------------------------------- vertices

func _v(p: Vector3, n: Vector3, uv: Vector2, tint := 1.0) -> int:
	var wp := xf * p
	var wn := (xf.basis * n).normalized()
	verts.append(wp)
	normals.append(wn)
	uvs.append(uv)
	uv2s.append(Vector2(glow, glow_v))
	var c := color
	if shade > 0.0:
		tint *= 1.0 - shade * (0.5 - 0.5 * wn.y)
	colors.append(Color(c.r * tint, c.g * tint, c.b * tint, c.a))
	bones.append(bone)
	return verts.size() - 1


func _box_uv(p: Vector3, n: Vector3) -> Vector2:
	var a := n.abs()
	if a.y >= a.x and a.y >= a.z:
		return Vector2(p.x, p.z) * uv_scale
	if a.x >= a.z:
		return Vector2(p.z, -p.y) * uv_scale
	return Vector2(p.x, -p.y) * uv_scale


func _tri(i0: int, i1: int, i2: int, n: Vector3) -> void:
	# Godot's front faces wind clockwise: order the corners to face along n
	var g := (verts[i1] - verts[i0]).cross(verts[i2] - verts[i0])
	if g.dot(xf.basis * n) > 0.0:
		indices.append_array([i0, i2, i1])
	else:
		indices.append_array([i0, i1, i2])


## A flat face of any number of corners, facing along n (in local space).
func face(pts: Array, n: Vector3) -> void:
	var ids: Array[int] = []
	for p: Vector3 in pts:
		ids.append(_v(p, n, _box_uv(p, n)))
	for i in range(1, ids.size() - 1):
		_tri(ids[0], ids[i], ids[i + 1], n)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n := Vector3.ZERO) -> void:
	if n == Vector3.ZERO:
		n = (b - a).cross(d - a).normalized()
	face([a, b, c, d], n)


## A flat sheet cut into nu by nv cells, so vertex lighting has something to
## work with. Faces along cross(u, v).
func grid(origin: Vector3, u: Vector3, v: Vector3, nu: int, nv: int) -> void:
	var n := u.cross(v).normalized()
	var first := verts.size()
	for j in nv + 1:
		for i in nu + 1:
			var p := origin + u * (float(i) / nu) + v * (float(j) / nv)
			_v(p, n, _box_uv(p, n))
	for j in nv:
		for i in nu:
			var a := first + j * (nu + 1) + i
			_tri(a, a + 1, a + nu + 2, n)
			_tri(a, a + nu + 2, a + nu + 1, n)


# ------------------------------------------------------------------ solids

func box(center: Vector3, size: Vector3) -> void:
	var h := size * 0.5
	for axis in 3:
		for sgn: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = sgn
			var u := Vector3.ZERO
			var v := Vector3.ZERO
			u[(axis + 1) % 3] = h[(axis + 1) % 3]
			v[(axis + 2) % 3] = h[(axis + 2) % 3]
			var c := center + n * h[axis]
			face([c - u - v, c + u - v, c + u + v, c - u + v], n)


## A box with its four long edges cut off: the slab-sided look of the cannon.
## axis is the long axis (0 x, 1 y, 2 z); cut is the size of the bevel.
func slab(center: Vector3, size: Vector3, axis: int, cut: float, taper := 1.0) -> void:
	var a1 := (axis + 1) % 3
	var a2 := (axis + 2) % 3
	var h := size * 0.5
	var prof: Array[Vector2] = [
		Vector2(-h[a1] + cut, -h[a2]), Vector2(h[a1] - cut, -h[a2]), Vector2(h[a1], -h[a2] + cut), Vector2(h[a1], h[a2] - cut),
		Vector2(h[a1] - cut, h[a2]), Vector2(-h[a1] + cut, h[a2]), Vector2(-h[a1], h[a2] - cut), Vector2(-h[a1], -h[a2] + cut)]
	var ends: Array = [[], []]
	for e in 2:
		var k := 1.0 if e == 0 else taper
		for q in prof:
			var p := center
			p[axis] += h[axis] * (-1.0 if e == 0 else 1.0)
			p[a1] += q.x * k
			p[a2] += q.y * k
			ends[e].append(p)
	for i in 8:
		var j := (i + 1) % 8
		var p0: Vector3 = ends[0][i]
		var p1: Vector3 = ends[0][j]
		var p2: Vector3 = ends[1][j]
		var p3: Vector3 = ends[1][i]
		var mid := (p0 + p1 + p2 + p3) * 0.25 - center
		mid[axis] = 0.0
		var edge := (p1 - p0).normalized()
		var n := mid - edge * mid.dot(edge)
		face([p0, p1, p2, p3], n.normalized())
	var na := Vector3.ZERO
	na[axis] = 1.0
	face(ends[0], -na)
	face(ends[1], na)


## A round bar or cone from a to b. Smooth round its girth.
func tube(a: Vector3, b: Vector3, ra: float, rb: float, seg := 8, cap_a := true, cap_b := true, arc := TAU, arc_from := 0.0) -> void:
	var axis := (b - a)
	var length := axis.length()
	if length < 0.00001:
		return
	axis /= length
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := side.cross(axis)
	var first := verts.size()
	var slope := (ra - rb) / length
	var steps := seg if arc >= TAU - 0.001 else seg
	for e in 2:
		var c := a if e == 0 else b
		var r := ra if e == 0 else rb
		for i in steps + 1:
			var th := arc_from + arc * float(i) / steps
			var dir := side * cos(th) + up * sin(th)
			var n := (dir + axis * slope).normalized()
			_v(c + dir * r, n, Vector2(float(i) / steps * maxf(ra, rb) * TAU * uv_scale, e * length * uv_scale))
	for i in steps:
		var p := first + i
		var q := first + steps + 1 + i
		var n2 := normals[p]
		var loc := xf.basis.inverse() * n2
		_tri(p, p + 1, q + 1, loc)
		_tri(p, q + 1, q, loc)
	if cap_a and ra > 0.0001:
		_cap(a, -axis, side, up, ra, steps, arc, arc_from)
	if cap_b and rb > 0.0001:
		_cap(b, axis, side, up, rb, steps, arc, arc_from)


func _cap(c: Vector3, n: Vector3, side: Vector3, up: Vector3, r: float, steps: int, arc: float, arc_from: float) -> void:
	var pts: Array = []
	for i in steps + (0 if arc >= TAU - 0.001 else 1):
		var th := arc_from + arc * float(i) / steps
		pts.append(c + (side * cos(th) + up * sin(th)) * r)
	face(pts, n)


## The inside of a pipe, seen from within: a tube facing inward, cut into
## rings along its length so the lighting has something to work with. It
## darkens toward b by far_tint.
func bore(a: Vector3, b: Vector3, r: float, seg := 24, rings := 6, far_tint := 0.35) -> void:
	var axis := (b - a)
	var length := axis.length()
	axis /= length
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := side.cross(axis)
	var first := verts.size()
	for j in rings + 1:
		# rings crowd toward the mouth, where the dark closes in fastest
		var k := pow(float(j) / rings, 1.7)
		var dim := far_tint + (1.0 - far_tint) * exp(-k * 5.0)
		for i in seg + 1:
			var th := TAU * float(i) / seg
			var dir := side * cos(th) + up * sin(th)
			var id := _v(a + axis * (length * k) + dir * r, -dir, Vector2(float(i) / seg * r * TAU, length * k) * uv_scale, dim)
			# alpha tells the shader how bright the haze is here: dim down the pipe
			colors[id].a = lerpf(0.8, 0.1, sqrt(k))
	for j in rings:
		for i in seg:
			var p := first + j * (seg + 1) + i
			var q := p + seg + 1
			var loc := xf.basis.inverse() * normals[p]
			_tri(p, p + 1, q + 1, loc)
			_tri(p, q + 1, q, loc)


## A hose or pipe through several points, round, with one radius.
func hose(pts: Array, r: float, seg := 6) -> void:
	for i in pts.size() - 1:
		tube(pts[i], pts[i + 1], r, r, seg, i == 0, i == pts.size() - 2)


## A hollow ring: a tube wall with thickness, open at both ends (pipe mouths,
## the cannon's muzzle). Inner faces included.
func ring(a: Vector3, b: Vector3, r_out: float, r_in: float, seg := 12) -> void:
	tube(a, b, r_out, r_out, seg, false, false)
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := side.cross(axis)
	# inside wall, facing inward
	var first := verts.size()
	var length := (b - a).length()
	for e in 2:
		var c := a if e == 0 else b
		for i in seg + 1:
			var th := TAU * float(i) / seg
			var dir := side * cos(th) + up * sin(th)
			_v(c + dir * r_in, -dir, Vector2(float(i) / seg * r_in * TAU * uv_scale, e * length * uv_scale), 0.55)
	for i in seg:
		var p := first + i
		var q := first + seg + 1 + i
		var loc := xf.basis.inverse() * normals[p]
		_tri(p, p + 1, q + 1, loc)
		_tri(p, q + 1, q, loc)
	# the two flat rims
	for e in 2:
		var c2 := a if e == 0 else b
		var n := -axis if e == 0 else axis
		for i in seg:
			var t0 := TAU * float(i) / seg
			var t1 := TAU * float(i + 1) / seg
			var d0 := side * cos(t0) + up * sin(t0)
			var d1 := side * cos(t1) + up * sin(t1)
			face([c2 + d0 * r_in, c2 + d1 * r_in, c2 + d1 * r_out, c2 + d0 * r_out], n)


## Part of an ellipsoid. lat runs from the top pole (0) to the bottom (PI);
## lon runs round the vertical axis from +Z toward +X. inside flips it to
## face inward, for linings.
func dome(center: Vector3, radius: Vector3, lat_n := 6, lon_n := 10, lat0 := 0.0, lat1 := PI, lon0 := 0.0, lon1 := TAU,
		inside := false) -> void:
	var first := verts.size()
	for j in lat_n + 1:
		var la := lerpf(lat0, lat1, float(j) / lat_n)
		for i in lon_n + 1:
			var lo := lerpf(lon0, lon1, float(i) / lon_n)
			var d := Vector3(sin(la) * sin(lo), cos(la), sin(la) * cos(lo))
			var n := (d / radius).normalized()
			_v(center + d * radius, -n if inside else n, Vector2(float(i) / lon_n * 2.0, float(j) / lat_n) * uv_scale * radius.x * 3.0)
	for j in lat_n:
		for i in lon_n:
			var a := first + j * (lon_n + 1) + i
			var b := a + 1
			var c := a + lon_n + 2
			var d2 := a + lon_n + 1
			var loc := xf.basis.inverse() * ((normals[a] + normals[c]) * 0.5)
			if (verts[a] - verts[b]).length_squared() > 0.0000001:
				_tri(a, b, c, loc)
			if (verts[d2] - verts[c]).length_squared() > 0.0000001:
				_tri(a, c, d2, loc)


## A plate with thickness: four corners (going round, seen from the front)
## pushed back by depth.
func plate(a: Vector3, b: Vector3, c: Vector3, d: Vector3, depth: float) -> void:
	var n := (b - a).cross(d - a).normalized()
	var back := -n * depth
	face([a, b, c, d], n)
	face([a + back, b + back, c + back, d + back], -n)
	var pts: Array[Vector3] = [a, b, c, d]
	var mid := (a + b + c + d) * 0.25
	for i in 4:
		var p: Vector3 = pts[i]
		var q: Vector3 = pts[(i + 1) % 4]
		var out := ((p + q) * 0.5 - mid)
		out -= n * out.dot(n)
		face([p, q, q + back, p + back], out.normalized())


# ------------------------------------------------------------------- output

## The finished mesh. skin_unit scales positions for a skinned mesh whose
## skeleton is in other units (the kit's rig is in centimetres: pass 0.01).
func build(skinned := false, skin_unit := 1.0) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	var v := verts
	if skin_unit != 1.0:
		v = PackedVector3Array()
		v.resize(verts.size())
		for i in verts.size():
			v[i] = verts[i] * skin_unit
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	if skinned:
		var b := PackedInt32Array()
		var w := PackedFloat32Array()
		b.resize(verts.size() * 4)
		w.resize(verts.size() * 4)
		for i in verts.size():
			b[i * 4] = bones[i]
			w[i * 4] = 1.0
		arr[Mesh.ARRAY_BONES] = b
		arr[Mesh.ARRAY_WEIGHTS] = w
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Appends another kit's geometry, placed by t.
func merge(other: MeshKit, t := Transform3D.IDENTITY) -> void:
	var base := verts.size()
	for i in other.verts.size():
		verts.append(t * other.verts[i])
		normals.append((t.basis * other.normals[i]).normalized())
	uvs.append_array(other.uvs)
	uv2s.append_array(other.uv2s)
	colors.append_array(other.colors)
	bones.append_array(other.bones)
	for i in other.indices:
		indices.append(base + i)
