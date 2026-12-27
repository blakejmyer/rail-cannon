class_name CannonView
extends Node3D
## The laser cannon: a slab-sided housing, three coils in an open frame and a
## hazard-striped muzzle. It tells its own state: the coils light one by one
## as the charge builds, the fins at the back glow with heat and a strip of
## cells along the top fills as the heat climbs.
##
## Built pointing along -Z from the harness point at its origin, +Y up.

const STAGE_COLORS: Array[Color] = [Color(1.0, 0.58, 0.16), Color(1.0, 0.40, 0.10), Color(1.0, 0.93, 0.80)]
const HEAT_COLD := Color(0.35, 0.06, 0.02)
const HEAT_HOT := Color(1.0, 0.42, 0.08)

## Grip points in the cannon's own space: where her wrists go.
const GRIP_RIGHT := Vector3(0.0, 0.2, 0.2)
const GRIP_LEFT := Vector3(-0.36, 0.17, -0.13)
const MUZZLE := Vector3(0, 0, -1.32)
## Where the steam comes out when it vents: both sides of the rear block.
const VENTS: Array[Vector3] = [Vector3(0.16, 0.02, 0.36), Vector3(-0.16, 0.02, 0.36)]

var lit: Lit
var tris := 0
var _recoil := 0.0
var _kick := 0.0
var _coil: Array[float] = [0.0, 0.0, 0.0]
var _flash := 0.0
var _t := 0.0


func _ready() -> void:
	lit = Lit.new("plate")
	var k := MeshKit.new()
	k.uv_scale = 1.6
	k.shade = 0.35
	_build(k)
	var mi := MeshInstance3D.new()
	mi.mesh = k.build()
	lit.dress(mi)
	add_child(mi)
	tris = k.tri_count()


