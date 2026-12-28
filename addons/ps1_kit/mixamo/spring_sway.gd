class_name SpringSway
extends RefCounted
## Hair and jacket as two damped springs, for the kit's toon shader. Each is
## dragged behind the figure when it moves, thrown outward when it turns,
## kicked when it stops or starts, and leant on by the wind; the shader bends
## the hair locks (hair_rect) and jacket (cloth_rect) of the atlas to follow.
##
##   var sway := SpringSway.new()
##   func _process(dt):
##       sway.update(dt, global_transform, wind)
##       sway.apply(toon_material)

## How hard each spring pulls back to rest, and how quickly it settles.
var hair_stiffness := 120.0
var hair_damping := 7.0
var cloth_stiffness := 80.0
var cloth_damping := 6.0
## true when the figure's node faces +X (the mesh inside it facing +Z, as
## Phantom Protocol's figures do); false when the node itself faces +Z.
var faces_x := true
## Mesh units per metre is 1 / unit: the kit's FBX figures are in centimetres.
var unit := 0.01
## How far the springs are allowed to swing, as a multiple of the defaults.
## Raise it for light hair and loose clothes, lower it for a tight braid.
var hair_gain := 1.0
var cloth_gain := 1.0
## Movement faster than this is read as a teleport and ignored. Raise it for
## a figure that really does travel that fast.
var max_speed := 40.0

## Locks on their own springs. Set lock_count (up to 48) to the number of locks
## in the mesh, each lock's vertices carrying its number in UV2.x, and every
## lock gets its own weight, slack and gusts, so they stop moving as one.
## lock_spread is how unalike they are: 0 moves them together as hair_push does.
var lock_count := 0
var lock_spread := 1.0
var locks := PackedVector3Array()
var _lock_v := PackedVector3Array()
var _lock_seed := PackedFloat32Array()     # five numbers per lock
var _time := 0.0

var hair := Vector3.ZERO      # where each spring has swung to, in the figure's frame, metres
var cloth := Vector3.ZERO
var flutter := 0.0
var _hair_v := Vector3.ZERO
var _cloth_v := Vector3.ZERO
var _last_pos := Vector3.ZERO
var _last_yaw := 0.0
var _last_vel := Vector3.ZERO
var _started := false


## xform: the figure's global transform. wind: world-space air, roughly metres
## per second (an open van door at speed is about 12).
func update(dt: float, xform: Transform3D, wind := Vector3.ZERO) -> void:
	dt = minf(dt, 0.05)
	var here := xform.origin
	var yaw := xform.basis.get_euler().y
	if not _started:
		_started = true
		_last_pos = here
		_last_yaw = yaw
	var vel := (here - _last_pos) / maxf(dt, 0.001)
	_last_pos = here
	if vel.length() > max_speed:
		vel = Vector3.ZERO            # a teleport, not a gust
	var inv := xform.basis.orthonormalized().inverse()
	var spin := angle_difference(_last_yaw, yaw) / maxf(dt, 0.001)
	_last_yaw = yaw
	var accel := ((vel - _last_vel) / maxf(dt, 0.001)).limit_length(60.0)
	_last_vel = vel
	# the air it feels: wind, less its own motion
	var air := inv * (wind - vel)
	var kick := inv * (-accel)
	var swing := Vector3(0, 0, clampf(spin, -12.0, 12.0))      # turning throws things sideways
	if not faces_x:
		swing = Vector3(-swing.z, 0, 0)
	var hair_goal := (air * 0.011 + swing * 0.006).limit_length(0.13) * hair_gain
	var cloth_goal := (air * 0.007 + swing * 0.004).limit_length(0.09) * cloth_gain
	_hair_v += ((hair_goal - hair) * hair_stiffness - _hair_v * hair_damping + kick * 0.010) * dt
	hair += _hair_v * dt
	_cloth_v += ((cloth_goal - cloth) * cloth_stiffness - _cloth_v * cloth_damping + kick * 0.006) * dt
	cloth += _cloth_v * dt
	hair = hair.limit_length(0.18 * hair_gain)
	cloth = cloth.limit_length(0.12 * cloth_gain)
	flutter = clampf(air.length() / 12.0, 0.0, 1.0)
	if lock_count > 0:
		_update_locks(dt, hair_goal, kick)


func _update_locks(dt: float, goal: Vector3, kick: Vector3) -> void:
	var n := mini(lock_count, 48)
	if locks.size() != n:
		locks.resize(n)
		_lock_v.resize(n)
		_lock_seed.resize(n * 5)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for i in n:
			locks[i] = hair
			_lock_v[i] = _hair_v
			_lock_seed[i * 5] = rng.randf_range(-1.0, 1.0)         # stiffer or slacker
			_lock_seed[i * 5 + 1] = rng.randf_range(-1.0, 1.0)     # settles sooner or later
			_lock_seed[i * 5 + 2] = rng.randf_range(-1.0, 1.0)     # swings further or less
			_lock_seed[i * 5 + 3] = rng.randf_range(0.0, TAU)      # where in its gust it is
			_lock_seed[i * 5 + 4] = rng.randf_range(2.2, 5.5)      # how fast its gusts come
	_time += dt
	var sp := lock_spread
	var gust := flutter * 0.045 * hair_gain * sp
	for i in n:
		var stiff := hair_stiffness * pow(2.0, _lock_seed[i * 5] * 0.9 * sp)
		var damp := hair_damping * pow(2.0, _lock_seed[i * 5 + 1] * 0.6 * sp)
		var gain := 1.0 + _lock_seed[i * 5 + 2] * 0.35 * minf(sp, 2.0)
		var ph := _lock_seed[i * 5 + 3]
		var w := _time * _lock_seed[i * 5 + 4]
		var g := goal * gain + Vector3(sin(w + ph) + 0.5 * sin(w * 2.3 + ph * 1.7),
			0.6 * sin(w * 1.31 + ph * 2.1), cos(w * 0.83 + ph * 1.3) + 0.5 * sin(w * 1.9 + ph)) * gust
		var v := _lock_v[i] + ((g - locks[i]) * stiff - _lock_v[i] * damp + kick * 0.010 * gain) * dt
		_lock_v[i] = v
		locks[i] = (locks[i] + v * dt).limit_length(0.20 * hair_gain)


## Writes the springs into a toon material.
func apply(material: ShaderMaterial) -> void:
	material.set_shader_parameter("hair_push", _to_mesh(hair))
	material.set_shader_parameter("cloth_push", _to_mesh(cloth))
	material.set_shader_parameter("flutter", flutter)
	material.set_shader_parameter("hair_locks", locks.size())
	if locks.size() > 0:
		var out := PackedVector3Array()
		out.resize(48)
		for i in locks.size():
			out[i] = _to_mesh(locks[i])
		material.set_shader_parameter("lock_push", out)


func _to_mesh(v: Vector3) -> Vector3:
	# a +X-facing frame turned into the mesh's own +Z-facing one, in mesh units
	return (Vector3(-v.z, v.y, v.x) if faces_x else v) * unit
