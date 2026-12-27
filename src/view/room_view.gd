class_name RoomView
extends Node3D
## The flooded hall: concrete walls and bent ribs, the colossal pipes along
## the north and east sides, four wrecks, and the water with its reflection.
## Built in code from the same World the rules use, so what blocks a shot is
## exactly what is drawn.

const CELL := 2.0
const WALL_BOTTOM := -2.0
const WALL_TOP := 22.0
const PIPE_SEG := 24

## Where the dim shafts of daylight fall: x, z and radius (matches Shaders).
const SHAFTS: Array[Vector3] = [Vector3(-6.0, -6.5, 3.6), Vector3(9.5, 1.5, 3.0), Vector3(-13.0, 7.0, 2.6)]

var world: World
var concrete: Lit
var rust: Lit
var plate: Lit
var water: ShaderMaterial
var tris := 0


func build(w: World) -> void:
	world = w
	concrete = Lit.new("concrete")
	rust = Lit.new("rust")
	plate = Lit.new("plate")
	for l: Lit in [concrete, rust, plate]:
		l.put(&"wet", 1.0)
	var kc := MeshKit.new()
	var kr := MeshKit.new()
	var kp := MeshKit.new()
	kc.uv_scale = 0.125
	kr.uv_scale = 0.16
	kp.uv_scale = 0.5
	_walls(kc)
	_ribs(kc)
	_pipes(kr)
	for wr: Dictionary in world.wrecks:
		_wreck(wr, kr, kp)
	_add(kc, concrete)
	_add(kr, rust)
	_add(kp, plate)
	_water()


func _add(kit: MeshKit, lit: Lit) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = kit.build()
	lit.dress(mi, 0.0)
	# the reflection lies under the water: widen the bounds to hold it
	var box := mi.mesh.get_aabb()
	mi.custom_aabb = box.merge(AABB(Vector3(box.position.x, -box.end.y, box.position.z), box.size))
	add_child(mi)
	tris += kit.tri_count() * 2


# ------------------------------------------------------------------- walls

func _walls(k: MeshKit) -> void:
	k.paint(Color(0.86, 0.84, 0.78))
	var hx := World.HALF_X
	var hz := World.HALF_Z
	_wall(k, Vector3(-hx, 0, -hz), Vector3(1, 0, 0), hx * 2.0, Vector3(0, 0, 1))
	_wall(k, Vector3(hx, 0, -hz), Vector3(0, 0, 1), hz * 2.0, Vector3(-1, 0, 0))
	_wall(k, Vector3(hx, 0, hz), Vector3(-1, 0, 0), hx * 2.0, Vector3(0, 0, -1))
	_wall(k, Vector3(-hx, 0, hz), Vector3(0, 0, -1), hz * 2.0, Vector3(1, 0, 0))


## One wall from origin along u, cut into cells, with a round hole for each
## pipe that comes through it.
func _wall(k: MeshKit, origin: Vector3, u: Vector3, length: float, n: Vector3) -> void:
	var nu := int(round(length / CELL))
	var nv := int(round((WALL_TOP - WALL_BOTTOM) / CELL))
	# each hole: centre (s, y), radius, and the block of cells it takes over
	var holes: Array = []
	for i in world.pipes.size():
		var p: Dictionary = world.pipes[i]
		if (p["dir"] as Vector3).dot(n) < 0.99:
			continue
		var c: Vector3 = (p["mouth"] as Vector3) + Vector3(0, world.pipe_centre_y(i), 0)
		var s := (c - origin).dot(u)
		var r: float = p["radius"]
		var block := Rect2i(int(floor((s - r - 0.1) / CELL)), int(floor((c.y - r - 0.1 - WALL_BOTTOM) / CELL)), 0, 0)
		block.end = Vector2i(int(ceil((s + r + 0.1) / CELL)), int(ceil((c.y + r + 0.1 - WALL_BOTTOM) / CELL)))
		holes.append([Vector2(s, c.y), r, block])
	var at := func(s: float, y: float) -> Vector3:
		return origin + u * s + Vector3(0, y, 0)
	for j in nv:
		for i in nu:
			var taken := false
			for h: Array in holes:
				if (h[2] as Rect2i).has_point(Vector2i(i, j)):
					taken = true
			if taken:
				continue
			var s0 := i * CELL
			var y0 := WALL_BOTTOM + j * CELL
			k.face([at.call(s0, y0), at.call(s0 + CELL, y0), at.call(s0 + CELL, y0 + CELL), at.call(s0, y0 + CELL)], n)
	for h: Array in holes:
		_collar(k, h[0], h[1], h[2], at, n)


