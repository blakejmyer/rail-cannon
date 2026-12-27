class_name Fx
extends Node3D
## Everything that glows, smokes or splashes: sparks, steam, muzzle flare,
## ripples, the glowing scars the beam leaves, the beam itself and the
## pieces that fall off robots. Particles are simple points moved here and
## drawn as three MultiMeshes (glow, smoke, flat marks), so the whole lot
## costs three draw calls.

const FRAME_GLOW := 0
const FRAME_SPARK := 1
const FRAME_SMOKE := 2
const FRAME_STEAM := 3
const FRAME_RING := 4
const FRAME_SCORCH := 5
const FRAME_STREAK := 6
const FRAME_FLARE := 7
const FRAME_WISP := 8
const FRAME_SHAFT := 9
const FRAME_DROPS := 10
const FRAME_CHIP := 11
const FRAME_HALO := 12
const FRAME_HAZE := 13
const FRAME_ARC := 14
const BOUNDS := AABB(Vector3(-70, -25, -70), Vector3(140, 60, 140))


## A pool of moving sprites.
class Pool:
	var cap := 0
	var n := 0
	var pos := PackedVector3Array()
	var vel := PackedVector3Array()
	var life := PackedFloat32Array()
	var life0 := PackedFloat32Array()
	var size0 := PackedFloat32Array()
	var size1 := PackedFloat32Array()
	var grav := PackedFloat32Array()
	var drag := PackedFloat32Array()
	var spin := PackedFloat32Array()
	var frame := PackedFloat32Array()
	var streak := PackedFloat32Array()
	var col := PackedColorArray()
	var buf := PackedFloat32Array()
	var mm := MultiMesh.new()
	var additive := true
	## Sprites that last one frame: eyes, flares, anything placed each frame.
	var now: Array = []

	func _init(capacity: int, add: bool) -> void:
		cap = capacity
		additive = add
		pos.resize(cap)
		vel.resize(cap)
		life.resize(cap)
		life0.resize(cap)
		size0.resize(cap)
		size1.resize(cap)
		grav.resize(cap)
		drag.resize(cap)
		spin.resize(cap)
		frame.resize(cap)
		streak.resize(cap)
		col.resize(cap)
		buf.resize(cap * 20)
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		var q := QuadMesh.new()
		q.size = Vector2.ONE
		mm.mesh = q
		mm.instance_count = cap
		mm.visible_instance_count = 0

	func add(p: Vector3, v: Vector3, c: Color, r0: float, r1: float, seconds: float, f: int, gravity := 0.0, air := 0.0,
			as_streak := 0.0) -> void:
		var i := n
		if n >= cap - 24:
			# full: write over a random old one rather than drop the new one
			i = randi() % maxi(n, 1)
		else:
			n += 1
		pos[i] = p
		vel[i] = v
		col[i] = c
		size0[i] = r0
		size1[i] = r1
		life[i] = seconds
		life0[i] = seconds
		frame[i] = f
		grav[i] = gravity
		drag[i] = air
		spin[i] = randf() * TAU
		streak[i] = as_streak

	func step(dt: float) -> void:
		var i := 0
		while i < n:
			life[i] -= dt
			if life[i] <= 0.0 or (streak[i] > 0.0 and pos[i].y < -0.02):
				n -= 1
				pos[i] = pos[n]
				vel[i] = vel[n]
				col[i] = col[n]
				size0[i] = size0[n]
				size1[i] = size1[n]
				life[i] = life[n]
				life0[i] = life0[n]
				frame[i] = frame[n]
				grav[i] = grav[n]
				drag[i] = drag[n]
				spin[i] = spin[n]
				streak[i] = streak[n]
				continue
			var v := vel[i]
			v.y -= grav[i] * dt
			v *= maxf(1.0 - drag[i] * dt, 0.0)
			vel[i] = v
			pos[i] += v * dt
			i += 1

	func write() -> void:
		var o := 0
		for i in n:
			var k := 1.0 - life[i] / life0[i]
			var r := lerpf(size0[i], size1[i], k)
			var c := col[i]
			var a := c.a * ((1.0 - k) * (1.0 - k) if additive else minf(k * 7.0, 1.0) * (1.0 - k))
			var p := pos[i]
			var bx := Vector3(r, 0, 0)
			var by := 0.0
			if streak[i] > 0.0:
				var v := vel[i]
				var sp := v.length()
				bx = v / maxf(sp, 0.001) * clampf(sp * streak[i], r, r * 14.0)
				by = r
			o = _put(o, p, bx, by, c, a, frame[i], spin[i] + k * 0.8, 1.0 if streak[i] > 0.0 else 0.0)
		var total := n
		for s: Array in now:
			if total >= cap:
				break
			o = _put(o, s[0], Vector3(s[1], 0, 0), 0.0, s[2], (s[2] as Color).a, s[3], s[4], 0.0)
			total += 1
		now.clear()
		mm.visible_instance_count = total
		if total > 0:
			mm.buffer = buf

	func _put(o: int, p: Vector3, bx: Vector3, by: float, c: Color, a: float, f: float, sp: float, kind: float) -> int:
		buf[o] = bx.x
		buf[o + 1] = 0.0
		buf[o + 2] = 0.0
		buf[o + 3] = p.x
		buf[o + 4] = bx.y
		buf[o + 5] = by
		buf[o + 6] = 0.0
		buf[o + 7] = p.y
		buf[o + 8] = bx.z
		buf[o + 9] = 0.0
		buf[o + 10] = 0.0
		buf[o + 11] = p.z
		buf[o + 12] = c.r
		buf[o + 13] = c.g
		buf[o + 14] = c.b
		buf[o + 15] = a
		buf[o + 16] = f
		buf[o + 17] = sp
		buf[o + 18] = 0.0
		buf[o + 19] = kind
		return o + 20


