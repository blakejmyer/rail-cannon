class_name AstronautView
extends Node3D
## The player: the Tanker carrying the rail cannon at her right hip.
##
## The cannon is longer than she can span with both arms, so it rides on a
## telescoping strut from her hip and she steers it by the grip with her right
## hand. Her left arm swings free, comes up to brace when the cannon is ready,
## and does the work of a reload, when the cannon is swung across her chest so
## the hatch on its top rail is in reach.
##
## Her legs and the sway of her body come from the kit's clips, blended in
## Tanker so the walk is locked to the ground she really covers. The torso is
## then turned to follow the cannon and the arms are placed by two-bone IK.

## How deep she stands in the water.
const SINK := 0.12
## Where the strut leaves her hip, in her T-pose.
const HIP_MOUNT := Vector3(-0.19, 0.99, 0.04)
const CLIPS: Array[String] = ["idle", "walking", "fast_run", "hit_reaction", "standing_react_death_right"]

var fig: Tanker
var cannon: CannonView
var tris := 0
var step_length := 0.7

var _strut: MeshInstance3D
var _rod: MeshInstance3D
var _metal: Lit
var _move := 0.0
var _run := 0.0
var _ready_k := 0.0
var _hit := 0.0
var _dead_t := -1.0
var _idle_t := 0.0
var _crab := 0.0
var _lean := Vector2.ZERO
var _bob := Vector3.ZERO
var _t := 0.0


func _ready() -> void:
	fig = Tanker.new()
	add_child(fig)
	for clip in CLIPS:
		fig.load_clip(clip)
	fig.measure_walk()
	step_length = fig.step_length
	# her suit is dark: lifted a little so she reads against the dark room
	fig.look.put(&"gain", 1.55)
	tris = fig.tris
	cannon = CannonView.new()
	cannon.top_level = true
	add_child(cannon)
	# the strut: a sleeve at her hip and a rod that slides in it, each one
	# unit long and stretched to fit every frame
	_metal = Lit.new("cannon")
	_metal.put(&"wrap", 0.3)
	_strut = _bar(0.034, Color(0.2, 0.2, 0.21))
	_rod = _bar(0.02, Color(0.5, 0.5, 0.52))


func _bar(radius: float, c: Color) -> MeshInstance3D:
	var k := MeshKit.new()
	k.uv_scale = 0.05
	k.paint(c)
	k.tube(Vector3.ZERO, Vector3(0, 0, -1), radius, radius, 6)
	var mi := MeshInstance3D.new()
	mi.mesh = k.build()
	mi.top_level = true
	_metal.dress(mi, 4.0)
	add_child(mi)
	tris += k.tri_count()
	return mi


func hurt() -> void:
	_hit = 1.0


func reset() -> void:
	_dead_t = -1.0
	_hit = 0.0
	_move = 0.0
	_run = 0.0