## Fills a block of wall cells round a circular hole, meeting the cells
## outside it corner for corner.
func _collar(k: MeshKit, centre: Vector2, r: float, block: Rect2i, at: Callable, n: Vector3) -> void:
	var ring: Array = []
	for i in PIPE_SEG:
		var a := TAU * i / PIPE_SEG
		ring.append([a, centre + Vector2(cos(a), sin(a)) * r])
	var edge: Array = []
	for i in range(block.position.x, block.end.x + 1):
		for j in range(block.position.y, block.end.y + 1):
			if i == block.position.x or i == block.end.x or j == block.position.y or j == block.end.y:
				var p := Vector2(i * CELL, WALL_BOTTOM + j * CELL)
				edge.append([fposmod((p - centre).angle(), TAU), p])
	edge.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var m := edge.size()
	var i2 := 0
	var j2 := 0
	while i2 < PIPE_SEG or j2 < m:
		var c0: Vector2 = ring[i2 % PIPE_SEG][1]
		var p0: Vector2 = edge[j2 % m][1]
		var next_c: float = float(ring[(i2 + 1) % PIPE_SEG][0]) + (TAU if i2 + 1 >= PIPE_SEG else 0.0)
		var next_p: float = float(edge[(j2 + 1) % m][0]) + (TAU if j2 + 1 >= m else 0.0)
		if j2 >= m or (i2 < PIPE_SEG and next_c <= next_p):
			var c1: Vector2 = ring[(i2 + 1) % PIPE_SEG][1]
			k.face([at.call(c0.x, c0.y), at.call(p0.x, p0.y), at.call(c1.x, c1.y)], n)
			i2 += 1
		else:
			var p1: Vector2 = edge[(j2 + 1) % m][1]
			k.face([at.call(c0.x, c0.y), at.call(p0.x, p0.y), at.call(p1.x, p1.y)], n)
			j2 += 1


## The bent ribs: each climbs its wall and leans in over the hall.
func _ribs(k: MeshKit) -> void:
	var hx := World.HALF_X
	var hz := World.HALF_Z
	k.paint(Color(0.74, 0.72, 0.66))
	for z: float in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		_rib(k, Vector3(-hx, 0, z), Vector3(1, 0, 0), 1.0)
	for x: float in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		_rib(k, Vector3(x, 0, hz), Vector3(0, 0, -1), 1.0)
	for x2: float in [-5.2, 5.65]:
		_rib(k, Vector3(x2, 0, -hz), Vector3(0, 0, 1), 0.8)
	_rib(k, Vector3(hx, 0, 1.9), Vector3(-1, 0, 0), 0.8)


func _rib(k: MeshKit, base: Vector3, inward: Vector3, width: float) -> void:
	var along := inward.cross(Vector3.UP)
	var frames: Array = []
	var steps := 9
	for i in steps + 1:
		var t := float(i) / steps
		var d := 0.15 + 10.5 * pow(1.0 - cos(t * PI * 0.5), 1.35)
		var y := -1.0 + 21.5 * sin(t * PI * 0.5)
		var c := base + inward * d + Vector3(0, y, 0)
		# the direction the rib is running here, and its inner face
		var t2 := minf(t + 0.02, 1.0)
		var t1 := maxf(t - 0.02, 0.0)
		var run := (inward * (10.5 * (pow(1.0 - cos(t2 * PI * 0.5), 1.35) - pow(1.0 - cos(t1 * PI * 0.5), 1.35)))
			+ Vector3(0, 21.5 * (sin(t2 * PI * 0.5) - sin(t1 * PI * 0.5)), 0)).normalized()
		var face_in := along.cross(run).normalized()
		if face_in.dot(inward) < 0.0 and t < 0.5:
			face_in = -face_in
		var depth := lerpf(1.7, 1.0, t)
		var half_w := width * lerpf(0.75, 0.5, t)
		frames.append([c + face_in * depth * 0.5 - along * half_w, c + face_in * depth * 0.5 + along * half_w,
			c - face_in * depth * 0.5 + along * half_w, c - face_in * depth * 0.5 - along * half_w, face_in, along])
	for i in steps:
		var a: Array = frames[i]
		var b: Array = frames[i + 1]
		k.face([a[0], a[1], b[1], b[0]], a[4])
		k.face([a[1], a[2], b[2], b[1]], a[5])
		k.face([a[3], a[0], b[0], b[3]], -(a[5] as Vector3))