var glows := Pool.new(420, true)
var smokes := Pool.new(200, false)
## Flat marks: {basis, origin, life, life0, r0, r1, color, frame, kind}
var marks: Array[Dictionary] = []
var _marks_mm := MultiMesh.new()
var _marks_buf := PackedFloat32Array()
var _beam: MeshInstance3D
var _beam_mat: ShaderMaterial
var _beam_power := 0.0
var _beam_fade := 4.0
var _debris: Array[Dictionary] = []
var _emitters: Array[Dictionary] = []
var _last_scar := Vector3(999, 999, 999)
var _drip := 0.0
var rng := RandomNumberGenerator.new()
const MARK_CAP := 110


func _ready() -> void:
	rng.seed = 12345
	_host(glows.mm, Shaders.sprites(true))
	_host(smokes.mm, Shaders.sprites(false))
	_marks_mm.transform_format = MultiMesh.TRANSFORM_3D
	_marks_mm.use_colors = true
	_marks_mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 2.0
	_marks_mm.mesh = q
	_marks_mm.instance_count = MARK_CAP
	_marks_mm.visible_instance_count = 0
	_marks_buf.resize(MARK_CAP * 20)
	_host(_marks_mm, Shaders.decals())
	# the beam: a strip the shader stretches from muzzle to target
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	var seg := 12
	for i in seg + 1:
		v.append(Vector3(float(i) / seg, -0.5, 0))
		v.append(Vector3(float(i) / seg, 0.5, 0))
	for i in seg:
		idx.append_array([i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 1, i * 2 + 3, i * 2 + 2])
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_beam = MeshInstance3D.new()
	_beam.mesh = m
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = Shaders.beam()
	_beam_mat.set_shader_parameter(&"noise", Tex.of("noise"))
	_beam.material_override = _beam_mat
	_beam.custom_aabb = BOUNDS
	_beam.visible = false
	add_child(_beam)
	for s in RoomView.SHAFTS:
		for turn: float in [0.4, 1.97]:
			var b := Basis(Vector3.UP, turn) * Basis(Vector3(s.z * 1.5, 0, 0), Vector3(0, 11.0, 0), Vector3(0, 0, 1))
			marks.append({"basis": b, "origin": Vector3(s.x, 11.0, s.y), "life": 1.0, "life0": 1.0, "r0": 1.0, "r1": 1.0,
				"color": Color(0.5, 0.46, 0.36, 0.2), "frame": FRAME_SHAFT, "kind": "fixed"})


func _host(mm: MultiMesh, shader: Shader) -> void:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter(&"atlas", Tex.of("fx"))
	mi.material_override = mat
	mi.custom_aabb = BOUNDS
	add_child(mi)


func clear() -> void:
	glows.n = 0
	smokes.n = 0
	marks = marks.filter(func(m: Dictionary) -> bool: return m["kind"] == "fixed")
	for d in _debris:
		(d["node"] as Node3D).queue_free()
	_debris.clear()
	_emitters.clear()
	_beam.visible = false
	_beam_power = 0.0


# ----------------------------------------------------------------- makers

func rand_dir() -> Vector3:
	var z := rng.randf_range(-1.0, 1.0)
	var a := rng.randf() * TAU
	var r := sqrt(1.0 - z * z)
	return Vector3(r * cos(a), z, r * sin(a))


## A sprite that lasts this frame only.
func glow(p: Vector3, radius: float, c: Color, f := FRAME_GLOW, turn := 0.0) -> void:
	glows.now.append([p, radius, c, f, turn])