func sync(sim: Sim, dt: float) -> void:
	_t += dt
	_idle_t += dt
	var T := sim.T
	var dead := sim.phase == Sim.Phase.DEAD
	if dead and _dead_t < 0.0:
		_dead_t = 0.0
	elif not dead:
		_dead_t = -1.0
	var ready := sim.view != Sim.View.FREE
	var reloading := sim.wstate == Sim.Weapon.RELOADING
	var pace := sim.vel.length()

	# how much of each clip
	var want_move := clampf(maxf(pace / 0.45, absf(sim.turning) * 0.35), 0.0, 1.0)
	_move = move_toward(_move, want_move, dt * 5.0)
	_run = move_toward(_run, 1.0 if sim.sprinting and pace > T.walk_speed else 0.0, dt * 4.0)
	_ready_k = move_toward(_ready_k, 1.0 if ready else 0.0, dt / maxf(T.aim_blend, 0.01))
	_hit = maxf(_hit - dt * 1.8, 0.0)

	# strafing with the cannon up, her legs turn part of the way toward where
	# she is going and her body turns back by as much
	var want_crab := 0.0
	var backward := sim.speed < -0.05
	if pace > 0.2:
		var rel := wrapf(Sim.yaw_of(sim.vel) - sim.hull_yaw, -PI, PI)
		if absf(rel) > PI * 0.5 + 0.2:
			rel = wrapf(rel + PI, -PI, PI)
			backward = true
		elif absf(rel) > PI * 0.5 - 0.2:
			backward = false
		want_crab = clampf(rel, -0.9, 0.9) * smoothstep(0.2, 0.8, pace)
	_crab = lerp_angle(_crab, want_crab, 1.0 - exp(-dt * 9.0))

	# the pose from the clips
	fig.begin()
	fig.blend("idle", _idle_t, 1.0)
	var phase := (0.5 if sim.step_foot == 1 else 0.0) + 0.5 * clampf(sim.step_dist / (T.stride * (1.3 if sim.sprinting else 1.0)), 0.0, 1.0)
	if backward:
		phase = 1.0 - phase
	fig.blend("walking", fig.strike + phase * fig.clip_length("walking"), _move * (1.0 - _run))
	fig.blend("fast_run", phase * fig.clip_length("fast_run"), _move * _run)
	if _hit > 0.0:
		fig.blend("hit_reaction", (1.0 - _hit) * 0.9 + 0.12, sin(_hit * PI) * 0.7)
	if _dead_t >= 0.0:
		_dead_t += dt
		fig.blend("standing_react_death_right", _dead_t * 1.25, clampf(_dead_t * 6.0, 0.0, 1.0))
	# her right arm starts from the same pose every frame, so the IK is steady
	for part: String in ["RightShoulder", "RightArm", "RightForeArm"]:
		fig.rest(part)
	fig.apply()

	# where she stands, and how she leans into her stride and against the shot
	var kick := CannonView.kick_k(sim)
	var want_lean := Vector2(clampf(sim.speed * 0.03, -0.07, 0.09) + _run * 0.1 - kick * 0.05, 0.0)
	_lean = _lean.lerp(want_lean, 1.0 - exp(-dt * 10.0))
	position = sim.pos - Vector3(0, SINK, 0)
	rotation = Vector3(_lean.x, sim.hull_yaw + _crab + PI, _lean.y)
	var alive := _dead_t < 0.0
	cannon.visible = alive or _dead_t < 0.25
	_strut.visible = cannon.visible
	_rod.visible = cannon.visible
	if not alive and _dead_t >= 0.25:
		return

	# the torso follows the cannon
	var twist := clampf(wrapf(sim.turret_yaw - sim.hull_yaw - _crab, -PI, PI), -deg_to_rad(100.0), deg_to_rad(100.0))
	var pitch := 0.06 + _ready_k * 0.08 - kick * 0.07 - sim.cannon_pitch * 0.15 * _ready_k
	fig.turn("Spine", twist * 0.3, pitch * 0.4)
	fig.turn("Spine1", twist * 0.35, pitch * 0.3)
	fig.turn("Spine2", twist * 0.35, pitch * 0.3)
	# the head looks where the camera looks
	var chest := sim.hull_yaw + _crab + twist
	var head_yaw := clampf(wrapf(sim.cam_yaw - chest, -PI, PI), -1.2, 1.2)
	fig.turn("Neck", head_yaw * 0.4, -pitch * 0.5 - sim.cam_pitch * 0.25)
	fig.turn("Head", head_yaw * 0.6, -pitch * 0.5 - sim.cam_pitch * 0.35)

	# the cannon rides with her hips; for a reload it comes across her chest
	var hips := fig.skel.get_bone_global_pose(fig.bone("Hips")).origin
	_bob = _bob.lerp(Vector3(0, (hips.y - fig.skel.get_bone_global_rest(fig.bone("Hips")).origin.y) * 0.6 - SINK * 0.5, 0), 1.0 - exp(-dt * 14.0))
	var fwd0 := Sim.dir_of(sim.turret_yaw)
	var right0 := Sim.right_of(sim.turret_yaw)
	var over := Basis(Vector3.UP, sim.turret_yaw + deg_to_rad(72.0)) * Basis(Vector3.RIGHT, deg_to_rad(14.0)) * Basis(Vector3.FORWARD, deg_to_rad(-28.0))
	var reload_at := Transform3D(over, sim.pos + Vector3(0, 1.13 - SINK * 0.5, 0) + right0 * 0.31 + fwd0 * 0.25 + _bob)
	cannon.sync(sim, dt, _bob, reload_at)
	var cb := cannon.global_transform.basis.orthonormalized()
	var right := cb.x
	var up := cb.y
	var fwd := -cb.z

	# right hand on the grip
	fig.reach("Right", cannon.grip_world() + right * 0.05 - fwd * 0.02 + up * 0.03, -fwd * 0.8 + right * 0.6 - up * 0.3, fwd, -right)
	fig.curl("Right", 0.85)

	# left arm: free, braced across her front when ready, on the hatch for a reload
	var work := cannon.across
	var k := maxf(_ready_k * 0.999, work)
	if k > 0.001:
		var hand := fig.bone("LeftHand")
		var before := fig.bone_world("LeftHand")
		var guard := fig.carried("Spine2", Vector3(0.2, 1.22, 0.36))
		var at := guard.lerp(cannon.cassette_world() + up * 0.05, work)
		var goal := before.origin.lerp(at, smoothstep(0.0, 1.0, k))
		var body_fwd := Sim.dir_of(chest)
		var body_right := Sim.right_of(chest)
		var fingers := (body_right * 0.8 + body_fwd * 0.5 + Vector3.UP * 0.3).lerp(right * 0.2 - up * 0.9 + fwd * 0.3, work)
		var palm := (-body_fwd * 0.2 - Vector3.UP).lerp(-up * 0.4 - right, work)
		fig.reach("Left", goal, -body_right * 0.7 - Vector3.UP * 0.6 - body_fwd * 0.2, fingers, palm)
		if k < 0.999:
			var g := fig.skel.get_bone_global_pose(hand)
			var was := (fig.skel.global_transform.basis.inverse() * before.basis).orthonormalized()
			g.basis = Basis(was.get_rotation_quaternion().slerp(g.basis.get_rotation_quaternion(), k))
			fig.skel.set_bone_global_pose(hand, g)
		fig.curl("Left", lerpf(0.75 * _ready_k, 0.45, work))

	# the strut from her hip to the cannon's mount
	var from := fig.carried("Hips", HIP_MOUNT)
	var to := cannon.socket_world("mount")
	var gap := to - from
	var length := gap.length()
	if length > 0.02:
		var aim := Basis.looking_at(gap / length, Vector3.UP if absf(gap.y / length) < 0.95 else Vector3.RIGHT)
		_strut.global_transform = Transform3D(aim * Basis.from_scale(Vector3(1, 1, minf(length * 0.62, 0.3))), from)
		_rod.global_transform = Transform3D(aim * Basis.from_scale(Vector3(1, 1, length)), from)


## Where her suit lamp is, in the world.
func lamp_world() -> Vector3:
	return fig.carried("Spine2", Vector3(-0.1, 1.42, 0.2))


func head_world() -> Vector3:
	return fig.bone_world("Head").origin + Vector3(0, 0.16, 0)