# ------------------------------------------------------------------- pipes

func _pipes(k: MeshKit) -> void:
	for i in world.pipes.size():
		var p: Dictionary = world.pipes[i]
		var dir: Vector3 = p["dir"]
		var r: float = p["radius"]
		var c: Vector3 = (p["mouth"] as Vector3) + Vector3(0, world.pipe_centre_y(i), 0)
		k.paint(Color(0.95, 0.9, 0.84))
		k.bore(c + dir * 0.6, c - dir * World.PIPE_LENGTH, r, PIPE_SEG, 7, 0.05)
		# the lip that stands out of the wall, and the flange bolted to it
		k.paint(Color(1.0, 0.94, 0.86))
		k.ring(c - dir * 0.1, c + dir * 0.6, r + 0.42, r, PIPE_SEG)
		k.paint(Color(0.8, 0.74, 0.66))
		k.ring(c - dir * 0.05, c + dir * 0.28, r + 0.85, r + 0.4, PIPE_SEG)
		var side := dir.cross(Vector3.UP).normalized()
		for b in 16:
			var a := TAU * (b + 0.5) / 16.0
			var o := c + (side * cos(a) + Vector3.UP * sin(a)) * (r + 0.63) + dir * 0.34
			if o.y < -0.4:
				continue
			k.paint(Color(0.5, 0.42, 0.36))
			k.box(o, Vector3(0.24, 0.24, 0.24))
		# the dark at the far end
		k.paint(Color(0.05, 0.04, 0.04, 0.05))
		var e := c - dir * (World.PIPE_LENGTH - 0.05)
		var s2 := side * (r + 0.2)
		var u2 := Vector3.UP * (r + 0.2)
		k.face([e - s2 - u2, e + s2 - u2, e + s2 + u2, e - s2 + u2], dir)


# ------------------------------------------------------------------ wrecks

