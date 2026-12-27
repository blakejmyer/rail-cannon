class_name AstronautView
extends Node3D
## The astronaut: the kit's rigged body inside a bulky plated suit, carrying
## the cannon low at her right hip with both hands.
##
## The legs and the sway of the body come from the kit's Mixamo clips, blended
## here by hand so the walk can be locked to the ground she really covers.
## The torso is then turned to follow the cannon, and both arms are placed on
## its handles by two-bone IK, every frame, whatever the clip is doing.
##
## The kit's figure faces +Z with its left arm along +X, in a skeleton whose
## units are 0.01 m (the scene is scaled by 100).

const KIT_SKIN := "res://addons/ps1_kit/body/base/base_skin.res"
const CLIP_DIR := "res://addons/ps1_kit/mixamo/female/"
## Her arms are a quarter longer than the kit's, as a suit's are.
const ARM_K := 1.25
## How deep she stands in the water.
const SINK := 0.12
const UNIT := 0.01

const YELLOW := Color(0.86, 0.64, 0.13)
const ORANGE := Color(0.86, 0.36, 0.09)
const DARK := Color(0.13, 0.12, 0.11)
const GREY := Color(0.4, 0.41, 0.4)
const LINING := Color(0.4, 0.06, 0.07)

var skel: Skeleton3D
var cannon: CannonView
var body: Lit
var suit: Lit
var visor: ShaderMaterial
var tris := 0
## Natural length of one step of the walking clip, in metres.
var step_length := 0.7

var _b := {}
var _clips := {}
var _rest_q: Array[Quaternion] = []
var _q: Array[Quaternion] = []
var _hips := Vector3.ZERO
var _rest_hips := Vector3.ZERO
var _strike := 0.0
var _move := 0.0
var _stance := 0.0
var _brace := 0.0
var _hit := 0.0
var _dead_t := -1.0
var _idle_t := 0.0
var _recoil := 0.0
var _lean := Vector2.ZERO
var _bob := Vector3.ZERO
var _twist := 0.0
var _t := 0.0


func _ready() -> void:
	var scene: Node3D = (load(MixamoLibrary.BASE) as PackedScene).instantiate()
	scene.scale = Vector3.ONE / UNIT
	add_child(scene)
	skel = scene.find_child("Skeleton3D", true, false)
	var ap: Node = scene.find_child("AnimationPlayer", true, false)
	if ap:
		ap.queue_free()
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	mi.mesh = load(KIT_SKIN)
	body = Lit.new("astronaut")
	body.dress(mi, 400.0)
	tris += _mesh_tris(mi.mesh)
	for name: String in ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand",
			"RightShoulder", "RightArm", "RightForeArm", "RightHand", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase",
			"RightUpLeg", "RightLeg", "RightFoot", "RightToeBase"]:
		_b[name] = skel.find_bone("mixamorig_" + name)
	for i in skel.get_bone_count():
		_rest_q.append(skel.get_bone_rest(i).basis.get_rotation_quaternion())
		_q.append(_rest_q[i])
	_rest_hips = skel.get_bone_rest(_b["Hips"]).origin
	# the longer arms: push each forearm and hand further out along the arm
	for side: String in ["Left", "Right"]:
		for part: String in ["ForeArm", "Hand"]:
			var bi: int = _b[side + part]
			skel.set_bone_pose_position(bi, skel.get_bone_rest(bi).origin * ARM_K)
	_build_suit()
	for clip: String in ["idle", "walking", "pistol_aim_idle", "crouching_idle", "hit_reaction", "standing_react_death_right"]:
		_load_clip(clip)
	_measure_walk()
	cannon = CannonView.new()
	cannon.top_level = true
	add_child(cannon)