func sparks(p: Vector3, dir: Vector3, count: int, c: Color, speed := 6.0, spread := 0.8, seconds := 0.55, size := 0.03) -> void:
	for i in count:
		var v := (dir + rand_dir() * spread).normalized() * speed * rng.randf_range(0.35, 1.0)
		glows.add(p, v, c, size, size * 0.4, seconds * rng.randf_range(0.5, 1.0), FRAME_STREAK, 9.0, 0.8, 0.035)


func flash(p: Vector3, radius: float, c: Color, seconds := 0.12, f := FRAME_FLARE) -> void:
	glows.add(p, Vector3.ZERO, c, radius, radius * 1.6, seconds, f)


func puff(p: Vector3, v: Vector3, r0: float, r1: float, seconds: float, c: Color, f := FRAME_SMOKE, air := 1.2) -> void:
	smokes.add(p, v, c, r0, r1, seconds, f, -0.25, air)


func ripple(p: Vector3, radius: float, seconds := 1.3, strength := 0.5) -> void:
	_mark({"basis": Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), "origin": Vector3(p.x, 0.012, p.z), "life": seconds,
		"life0": seconds, "r0": radius * 0.15, "r1": radius, "color": Color(0.75, 0.72, 0.62, strength), "frame": FRAME_RING, "kind": "ripple"})


func splash(p: Vector3, size := 1.0) -> void:
	ripple(p, 0.9 * size, 1.1, 0.5)
	ripple(p, 1.7 * size, 1.7, 0.28)
	for i in int(3 * size) + 2:
		var v := Vector3(rng.randf_range(-1, 1), rng.randf_range(1.6, 3.2), rng.randf_range(-1, 1)) * size
		glows.add(Vector3(p.x, 0.05, p.z), v, Color(0.5, 0.48, 0.4, 0.5), 0.16 * size, 0.3 * size, 0.5, FRAME_DROPS, 8.0, 0.3)


## A glowing mark where the beam touched a surface. It cools over six seconds.
func scar(p: Vector3, normal: Vector3, radius: float) -> void:
	if p.distance_to(_last_scar) < radius * 0.6:
		return
	_last_scar = p
	var z := normal.normalized()
	var x := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	_mark({"basis": Basis(x, z.cross(x), z).rotated(z, rng.randf() * TAU), "origin": p + z * 0.03, "life": 6.0, "life0": 6.0,
		"r0": radius, "r1": radius * 0.85, "color": Color(1, 1, 1, 1), "frame": FRAME_SCORCH, "kind": "scar"})


func _mark(m: Dictionary) -> void:
	if marks.size() >= MARK_CAP:
		for i in marks.size():
			if marks[i]["kind"] != "fixed":
				marks.remove_at(i)
				break
	marks.append(m)


## The hottest scar still glowing: {pos, heat} or {}.
func hot_spot() -> Dictionary:
	var best := {}
	var top := 0.25
	for m in marks:
		if m["kind"] == "scar":
			var h: float = float(m["life"]) / float(m["life0"])
			if h > top:
				top = h
				best = {"pos": m["origin"], "heat": h}
	return best


func beam(from: Vector3, to: Vector3, stage: int) -> void:
	_beam.visible = true
	_beam_power = [1.4, 1.7, 2.3][stage - 1]
	_beam_fade = [9.0, 6.0, 4.0][stage - 1]
	_beam_mat.set_shader_parameter(&"from", from)
	_beam_mat.set_shader_parameter(&"to", to)
	_beam_mat.set_shader_parameter(&"width", [0.26, 0.42, 0.95][stage - 1])
	_beam_mat.set_shader_parameter(&"core", [0.22, 0.26, 0.34][stage - 1])
	_beam_mat.set_shader_parameter(&"color", CannonView.STAGE_COLORS[stage - 1].lerp(Color(1.0, 0.45, 0.1), 0.4 if stage == 3 else 0.0))


## A piece that has come off a robot: it tumbles, lands and stays.
func debris(mesh: Mesh, lit: Lit, at: Transform3D, v: Vector3, rest_height := 0.12) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	lit.dress(mi, 8.0)
	add_child(mi)
	mi.global_transform = at
	_debris.append({"node": mi, "vel": v, "spin": rand_dir() * rng.randf_range(3.0, 7.0), "rest": rest_height, "down": false, "t": 0.0})


## Smoke or sparks that keep coming from one place for a while.
func emitter(kind: String, at: Callable, seconds: float, rate: float) -> void:
	_emitters.append({"kind": kind, "at": at, "left": seconds, "rate": rate, "acc": 0.0})