func _wreck(wr: Dictionary, kr: MeshKit, kp: MeshKit) -> void:
	var pos: Vector2 = wr["pos"]
	var half: Vector2 = wr["half"]
	var h: float = wr["height"]
	var t := Transform3D(Basis(Vector3.UP, float(wr["yaw"])), Vector3(pos.x, 0, pos.y))
	kr.push(t)
	kp.push(t)
	var green := Color(0.40, 0.47, 0.34)
	var soot := Color(0.26, 0.25, 0.23)
	var umber := Color(0.62, 0.48, 0.34)
	var yellow := Color(0.72, 0.58, 0.2)
	match int(wr["kind"]):
		0:
			# a boiler on its side, split open at one end
			kr.paint(Color(0.9, 0.82, 0.74))
			kr.tube(Vector3(-half.x + 0.15, 1.1, 0), Vector3(half.x - 0.5, 1.1, 0), 1.22, 1.22, 14)
			kr.paint(Color(0.7, 0.6, 0.5))
			kr.tube(Vector3(half.x - 0.5, 1.1, 0), Vector3(half.x - 0.05, 1.1, 0), 1.22, 0.7, 14)
			for x: float in [-1.5, 0.0, 1.3]:
				kr.paint(Color(0.55, 0.47, 0.4))
				kr.tube(Vector3(x - 0.09, 1.1, 0), Vector3(x + 0.09, 1.1, 0), 1.3, 1.3, 14)
			kp.paint(soot)
			kp.box(Vector3(-1.3, 0.1, 0), Vector3(0.7, 1.2, half.y * 2.0))
			kp.box(Vector3(1.0, 0.1, 0), Vector3(0.7, 1.2, half.y * 2.0))
			kp.paint(green)
			kp.slab(Vector3(-0.3, 2.3, 0.1), Vector3(1.5, 0.4, 0.9), 0, 0.1)
			kr.paint(Color(0.6, 0.5, 0.42))
			kr.hose([Vector3(-1.9, 2.2, 0.3), Vector3(-1.9, 2.45, 0.3), Vector3(-0.9, 2.45, 0.3)], 0.13)
		1:
			# a generator block with its stack
			kp.paint(soot)
			kp.box(Vector3(0, 0.05, 0), Vector3(half.x * 2.0, 0.9, half.y * 2.0))
			kp.paint(green)
			kp.slab(Vector3(0, 1.55, 0), Vector3(2.8, 2.2, 2.8), 1, 0.3)
			kp.paint(Color(0.3, 0.34, 0.27))
			kp.box(Vector3(0, 2.75, -0.2), Vector3(2.2, 0.3, 1.9))
			kp.paint(yellow)
			kp.box(Vector3(0, 1.0, 1.43), Vector3(2.2, 0.18, 0.08))
			kr.paint(Color(0.8, 0.72, 0.64))
			kr.tube(Vector3(0.7, 2.6, 0.7), Vector3(0.7, h, 0.7), 0.42, 0.36, 10)
			kr.tube(Vector3(-1.5, 0.5, -0.6), Vector3(-1.5, 2.3, -0.6), 0.2, 0.2, 8)
			kr.hose([Vector3(-1.5, 2.3, -0.6), Vector3(-1.2, 2.6, -0.6), Vector3(-0.6, 2.6, -0.6)], 0.2, 8)
		2:
			# a fallen gantry beam and its cable drum
			kp.paint(yellow)
			kp.push(kp.at(Vector3(-0.3, 0.75, 0), Vector3(0, 0, 7)))
			kp.slab(Vector3.ZERO, Vector3(4.6, 0.9, 1.0), 0, 0.16)
			kp.paint(soot)
			for x2: float in [-1.7, -0.6, 0.5, 1.6]:
				kp.box(Vector3(x2, 0, 0), Vector3(0.14, 1.0, 1.1))
			kp.pop()
			kr.paint(Color(0.78, 0.68, 0.58))
			kr.tube(Vector3(1.9, 0.75, -half.y + 0.05), Vector3(1.9, 0.75, half.y - 0.05), 0.92, 0.92, 12)
			kr.paint(Color(0.4, 0.36, 0.32))
			kr.tube(Vector3(1.9, 0.75, -0.6), Vector3(1.9, 0.75, 0.6), 0.6, 0.6, 12)
			kp.paint(soot)
			kp.box(Vector3(-2.2, 0.05, 0), Vector3(0.9, 0.9, half.y * 2.0))
		3:
			# a dead tracked loader: two tracks, a cab, a raised arm
			kp.paint(soot)
			kp.slab(Vector3(-1.25, 0.35, 0), Vector3(1.0, 1.5, half.y * 2.0 - 0.3), 2, 0.3)
			kp.slab(Vector3(1.25, 0.35, 0), Vector3(1.0, 1.5, half.y * 2.0 - 0.3), 2, 0.3)
			kp.paint(green)
			kp.box(Vector3(0, 1.2, 0.2), Vector3(2.3, 0.7, 3.8))
			kp.slab(Vector3(0, 2.1, 0.9), Vector3(2.1, 1.3, 1.9), 0, 0.3)
			kp.paint(Color(0.07, 0.08, 0.08))
			kp.box(Vector3(0, 2.2, -0.08), Vector3(1.7, 0.7, 0.06))
			kp.paint(yellow)
			kp.push(kp.at(Vector3(0, 1.9, -1.4), Vector3(28, 0, 0)))
			kp.slab(Vector3(0, 0, 0), Vector3(0.6, 0.6, 2.4), 2, 0.12)
			kp.pop()
			kr.paint(Color(0.7, 0.6, 0.5))
			kr.tube(Vector3(0.85, 1.5, 1.6), Vector3(0.85, h, 1.6), 0.16, 0.14, 8)
	kr.pop()
	kp.pop()


# ------------------------------------------------------------------- water

func _water() -> void:
	var k := MeshKit.new()
	var x0 := -World.HALF_X
	var z0 := -World.HALF_Z - World.PIPE_LENGTH
	var w := World.HALF_X * 2.0 + World.PIPE_LENGTH
	var d := World.HALF_Z * 2.0 + World.PIPE_LENGTH
	k.grid(Vector3(x0, 0, z0), Vector3(0, 0, d), Vector3(w, 0, 0), int(d / CELL), int(w / CELL))
	var mi := MeshInstance3D.new()
	mi.mesh = k.build()
	water = ShaderMaterial.new()
	water.shader = Shaders.water()
	water.set_shader_parameter(&"noise", Tex.of("noise"))
	mi.material_override = water
	add_child(mi)
	tris += k.tri_count()