func _mesh_tris(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		if arr[Mesh.ARRAY_INDEX] != null:
			n += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		else:
			n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


# -------------------------------------------------------------------- suit

func _build_suit() -> void:
	suit = Lit.new("suit")
	suit.put(&"wrap", 0.3)
	var k := MeshKit.new()
	k.uv_scale = 3.0
	k.shade = 0.4
	# pelvis, belt and the ribbed waist
	k.bone = _b["Hips"]
	k.paint(YELLOW)
	k.slab(Vector3(0, 0.93, 0), Vector3(0.4, 0.22, 0.3), 0, 0.06)
	k.paint(GREY)
	k.box(Vector3(0.22, 0.95, 0.0), Vector3(0.07, 0.16, 0.16))
	k.box(Vector3(-0.2, 0.97, -0.09), Vector3(0.06, 0.12, 0.1))
	k.bone = _b["Spine"]
	k.paint(DARK)
	k.push(Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 0.8)), Vector3.ZERO))
	for i in 3:
		k.tube(Vector3(0, 1.03 + i * 0.05, 0), Vector3(0, 1.075 + i * 0.05, 0), 0.185, 0.17, 10, false, false)
	k.pop()
	# chest block, the orange frame on its front, the pack on its back
	k.bone = _b["Spine2"]
	k.paint(YELLOW)
	k.slab(Vector3(0, 1.31, 0.01), Vector3(0.5, 0.34, 0.38), 1, 0.08)
	k.paint(ORANGE)
	for s: float in [-1.0, 1.0]:
		k.box(Vector3(s * 0.15, 1.31, 0.205), Vector3(0.05, 0.3, 0.03))
		k.box(Vector3(0, 1.31 + s * 0.135, 0.205), Vector3(0.3, 0.045, 0.03))
	k.paint(GREY)
	k.box(Vector3(0, 1.3, 0.208), Vector3(0.17, 0.13, 0.03))
	k.paint(Color(0.15, 0.15, 0.15), 7)
	k.box(Vector3(0.105, 1.395, 0.226), Vector3(0.07, 0.045, 0.02))
	k.paint(Color(0.12, 0.12, 0.12), 6)
	k.box(Vector3(-0.04, 1.31, 0.226), Vector3(0.03, 0.03, 0.01))
	k.paint(DARK)
	for s2: float in [-1.0, 1.0]:
		# harness straps over the shoulders
		k.box(Vector3(s2 * 0.12, 1.475, 0.01), Vector3(0.055, 0.03, 0.4))
	k.paint(GREY)
	k.slab(Vector3(0, 1.33, -0.27), Vector3(0.38, 0.46, 0.22), 1, 0.05)
	k.paint(YELLOW)
	k.box(Vector3(0, 1.45, -0.275), Vector3(0.3, 0.1, 0.235))
	k.paint(Color(0.3, 0.31, 0.3))
	for s3: float in [-1.0, 1.0]:
		k.tube(Vector3(s3 * 0.11, 1.12, -0.33), Vector3(s3 * 0.11, 1.5, -0.33), 0.07, 0.07, 8)
		# the thrusters the dash fires
		k.paint(Color(0.1, 0.1, 0.1), 6)
		k.tube(Vector3(s3 * 0.13, 1.12, -0.27), Vector3(s3 * 0.14, 1.05, -0.31), 0.05, 0.065, 8)
		k.paint(Color(0.3, 0.31, 0.3))
	# the neck ring the helmet locks onto
	k.paint(GREY)
	k.ring(Vector3(0, 1.44, 0.0), Vector3(0, 1.5, 0.0), 0.185, 0.14, 12)
	# shoulder pods
	for side: String in ["Left", "Right"]:
		var s4 := 1.0 if side == "Left" else -1.0
		k.bone = _b[side + "Shoulder"]
		k.paint(YELLOW)
		k.dome(Vector3(s4 * 0.275, 1.43, -0.005), Vector3(0.15, 0.15, 0.155), 5, 10)
		k.paint(ORANGE)
		k.tube(Vector3(s4 * 0.36, 1.43, -0.005), Vector3(s4 * 0.44, 1.43, -0.005), 0.095, 0.07, 8)
		# arms
		k.bone = _b[side + "Arm"]
		k.paint(YELLOW)
		k.tube(Vector3(s4 * 0.27, 1.405, 0), Vector3(s4 * 0.425, 1.4, 0), 0.11, 0.102, 8)
		k.bone = _b[side + "ForeArm"]
		k.paint(DARK)
		k.dome(Vector3(s4 * 0.379, 1.4, 0), Vector3.ONE * 0.106, 4, 8)
		k.paint(YELLOW)
		k.tube(Vector3(s4 * 0.4, 1.4, 0), Vector3(s4 * 0.655, 1.4, 0), 0.096, 0.107, 8)
		k.paint(ORANGE)
		k.tube(Vector3(s4 * 0.645, 1.4, 0), Vector3(s4 * 0.695, 1.4, 0), 0.12, 0.114, 8)
		# legs
		k.bone = _b[side + "UpLeg"]
		k.paint(YELLOW)
		k.tube(Vector3(s4 * 0.092, 0.92, 0), Vector3(s4 * 0.094, 0.55, 0.005), 0.145, 0.124, 8)
		k.bone = _b[side + "Leg"]
		k.paint(DARK)
		k.dome(Vector3(s4 * 0.092, 0.52, 0), Vector3.ONE * 0.12, 4, 8)
		k.paint(ORANGE)
		k.slab(Vector3(s4 * 0.092, 0.515, 0.105), Vector3(0.17, 0.18, 0.07), 1, 0.03)
		k.paint(YELLOW)
		k.tube(Vector3(s4 * 0.092, 0.49, 0), Vector3(s4 * 0.095, 0.16, 0), 0.118, 0.13, 8)
		k.paint(GREY)
		k.tube(Vector3(s4 * 0.095, 0.2, 0), Vector3(s4 * 0.095, 0.12, 0), 0.142, 0.142, 8)
		k.bone = _b[side + "Foot"]
		k.paint(Color(0.24, 0.23, 0.22))
		k.slab(Vector3(s4 * 0.1, 0.075, 0.045), Vector3(0.235, 0.16, 0.34), 2, 0.04)
		k.paint(ORANGE)
		k.box(Vector3(s4 * 0.1, 0.075, 0.2), Vector3(0.24, 0.1, 0.06))
	# the helmet: a big round shell, open at the front, lined in dark red
	k.bone = _b["Head"]
	k.shade = 0.25
	var hc := Vector3(0, 1.675, 0.015)
	var hr := Vector3(0.262, 0.268, 0.272)
	var open := deg_to_rad(62.0)
	k.paint(YELLOW)
	k.dome(hc, hr, 3, 14, 0.0, deg_to_rad(42.0))
	k.dome(hc, hr, 4, 12, deg_to_rad(42.0), deg_to_rad(112.0), open, TAU - open)
	k.dome(hc, hr, 3, 14, deg_to_rad(112.0), deg_to_rad(152.0))
	k.paint(LINING)
	var lr := hr * 0.93
	k.dome(hc, lr, 3, 14, 0.0, deg_to_rad(42.0), 0.0, TAU, true)
	k.dome(hc, lr, 4, 12, deg_to_rad(42.0), deg_to_rad(112.0), open, TAU - open, true)
	k.dome(hc, lr, 3, 14, deg_to_rad(112.0), deg_to_rad(152.0), 0.0, TAU, true)
	# the rim of the opening, and the lamps either side of it
	k.paint(GREY)
	for e: float in [-1.0, 1.0]:
		var pts: Array = []
		for i in 6:
			var la := deg_to_rad(lerpf(42.0, 112.0, i / 5.0))
			pts.append(hc + Vector3(sin(la) * sin(open * e), cos(la), sin(la) * cos(open * e)) * hr * 1.01)
		k.hose(pts, 0.016, 5)
	for la2: float in [42.0, 112.0]:
		var pts2: Array = []
		for i in 7:
			var lo := lerpf(-open, open, i / 6.0)
			var la3 := deg_to_rad(la2)
			pts2.append(hc + Vector3(sin(la3) * sin(lo), cos(la3), sin(la3) * cos(lo)) * hr * 1.01)
		k.hose(pts2, 0.016, 5)
	k.paint(GREY)
	for s5: float in [-1.0, 1.0]:
		k.tube(Vector3(s5 * 0.24, 1.7, 0.02), Vector3(s5 * 0.3, 1.7, 0.02), 0.06, 0.05, 8)
	_skinned(k, suit.main, suit.mirror)
	tris += k.tri_count()
	# the visor glass
	var g := MeshKit.new()
	g.bone = _b["Head"]
	g.dome(hc, hr * 0.985, 4, 8, deg_to_rad(42.0), deg_to_rad(112.0), -open, open)
	visor = ShaderMaterial.new()
	visor.shader = Shaders.glass()
	_skinned(g, visor, null)
	tris += g.tri_count()