# ------------------------------------------------------------------- frame

func step(dt: float, focus: Vector3) -> void:
	glows.step(dt)
	smokes.step(dt)
	# the beam fades once the cannon stops feeding it
	if _beam.visible:
		_beam_mat.set_shader_parameter(&"power", _beam_power)
		_beam_power -= dt * _beam_fade * maxf(_beam_power, 0.3)
		if _beam_power <= 0.02:
			_beam.visible = false
	for e in _emitters:
		e["left"] -= dt
		e["acc"] += dt * float(e["rate"])
		while e["acc"] >= 1.0:
			e["acc"] -= 1.0
			var p: Vector3 = (e["at"] as Callable).call()
			if e["kind"] == "smoke":
				puff(p, Vector3(rng.randf_range(-0.2, 0.2), 1.1, rng.randf_range(-0.2, 0.2)), 0.25, 1.1, 2.6, Color(0.08, 0.075, 0.07, 0.6))
			else:
				sparks(p, Vector3.UP, 2, Color(1.0, 0.6, 0.2, 1.0), 3.0, 1.0, 0.4)
	_emitters = _emitters.filter(func(e2: Dictionary) -> bool: return e2["left"] > 0.0)
	for d in _debris:
		if d["down"]:
			continue
		var node: Node3D = d["node"]
		var v: Vector3 = d["vel"]
		v.y -= 9.8 * dt
		d["vel"] = v
		d["t"] += dt
		node.position += v * dt
		var sp: Vector3 = d["spin"]
		node.rotate(sp.normalized(), sp.length() * dt)
		if node.position.y <= float(d["rest"]) and v.y < 0.0:
			splash(node.position, 1.3)
			if absf(v.y) > 2.5 and d["t"] < 3.0:
				d["vel"] = Vector3(v.x * 0.4, -v.y * 0.28, v.z * 0.4)
				d["spin"] = sp * 0.4
				node.position.y = float(d["rest"])
			else:
				d["down"] = true
				node.position.y = float(d["rest"])
	# drips from the roof, so the water is never quite still
	_drip -= dt
	if _drip <= 0.0:
		_drip = rng.randf_range(0.5, 1.4)
		var p2 := focus + Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-9, 9))
		if absf(p2.x) < World.HALF_X - 1.0 and absf(p2.z) < World.HALF_Z - 1.0:
			ripple(p2, rng.randf_range(0.5, 1.0), 1.6, 0.3)
	glows.write()
	smokes.write()
	_write_marks(dt)


func _write_marks(dt: float) -> void:
	var o := 0
	var i := 0
	while i < marks.size():
		var m := marks[i]
		var c: Color = m["color"]
		var r: float = m["r0"]
		if m["kind"] != "fixed":
			m["life"] -= dt
			if m["life"] <= 0.0:
				marks.remove_at(i)
				continue
			var k := 1.0 - float(m["life"]) / float(m["life0"])
			r = lerpf(m["r0"], m["r1"], sqrt(k) if m["kind"] == "ripple" else k)
			if m["kind"] == "ripple":
				c.a *= (1.0 - k) * (1.0 - k)
			else:
				# white hot, then orange, then a dull red that dies away
				var heat := 1.0 - k
				c = Color(1.0, 0.25, 0.04).lerp(Color(1.0, 0.62, 0.2), smoothstep(0.45, 0.8, heat)).lerp(Color(1.0, 0.95, 0.85),
					smoothstep(0.88, 1.0, heat))
				c.a = heat * heat * 1.3 + smoothstep(0.9, 1.0, heat)
		var b: Basis = m["basis"]
		var p: Vector3 = m["origin"]
		_marks_buf[o] = b.x.x * r
		_marks_buf[o + 1] = b.y.x * r
		_marks_buf[o + 2] = b.z.x
		_marks_buf[o + 3] = p.x
		_marks_buf[o + 4] = b.x.y * r
		_marks_buf[o + 5] = b.y.y * r
		_marks_buf[o + 6] = b.z.y
		_marks_buf[o + 7] = p.y
		_marks_buf[o + 8] = b.x.z * r
		_marks_buf[o + 9] = b.y.z * r
		_marks_buf[o + 10] = b.z.z
		_marks_buf[o + 11] = p.z
		_marks_buf[o + 12] = c.r
		_marks_buf[o + 13] = c.g
		_marks_buf[o + 14] = c.b
		_marks_buf[o + 15] = c.a
		_marks_buf[o + 16] = m["frame"]
		o += 20
		i += 1
	_marks_mm.visible_instance_count = marks.size()
	if marks.size() > 0:
		_marks_mm.buffer = _marks_buf
