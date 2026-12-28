class_name CannonView
extends Node3D
## The rail cannon: the converted sculpt in three pieces. The body; the hatch
## on its top rail, which slides back and forward as each round seats; and the
## cassette under the hatch, which comes out and goes back in for a reload.
##
## Its origin is the grip, it points along -Z, and the rules' muzzle and mount
## are the model's own sockets, so what is drawn is what is tested.

## How far the hatch travels for one round: about 12% of its track.
const SLIDE := 0.057
## How far it opens for a reload.
const OPEN := 0.3
const HOT := Color(1.0, 0.62, 0.22)
const WHITE_HOT := Color(1.0, 0.92, 0.78)
const READY := Color(0.35, 0.95, 0.75)
const EMPTY := Color(1.0, 0.16, 0.08)

var look: Lit
var tris := 0
var sockets := {}
## 0 to 1 while a reload has the cannon swung across her chest.
var across := 0.0

var _body: MeshInstance3D
var _hatch: MeshInstance3D
var _cassette: MeshInstance3D
var _latch := 0.0
var _t := 0.0
var _bore := Vector3.ZERO


func _ready() -> void:
	look = Lit.new("cannon")
	look.put(&"wrap", 0.3)
	look.put(&"gain", 1.3)
	_body = _piece("body")
	_hatch = _piece("hatch")
	_cassette = _piece("cassette")
	var info: Dictionary = _body.mesh.get_meta(&"info")
	for k: String in info["sockets"]:
		var a: Array = info["sockets"][k]
		sockets[k] = Vector3(a[0], a[1], a[2])
	_bore = Vector3(0, (sockets["muzzle"] as Vector3).y, 0)


func _piece(part: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = load("res://assets/models/cannon_%s.res" % part)
	look.dress(mi, 4.0)
	add_child(mi)
	tris += (mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return mi


func latch() -> void:
	_latch = 1.0


## Seconds since the last shot, or a long time if there has been none.
static func shot_age(sim: Sim) -> float:
	return sim.time - sim.last_shot_t if sim.shots > 0 else 99.0


## How far the cannon has kicked, 0 to 1: up over the first 55 ms, back by 220.
static func kick_k(sim: Sim) -> float:
	var age := shot_age(sim)
	if age < sim.T.recoil_rise:
		return age / maxf(sim.T.recoil_rise, 0.001)
	return clampf(1.0 - (age - sim.T.recoil_rise) / 0.165, 0.0, 1.0)


## Places the cannon and moves its parts from the rules. bob is her body's
## rise and fall; reload_at is where the cannon goes while she reloads it.
func sync(sim: Sim, dt: float, bob: Vector3, reload_at: Transform3D) -> void:
	_t += dt
	_latch = maxf(_latch - dt * 5.0, 0.0)
	var T := sim.T
	var age := shot_age(sim)
	var kick := kick_k(sim)
	var dir := Sim.dir_of(sim.turret_yaw, sim.cannon_pitch + deg_to_rad(T.kick) * kick)
	# the model turns about the back of its bore, where the rules hold it
	var held := Transform3D().looking_at(dir, Vector3.UP)
	held.origin = sim.mount() + bob - held.basis * _bore - dir * T.stock_travel * kick
	var reloading := sim.wstate == Sim.Weapon.RELOADING
	var k := sim.reload_k()
	var want := 0.0
	if reloading:
		want = smoothstep(0.0, 0.14, k) * (1.0 - smoothstep(0.86, 1.0, k))
	across = want if reloading else move_toward(across, 0.0, dt * 6.0)
	global_transform = held.interpolate_with(reload_at, across)

	# the hatch: back and forward for each round, wide open for a reload
	var s := T.cycle / 0.85
	var slide := 0.0
	if age < T.cycle:
		slide = SLIDE * smoothstep(0.22 * s, 0.52 * s, age) * (1.0 - smoothstep(0.52 * s, 0.76 * s, age))
	if reloading:
		slide = maxf(slide, OPEN * smoothstep(0.1, 0.22, k) * (1.0 - smoothstep(0.74, 0.86, k)))
	_hatch.position = Vector3(0, 0, slide)

	# the cassette: the spent one is lifted out, the fresh one goes in at 70%
	_cassette.visible = true
	_cassette.position = Vector3.ZERO
	if reloading:
		var out := smoothstep(0.22, 0.36, k)
		var back := smoothstep(0.52, T.reload_transfer, k)
		var gone := out * (1.0 - back)
		_cassette.position = Vector3(-0.16 * gone, 0.14 * sin(minf(out, back + (1.0 - out)) * PI * 0.5) * gone + 0.1 * gone, 0.05 * gone)
		_cassette.visible = k < 0.4 or k > 0.48

	# lights: the seam along the hatch burns after a shot and cools as the round seats
	var seam := 0.0
	var seam_col := HOT
	if age < T.cycle:
		seam = smoothstep(0.0, 0.055, age) * (1.0 - smoothstep(0.3 * s, 0.8 * s, age)) * 2.2
		seam_col = WHITE_HOT.lerp(HOT, smoothstep(0.05, 0.3, age))
	if _latch > 0.0:
		seam = maxf(seam, _latch * 1.6)
		seam_col = seam_col.lerp(READY, _latch)
	look.set_glow(1, seam_col, seam + 0.12)
	# the cassette shows how many rounds it holds
	var full := float(sim.mag) / maxf(float(T.mag_size), 1.0)
	if sim.mag <= 0:
		look.set_glow(2, EMPTY, 0.7 + 0.5 * sin(_t * 9.0))
	else:
		look.set_glow(2, READY.lerp(HOT, 1.0 - full), 0.35 + 0.65 * full)
	look.push_glow()


func socket_world(name: String) -> Vector3:
	return global_transform * (sockets[name] as Vector3)


func muzzle_world() -> Vector3:
	return socket_world("muzzle")


## Where her right hand closes on the grip.
func grip_world() -> Vector3:
	return global_transform.origin


## Where her left hand works during a reload: on the cassette while it is out,
## otherwise on the rail over it.
func cassette_world() -> Vector3:
	return _cassette.global_transform * ((sockets["rail"] as Vector3) + Vector3(0, 0.015, 0.12))