func _skinned(k: MeshKit, mat: Material, overlay: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = k.build(true, UNIT)
	skel.add_child(mi)
	mi.skin = skel.create_skin_from_rest_transforms()
	mi.skeleton = NodePath("..")
	mi.material_override = mat
	mi.material_overlay = overlay
	mi.extra_cull_margin = 400.0


# ------------------------------------------------------------------- clips

func _load_clip(name: String) -> void:
	var anim := MixamoLibrary.load_clip(CLIP_DIR + name + ".fbx")
	var rot := {}
	var hips := -1
	for t in anim.get_track_count():
		var path := anim.track_get_path(t)
		if path.get_subname_count() == 0:
			continue
		var bone := skel.find_bone(path.get_subname(0))
		if bone < 0:
			continue
		if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			rot[bone] = t
		elif anim.track_get_type(t) == Animation.TYPE_POSITION_3D and bone == _b["Hips"]:
			hips = t
	var once := name == "standing_react_death_right" or name == "hit_reaction"
	anim.loop_mode = Animation.LOOP_NONE if once else Animation.LOOP_LINEAR
	var start := Vector3.ZERO
	if hips >= 0:
		start = anim.position_track_interpolate(hips, 0.0)
	_clips[name] = {"anim": anim, "rot": rot, "hips": hips, "len": anim.length, "start": start, "travel": name == "standing_react_death_right"}


## Lays a clip over the pose so far at a strength from 0 to 1.
func _blend(name: String, time: float, w: float, lower_only := false) -> void:
	if w <= 0.001:
		return
	var c: Dictionary = _clips[name]
	var anim: Animation = c["anim"]
	var t := fposmod(time, c["len"]) if anim.loop_mode == Animation.LOOP_LINEAR else clampf(time, 0.0, float(c["len"]) - 0.001)
	var rot: Dictionary = c["rot"]
	for bone: int in rot:
		if lower_only and bone > 0 and bone < _b["LeftUpLeg"]:
			continue
		var q := anim.rotation_track_interpolate(rot[bone], t)
		_q[bone] = q if w >= 0.999 else _q[bone].slerp(q, w)
	if int(c["hips"]) >= 0:
		var p := anim.position_track_interpolate(c["hips"], t)
		if c["travel"]:
			p -= Vector3((c["start"] as Vector3).x, 0, (c["start"] as Vector3).z)
		else:
			p = Vector3(0, p.y, 0)
		_hips = p if w >= 0.999 else _hips.lerp(p, w)


func _apply() -> void:
	for i in _q.size():
		skel.set_bone_pose_rotation(i, _q[i])
	skel.set_bone_pose_position(_b["Hips"], _hips)


## Finds where in the walking clip the left foot lands, and how long a step is.
func _measure_walk() -> void:
	var c: Dictionary = _clips["walking"]
	var best := -1.0e9
	var lo := 1.0e9
	var n := 48
	for i in n:
		var t: float = float(c["len"]) * i / n
		for j in _q.size():
			_q[j] = _rest_q[j]
		_hips = _rest_hips
		_blend("walking", t, 1.0)
		_apply()
		var z := skel.get_bone_global_pose(_b["LeftFoot"]).origin.z
		if z > best:
			best = z
			_strike = t
		lo = minf(lo, z)
	step_length = (best - lo) / UNIT


# ------------------------------------------------------------------- frame

func hurt() -> void:
	_hit = 1.0


func fire(stage: int) -> void:
	_recoil = [0.25, 0.6, 0.5][stage - 1]
	cannon.fire(stage)


func reset() -> void:
	_dead_t = -1.0
	_hit = 0.0
	_recoil = 0.0
	_move = 0.0


func sync(sim: Sim, dt: float) -> void:
	_t += dt
	_idle_t += dt
	var T := sim.T
	var dead := sim.phase == Sim.Phase.DEAD
	if dead and _dead_t < 0.0:
		_dead_t = 0.0
	elif not dead:
		_dead_t = -1.0
	var charging := sim.cstate == Sim.Cannon.CHARGING or sim.cstate == Sim.Cannon.PREFIRE
	var rail := sim.cstate == Sim.Cannon.BEAM and sim.beam_stage == 3
	var venting := sim.cstate == Sim.Cannon.VENTING
	var dashing := sim.dash_t > 0.0

	# how much of each clip
	var want_move := clampf(maxf(absf(sim.speed) / 0.45, absf(sim.turning) * 0.35), 0.0, 1.0)
	if dashing:
		want_move = 0.15
	_move = move_toward(_move, want_move, dt * 5.0)
	var want_stance := 0.0
	if sim.aim_k > 0.3 or charging or sim.cstate == Sim.Cannon.BEAM:
		want_stance = 0.55
	_stance = move_toward(_stance, want_stance, dt * 4.0)
	var want_brace := 0.0
	if rail:
		want_brace = 0.5
	elif venting:
		want_brace = 0.42
	elif dashing:
		want_brace = 0.55
	elif charging and sim.stage >= 3:
		want_brace = 0.3
	elif charging and sim.stage == 2:
		want_brace = 0.16
	elif sim.cstate == Sim.Cannon.OVERHEAT:
		want_brace = 0.14
	_brace = move_toward(_brace, want_brace, dt * (5.0 if want_brace > _brace else 2.5))
	_hit = maxf(_hit - dt * 1.8, 0.0)
	_recoil = move_toward(_recoil * exp(-dt * 5.0), 0.0, dt * 0.1)

	# the pose from the clips
	for i in _q.size():
		_q[i] = _rest_q[i]
	_hips = _rest_hips
	_blend("idle", _idle_t, 1.0)
	_blend("pistol_aim_idle", _idle_t, _stance * (1.0 - _move), true)
	var phase := (0.5 if sim.step_foot == 1 else 0.0) + 0.5 * clampf(sim.step_dist / T.stride, 0.0, 1.0)
	if sim.speed < -0.05:
		phase = 1.0 - phase
	var walk: Dictionary = _clips["walking"]
	_blend("walking", _strike + phase * float(walk["len"]), _move)
	_blend("crouching_idle", _idle_t, _brace, true)
	if _hit > 0.0:
		_blend("hit_reaction", (1.0 - _hit) * 0.9 + 0.12, sin(_hit * PI) * 0.7)
	if _dead_t >= 0.0:
		_dead_t += dt
		_blend("standing_react_death_right", _dead_t * 1.25, clampf(_dead_t * 6.0, 0.0, 1.0))
	# the arms start from the same pose every frame, so the IK is steady
	for side: String in ["Left", "Right"]:
		for part: String in ["Shoulder", "Arm", "ForeArm"]:
			_q[_b[side + part]] = _rest_q[_b[side + part]]
	_apply()

	# where she stands, and how she leans into what is pushing her
	var want_lean := Vector2.ZERO
	if dashing:
		var local := sim.dash_dir.rotated(Vector3.UP, -sim.hull_yaw)
		want_lean = Vector2(-local.z, local.x) * 0.3
	elif rail:
		want_lean = Vector2(0.16 * cos(sim.twist()), 0.0)
	else:
		want_lean = Vector2(clampf(sim.speed * 0.035, -0.08, 0.1), 0.0)
	_lean = _lean.lerp(want_lean, 1.0 - exp(-dt * 8.0))
	position = sim.pos - Vector3(0, SINK, 0)
	rotation = Vector3(_lean.x, sim.hull_yaw + PI, _lean.y)
	if _dead_t >= 0.0:
		cannon.visible = _dead_t < 0.25
		return
	cannon.visible = true

	# the torso follows the cannon, bladed a little so the left hand can reach
	var blade := deg_to_rad(24.0)
	var want_twist := clampf(wrapf(sim.turret_yaw - blade - sim.hull_yaw, -PI, PI), -deg_to_rad(105.0), deg_to_rad(95.0))
	_twist = want_twist
	var pitch := 0.1 + _brace * 0.25 - _recoil * 0.3 + sim.cannon_pitch * -0.18
	_turn(_b["Spine"], _twist * 0.3, pitch * 0.4)
	_turn(_b["Spine1"], _twist * 0.35, pitch * 0.3)
	_turn(_b["Spine2"], _twist * 0.35, pitch * 0.3)
	# the head looks where the camera looks
	var chest := sim.hull_yaw + _twist
	var head_yaw := clampf(wrapf(sim.cam_yaw - chest, -PI, PI), -1.2, 1.2)
	_turn(_b["Neck"], head_yaw * 0.4, -pitch * 0.5 - sim.cam_pitch * 0.25)
	_turn(_b["Head"], head_yaw * 0.6, -pitch * 0.5 - sim.cam_pitch * 0.35)

	# the cannon rides with her hips, then both hands go to its handles
	var hip_y := (skel.get_bone_global_pose(_b["Hips"]).origin.y - _rest_hips.y) / UNIT
	_bob = _bob.lerp(Vector3(0, hip_y * 0.6 - SINK * 0.5, 0), 1.0 - exp(-dt * 14.0))
	cannon.sync(sim, dt, _bob)
	var cb := cannon.global_transform.basis.orthonormalized()
	var right := cb.x
	var up := cb.y
	var fwd := -cb.z
	_reach("Right", cannon.grip_world(true) + up * 0.075 + right * 0.03, -fwd * 0.8 + right * 0.55 - up * 0.1, -up, -right)
	_reach("Left", cannon.grip_world(false) + up * 0.075 - right * 0.03, -right * 0.7 - up * 0.5 - fwd * 0.3, -up, right)


## Turns a bone about the figure's upright axis, then leans it forward.
func _turn(bone: int, yaw: float, pitch: float) -> void:
	var g := skel.get_bone_global_pose(bone)
	g.basis = (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * g.basis).orthonormalized()
	skel.set_bone_global_pose(bone, g)


## Two-bone IK: puts one wrist at a point in the world, the elbow toward
## pole, the fingers along fingers and the palm facing palm.
func _reach(side: String, wrist: Vector3, pole: Vector3, fingers: Vector3, palm: Vector3) -> void:
	var arm: int = _b[side + "Arm"]
	var fore: int = _b[side + "ForeArm"]
	var hand: int = _b[side + "Hand"]
	var inv := skel.global_transform.affine_inverse()
	var rot := inv.basis.orthonormalized()
	var w := inv * wrist
	var a := skel.get_bone_global_pose(arm).origin
	var l1 := skel.get_bone_pose_position(fore).length()
	var l2 := skel.get_bone_pose_position(hand).length()
	var to := w - a
	var d := clampf(to.length(), absf(l1 - l2) + 0.00001, (l1 + l2) * 0.995)
	var n := to.normalized()
	var along := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - along * along, 0.0))
	var p := rot * pole
	p = (p - n * p.dot(n)).normalized()
	_aim(arm, fore, a + n * along + p * h)
	_aim(fore, hand, a + n * d)
	var f := (rot * fingers).normalized()
	var pm := (rot * palm).normalized()
	var m: Basis
	if side == "Right":
		m = Basis(-f, -pm, f.cross(pm))
	else:
		m = Basis(f, -pm, pm.cross(f))
	var g := skel.get_bone_global_pose(hand)
	g.basis = (m * skel.get_bone_global_rest(hand).basis).orthonormalized()
	skel.set_bone_global_pose(hand, g)


## Swings a bone so that its child lies toward a point.
func _aim(bone: int, child: int, target: Vector3) -> void:
	var g := skel.get_bone_global_pose(bone)
	var cur := (skel.get_bone_global_pose(child).origin - g.origin).normalized()
	var want := (target - g.origin).normalized()
	if cur.dot(want) > 0.999999:
		return
	g.basis = (Basis(Quaternion(cur, want)) * g.basis).orthonormalized()
	skel.set_bone_global_pose(bone, g)


## Where her suit lamp is, in the world.
func lamp_world() -> Vector3:
	var g := skel.global_transform * skel.get_bone_global_pose(_b["Spine2"])
	return g * (Vector3(0.1, 0.09, 0.25) * UNIT)


func head_world() -> Vector3:
	return skel.global_transform * skel.get_bone_global_pose(_b["Head"]).origin + Vector3(0, 0.14, 0)


func thruster_world() -> Vector3:
	var g := skel.global_transform * skel.get_bone_global_pose(_b["Spine2"])
	return g * (Vector3(0, -0.24, -0.3) * UNIT)