func _build(k: MeshKit) -> void:
	var metal := Color(0.36, 0.38, 0.41)
	var dark := Color(0.16, 0.17, 0.18)
	var yellow := Color(0.92, 0.7, 0.1)
	# the housing and the heavier block behind it
	k.paint(metal)
	k.slab(Vector3(0, 0, 0.0), Vector3(0.22, 0.28, 0.9), 2, 0.05)
	k.paint(Color(0.25, 0.26, 0.28))
	k.slab(Vector3(0, -0.01, 0.37), Vector3(0.27, 0.32, 0.24), 2, 0.06)
	# cooling fins down both sides of the rear block: they glow with heat
	for s: float in [-1.0, 1.0]:
		for i in 5:
			k.paint(Color(0.3, 0.3, 0.3), 6)
			k.box(Vector3(s * 0.15, -0.09 + i * 0.045, 0.37), Vector3(0.05, 0.016, 0.2))
	# the sighting window: a slot in the top that shows the charge inside
	k.paint(Color(0.05, 0.05, 0.05))
	k.box(Vector3(0, 0.135, -0.24), Vector3(0.12, 0.02, 0.26))
	k.paint(Color(0.1, 0.1, 0.1), 4)
	k.box(Vector3(0, 0.142, -0.24), Vector3(0.08, 0.012, 0.21))
	# the heat strip: cells along the top and down the right side
	for i in 10:
		var z := 0.27 - i * 0.034
		k.paint(Color(0.08, 0.08, 0.08), 5, (i + 0.5) / 10.0)
		k.box(Vector3(0.062, 0.141, z), Vector3(0.034, 0.008, 0.024))
		k.box(Vector3(0.111, 0.04, z), Vector3(0.008, 0.05, 0.024))
	# the panel at the back, facing her: a status lamp, one light for each
	# stage of charge and a row of heat cells
	k.paint(Color(0.05, 0.05, 0.05))
	k.box(Vector3(0.0, 0.01, 0.492), Vector3(0.23, 0.235, 0.008))
	k.paint(Color(0.1, 0.1, 0.1), 7)
	k.box(Vector3(0.0, 0.095, 0.497), Vector3(0.07, 0.03, 0.008))
	for i in 3:
		k.paint(Color(0.16, 0.12, 0.1), i + 1)
		k.box(Vector3(-0.068 + i * 0.068, 0.03, 0.497), Vector3(0.052, 0.045, 0.008))
	for i in 8:
		k.paint(Color(0.08, 0.08, 0.08), 5, (i + 0.5) / 8.0)
		k.box(Vector3(-0.091 + i * 0.026, -0.055, 0.497), Vector3(0.02, 0.05, 0.008))
	# the open frame that carries the coils
	k.paint(metal)
	k.slab(Vector3(0, 0.105, -0.75), Vector3(0.14, 0.05, 0.62), 2, 0.015)
	k.slab(Vector3(0, -0.105, -0.75), Vector3(0.14, 0.05, 0.62), 2, 0.015)
	k.paint(dark)
	k.tube(Vector3(0, 0, -0.45), Vector3(0, 0, -1.06), 0.042, 0.042, 8, false, false)
	for i in 3:
		var z2 := -0.56 - i * 0.17
		k.paint(Color(0.22, 0.16, 0.12), i + 1)
		k.tube(Vector3(0, 0, z2 + 0.045), Vector3(0, 0, z2 - 0.045), 0.082, 0.082, 10)
		k.paint(dark)
		k.box(Vector3(0, 0, z2 + 0.062), Vector3(0.2, 0.2, 0.016))
	# the muzzle block, hazard striped
	k.paint(yellow)
	k.slab(Vector3(0, 0, -1.19), Vector3(0.25, 0.27, 0.27), 2, 0.05)
	k.paint(Color(0.07, 0.07, 0.07))
	for s2: float in [-1.0, 1.0]:
		for i in 3:
			var z3 := -1.09 - i * 0.085
			# slanted black bars on the sides and the top
			k.face([Vector3(s2 * 0.127, -0.085, z3), Vector3(s2 * 0.127, -0.085, z3 - 0.04),
				Vector3(s2 * 0.127, 0.085, z3 - 0.085), Vector3(s2 * 0.127, 0.085, z3 - 0.045)], Vector3(s2, 0, 0))
		for i in 3:
			var z4 := -1.09 - i * 0.085
			k.face([Vector3(-0.075 * s2, s2 * 0.137, z4), Vector3(-0.075 * s2, s2 * 0.137, z4 - 0.04),
				Vector3(0.075 * s2, s2 * 0.137, z4 - 0.085), Vector3(0.075 * s2, s2 * 0.137, z4 - 0.045)], Vector3(0, s2, 0))
	k.paint(Color(0.05, 0.05, 0.05))
	k.ring(Vector3(0, 0, -1.3), Vector3(0, 0, -1.335), 0.095, 0.055, 10)
	k.paint(Color(0.1, 0.1, 0.1), 4)
	k.face([Vector3(-0.055, -0.055, -1.25), Vector3(0.055, -0.055, -1.25), Vector3(0.055, 0.055, -1.25), Vector3(-0.055, 0.055, -1.25)],
		Vector3(0, 0, -1))
	# the two carrying handles: one along the top at the back, one out to the left
	k.paint(Color(0.1, 0.1, 0.1))
	k.hose([Vector3(0, 0.13, 0.32), Vector3(0, 0.2, 0.3), Vector3(0, 0.2, 0.1), Vector3(0, 0.13, 0.08)], 0.019)
	k.hose([Vector3(-0.1, 0.06, 0.0), Vector3(-0.36, 0.17, -0.02), Vector3(-0.36, 0.17, -0.24), Vector3(-0.1, 0.06, -0.27)], 0.019)
	# the mount the harness strap hooks to, and a cable looping back to the block
	k.paint(Color(0.2, 0.2, 0.2))
	k.box(Vector3(0, 0.155, -0.02), Vector3(0.06, 0.04, 0.06))
	k.paint(Color(0.09, 0.09, 0.09))
	k.hose([Vector3(0.1, -0.12, 0.3), Vector3(0.13, -0.19, 0.1), Vector3(0.12, -0.17, -0.2), Vector3(0.08, -0.13, -0.4)], 0.022, 5)


func fire(stage: int) -> void:
	_recoil = [0.07, 0.14, 0.2][stage - 1]
	_kick = [0.05, 0.1, 0.12][stage - 1]
	_flash = 1.0


## Places the cannon at the harness point and sets its lights from the rules.
func sync(sim: Sim, dt: float, bob: Vector3) -> void:
	_t += dt
	_recoil = move_toward(_recoil * exp(-dt * 7.0), 0.0, dt * 0.05)
	_kick = move_toward(_kick * exp(-dt * 6.0), 0.0, dt * 0.02)
	_flash = maxf(_flash - dt * 5.0, 0.0)
	var dir := Sim.dir_of(sim.turret_yaw, sim.cannon_pitch + _kick)
	var rail := sim.cstate == Sim.Cannon.BEAM and sim.beam_stage == 3
	var shake := Vector3.ZERO
	if rail:
		shake = Vector3(sin(_t * 71.0), sin(_t * 83.0), 0) * 0.006
	elif sim.cstate == Sim.Cannon.CHARGING and sim.stage >= 2:
		shake = Vector3(sin(_t * 53.0), sin(_t * 61.0), 0) * 0.002 * (sim.stage - 1)
	var origin := sim.cannon_pivot() + bob - dir * _recoil + shake
	look_at_from_position(origin, origin + dir, Vector3.UP)

	var charging := sim.cstate == Sim.Cannon.CHARGING or sim.cstate == Sim.Cannon.PREFIRE
	var beaming := sim.cstate == Sim.Cannon.BEAM
	for i in 3:
		var want := 0.0
		if charging and sim.stage > i:
			want = 1.0
		elif charging and sim.stage == i:
			# the coil being filled flickers up
			var t0 := sim.T.time_to_stage(i, sim.bonus_on) if i > 0 else 0.0
			var t1 := sim.T.time_to_stage(i + 1, sim.bonus_on)
			var k := clampf((sim.charge_t - t0) / maxf(t1 - t0, 0.01), 0.0, 1.0)
			want = k * k * (0.55 + 0.25 * sin(_t * 40.0))
		elif beaming and sim.beam_stage > i:
			want = 1.4
		_coil[i] = move_toward(_coil[i], want, dt * (14.0 if want > _coil[i] else 5.0))
		var top := STAGE_COLORS[maxi(sim.stage, i + 1) - 1] if charging else STAGE_COLORS[i]
		lit.set_glow(i + 1, top, _coil[i] * 1.5)
	var inner := maxf(maxf(_coil[0], _coil[1]), _coil[2])
	var stage_col := STAGE_COLORS[clampi((sim.beam_stage if beaming else sim.stage) - 1, 0, 2)]
	lit.set_glow(4, stage_col, inner * 1.3 + _flash * 2.0)
	var h := sim.heat_frac()
	var over := sim.cstate == Sim.Cannon.OVERHEAT
	var pulse := (0.65 + 0.35 * sin(_t * 14.0)) if over else 1.0
	lit.set_glow(6, HEAT_COLD.lerp(HEAT_HOT, h), smoothstep(0.15, 1.0, h) * 1.5 * pulse)
	# the strip: amber, red past three quarters, pale blue while it vents
	var strip := Color(1.0, 0.62, 0.15).lerp(Color(1.0, 0.2, 0.08), smoothstep(0.6, 0.9, h))
	if sim.cstate == Sim.Cannon.VENTING:
		strip = Color(0.55, 0.9, 1.0)
	lit.set_glow(5, strip, pulse)
	var lamp := Color(0.2, 0.9, 0.35)
	if over:
		lamp = Color(1.0, 0.1, 0.05) * pulse
	elif sim.bonus_ready:
		lamp = Color(0.45, 0.9, 1.0)
	elif charging:
		lamp = stage_col
	lit.set_glow(7, lamp, 1.2)
	lit.push_glow()
	lit.put(&"gauge", h)


func grip_world(right: bool) -> Vector3:
	return global_transform * (GRIP_RIGHT if right else GRIP_LEFT)


func muzzle_world() -> Vector3:
	return global_transform * MUZZLE


func vent_world(i: int) -> Vector3:
	return global_transform * VENTS[i]
