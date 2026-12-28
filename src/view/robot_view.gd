class_name RobotView
extends Node3D
## One industrial walker, 2.6 m tall: a boxy chest on thick legs, a small
## sensor head with a single eye slit, and two pile-driver arms. It is one
## mesh on a small skeleton made here, posed from the rules each frame:
## walking, winding up, slamming, staggering, crawling, falling apart.
##
## Faces -Z, +X is its right (as in RobotSim).

const SINK := 0.1
const GREEN := Color(0.37, 0.45, 0.31)
const DARK := Color(0.17, 0.17, 0.16)
const STEEL := Color(0.34, 0.35, 0.36)
const HAZARD := Color(0.8, 0.6, 0.13)
const RUSTY := Color(0.52, 0.33, 0.2)
const EYE_CALM := Color(1.0, 0.62, 0.15)
const EYE_ANGRY := Color(1.0, 0.12, 0.05)

enum B { ROOT, PELVIS, TORSO, HEAD, ARM_L, FORE_L, ARM_R, FORE_R, THIGH_L, SHIN_L, FOOT_L, THIGH_R, SHIN_R, FOOT_R }
const PARENT: Array[int] = [-1, 0, 1, 2, 2, 4, 2, 6, 1, 8, 9, 1, 11, 12]
const JOINT: Array[Vector3] = [
	Vector3.ZERO, Vector3(0, 1.15, 0), Vector3(0, 1.32, 0), Vector3(0, 2.2, -0.1),
	Vector3(-0.86, 2.0, 0), Vector3(-0.92, 1.45, 0), Vector3(0.86, 2.0, 0), Vector3(0.92, 1.45, 0),
	Vector3(-0.42, 1.12, 0), Vector3(-0.44, 0.63, 0), Vector3(-0.46, 0.14, 0),
	Vector3(0.42, 1.12, 0), Vector3(0.44, 0.63, 0), Vector3(0.46, 0.14, 0)]
## limb name -> its first bone, its stump's glow slot, the joint it hangs from
## Where the shield hinges and where the joint that holds it sits: the same
## places the rules test (RobotSim.shield_plate and actuator_point).
const SHIELD_HINGE := Vector3(-0.85, 1.45, -0.75)
const ACTUATOR := Vector3(-1.08, 1.72, -0.5)
const LIMB := {"arm_l": [B.ARM_L, 3], "arm_r": [B.ARM_R, 4], "leg_l": [B.THIGH_L, 6], "leg_r": [B.THIGH_R, 7]}

var id := 0
var skel: Skeleton3D
var lit: Lit
var tris := 0
var eye_power := 1.0
var eye_color := EYE_CALM
var gone := false
var kind := "scout"

var _shield: MeshInstance3D
var _shield_lit: Lit
var _cracks := 0
var _crack_heat := 0.0

## The pose, eased toward what the rules call for. Angles in radians;
## "fwd" values lean or swing toward the front.
var _p := {}
var _want := {}
var _cut := {}
var _stump := {}
var _head_off := false
var _t := 0.0
var _seed := 0.0
var _dead_k := 0.0


func _init(robot_id: int, robot_kind := "scout") -> void:
	id = robot_id
	kind = robot_kind
	_seed = fmod(robot_id * 1.618, 1.0)


func _ready() -> void:
	skel = Skeleton3D.new()
	add_child(skel)
	for i in JOINT.size():
		skel.add_bone(B.keys()[i])
	for i in JOINT.size():
		if PARENT[i] >= 0:
			skel.set_bone_parent(i, PARENT[i])
		var local := JOINT[i] - (JOINT[PARENT[i]] if PARENT[i] >= 0 else Vector3.ZERO)
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, local))
	skel.reset_bone_poses()
	var k := MeshKit.new()
	k.uv_scale = 0.9
	k.shade = 0.4
	build_body(k)
	for limb: String in LIMB:
		build_limb(k, limb, true)
	var mi := MeshInstance3D.new()
	mi.mesh = k.build(true)
	skel.add_child(mi)
	mi.skin = skel.create_skin_from_rest_transforms()
	mi.skeleton = NodePath("..")
	lit = Lit.new("plate")
	lit.put(&"wrap", 0.32)
	lit.put(&"gain", 1.15)
	lit.dress(mi, 8.0)
	tris = k.tri_count()
	if kind == "carrier":
		# a colder steel, a shield on its left arm and the joint that holds it
		lit.put(&"tint", Vector3(0.62, 0.74, 1.0))
		var ka := MeshKit.new()
		ka.uv_scale = 0.9
		ka.shade = 0.4
		build_actuator(ka)
		var am := MeshInstance3D.new()
		am.mesh = ka.build()
		lit.dress(am, 8.0)
		add_child(am)
		am.position.y = -0.0
		var ks := MeshKit.new()
		ks.uv_scale = 0.9
		ks.shade = 0.4
		build_shield(ks, true)
		_shield = MeshInstance3D.new()
		_shield.mesh = ks.build()
		_shield_lit = Lit.new("plate")
		_shield_lit.put(&"wrap", 0.32)
		_shield_lit.put(&"gain", 1.2)
		_shield_lit.dress(_shield, 8.0)
		_shield.position = SHIELD_HINGE
		add_child(_shield)
		tris += ka.tri_count() + ks.tri_count()
	for key: String in ["dy", "dz", "lean", "roll", "torso", "twist", "head", "head_yaw", "arm_l", "arm_r", "elbow_l", "elbow_r",
			"leg_l", "leg_r", "knee_l", "knee_r", "spread"]:
		_p[key] = 0.0
		_want[key] = 0.0


# ------------------------------------------------------------------- model

## The shield, built from its hinge: a tall plate with a sight slit. The
## three cracks only show once they are lit.
static func build_shield(k: MeshKit, cracks: bool) -> void:
	k.paint(Color(0.3, 0.34, 0.4))
	k.slab(Vector3(0.65, 0.0, 0.0), Vector3(1.3, 2.2, 0.09), 2, 0.12)
	k.paint(Color(0.2, 0.22, 0.26))
	k.box(Vector3(0.65, 0.0, 0.05), Vector3(1.0, 1.8, 0.05))
	k.paint(HAZARD)
	k.box(Vector3(0.65, -0.86, -0.05), Vector3(1.22, 0.1, 0.02))
	k.box(Vector3(0.65, 0.98, -0.05), Vector3(1.22, 0.06, 0.02))
	k.paint(Color(0.04, 0.04, 0.05))
	k.box(Vector3(0.72, 0.72, -0.05), Vector3(0.5, 0.07, 0.02))
	k.paint(STEEL)
	for y: float in [-0.6, 0.0, 0.6]:
		k.tube(Vector3(0.0, y - 0.14, 0.0), Vector3(0.0, y + 0.14, 0.0), 0.07, 0.07, 6)
	if not cracks:
		return
	# three jagged lines across the face, one for each hit it can take
	var lines := [
		[Vector2(0.15, 0.55), Vector2(0.45, 0.3), Vector2(0.55, 0.42), Vector2(0.9, 0.1), Vector2(1.2, 0.2)],
		[Vector2(0.3, -0.8), Vector2(0.5, -0.35), Vector2(0.42, -0.2), Vector2(0.7, 0.25), Vector2(0.66, 0.6)],
		[Vector2(1.2, -0.6), Vector2(0.9, -0.45), Vector2(0.95, -0.3), Vector2(0.55, -0.05), Vector2(0.2, -0.1)]]
	for i in 3:
		k.paint(Color(0.3, 0.34, 0.4), i + 1)
		var pts: Array = lines[i]
		for j in pts.size() - 1:
			var a: Vector2 = pts[j]
			var b: Vector2 = pts[j + 1]
			var side := (b - a).orthogonal().normalized() * 0.022
			k.quad(Vector3(a.x - side.x, a.y - side.y, -0.062), Vector3(a.x + side.x, a.y + side.y, -0.062),
				Vector3(b.x + side.x, b.y + side.y, -0.062), Vector3(b.x - side.x, b.y - side.y, -0.062), Vector3(0, 0, -1))


## The joint that holds the shield: it stands out past the shield's edge,
## lit amber, and is the carrier's weak point.
static func build_actuator(k: MeshKit) -> void:
	k.paint(DARK)
	k.tube(Vector3(-0.9, 1.95, -0.05), ACTUATOR + Vector3(0.0, 0.1, 0.1), 0.11, 0.1, 6)
	k.paint(STEEL)
	k.tube(ACTUATOR + Vector3(0, -0.2, 0), ACTUATOR + Vector3(0, 0.24, 0), 0.19, 0.19, 8)
	k.paint(Color(0.3, 0.18, 0.06), 5)
	k.tube(ACTUATOR + Vector3(0, -0.08, 0), ACTUATOR + Vector3(0, 0.12, 0), 0.205, 0.205, 8, false, false)
	k.paint(DARK)
	k.tube(ACTUATOR + Vector3(0.0, 0.0, -0.05), SHIELD_HINGE + Vector3(0.0, 0.25, 0.0), 0.07, 0.07, 6)

static func build_body(k: MeshKit) -> void:
	# pelvis and the waist joint
	k.bone = B.PELVIS
	k.paint(DARK)
	k.slab(Vector3(0, 1.1, 0), Vector3(0.92, 0.36, 0.6), 0, 0.1)
	k.paint(STEEL)
	k.tube(Vector3(-0.56, 1.12, 0), Vector3(0.56, 1.12, 0), 0.2, 0.2, 10)
	k.tube(Vector3(0, 1.22, 0), Vector3(0, 1.4, 0), 0.3, 0.34, 10, false, false)
	# the chest: a heavy block with a vent that shows its core
	k.bone = B.TORSO
	k.paint(GREEN)
	k.slab(Vector3(0, 1.74, 0.02), Vector3(1.26, 0.9, 0.84), 0, 0.16)
	k.paint(RUSTY)
	k.box(Vector3(0, 1.3, 0.02), Vector3(0.8, 0.12, 0.62))
	k.paint(Color(0.07, 0.07, 0.07))
	k.box(Vector3(0, 1.66, -0.4), Vector3(0.52, 0.4, 0.06))
	for i in 4:
		k.paint(Color(0.14, 0.1, 0.08), 2)
		k.box(Vector3(0, 1.53 + i * 0.09, -0.43), Vector3(0.44, 0.045, 0.02))
	k.paint(HAZARD)
	k.box(Vector3(0, 2.02, -0.405), Vector3(1.0, 0.1, 0.03))
	k.paint(Color(0.08, 0.08, 0.08))
	for i in 5:
		var x := -0.4 + i * 0.2
		k.face([Vector3(x - 0.07, 1.97, -0.422), Vector3(x - 0.01, 1.97, -0.422), Vector3(x + 0.07, 2.07, -0.422), Vector3(x + 0.01, 2.07, -0.422)],
			Vector3(0, 0, -1))
	# shoulder housings, back plate, stacks
	k.paint(DARK)
	for s: float in [-1.0, 1.0]:
		k.tube(Vector3(s * 0.56, 2.0, 0), Vector3(s * 1.08, 2.0, 0), 0.3, 0.26, 10)
		k.paint(STEEL)
		k.tube(Vector3(s * 0.34, 2.05, 0.36), Vector3(s * 0.34, 2.55, 0.4), 0.09, 0.075, 8)
		k.paint(DARK)
	k.paint(Color(0.26, 0.3, 0.23))
	k.slab(Vector3(0, 1.72, 0.44), Vector3(0.9, 0.66, 0.16), 0, 0.06)
	k.paint(STEEL)
	for s2: float in [-1.0, 1.0]:
		k.hose([Vector3(s2 * 0.5, 1.4, 0.36), Vector3(s2 * 0.6, 1.25, 0.2), Vector3(s2 * 0.48, 1.18, 0.0)], 0.05, 6)
	k.tube(Vector3(0, 2.14, -0.05), Vector3(0, 2.26, -0.08), 0.16, 0.14, 8, false, false)
	# stumps: glowing cuts that only show once a limb is gone
	for limb: String in LIMB:
		var j: Vector3 = JOINT[LIMB[limb][0]]
		k.bone = B.TORSO if limb.begins_with("arm") else B.PELVIS
		k.paint(Color(0.08, 0.06, 0.05), LIMB[limb][1])
		if limb.begins_with("arm"):
			var sx := signf(j.x)
			k.tube(Vector3(j.x + sx * 0.2, j.y, 0), Vector3(j.x + sx * 0.235, j.y, 0), 0.2, 0.16, 8)
		else:
			k.tube(Vector3(j.x, j.y - 0.19, 0), Vector3(j.x, j.y - 0.225, 0), 0.17, 0.13, 8)
	# the head: a small box with one eye slit
	k.bone = B.HEAD
	k.paint(Color(0.3, 0.36, 0.26))
	k.slab(Vector3(0, 2.42, -0.16), Vector3(0.46, 0.34, 0.48), 0, 0.08)
	k.paint(Color(0.05, 0.05, 0.05))
	k.box(Vector3(0, 2.43, -0.4), Vector3(0.38, 0.13, 0.03))
	k.paint(Color(0.2, 0.12, 0.05), 1)
	k.box(Vector3(0, 2.43, -0.42), Vector3(0.3, 0.06, 0.02))
	k.paint(STEEL)
	k.tube(Vector3(0.16, 2.58, 0.0), Vector3(0.2, 2.86, 0.06), 0.015, 0.01, 4)
	k.box(Vector3(-0.14, 2.61, -0.05), Vector3(0.12, 0.05, 0.16))


## One arm or leg. With skinned off it is built around its own joint, for the
## piece that falls away when it is cut.
static func build_limb(k: MeshKit, limb: String, skinned: bool) -> void:
	var first: int = LIMB[limb][0]
	var s := -1.0 if limb.ends_with("_l") else 1.0
	if not skinned:
		k.push(Transform3D(Basis.IDENTITY, -JOINT[first]))
	if limb.begins_with("arm"):
		k.bone = first
		k.paint(GREEN)
		k.tube(Vector3(s * 0.9, 1.98, 0), Vector3(s * 0.92, 1.45, 0), 0.19, 0.16, 8)
		k.paint(STEEL)
		k.tube(Vector3(s * 0.76, 1.45, 0), Vector3(s * 1.08, 1.45, 0), 0.17, 0.17, 8)
		k.bone = first + 1
		k.paint(GREEN)
		k.slab(Vector3(s * 0.93, 1.1, 0), Vector3(0.38, 0.6, 0.42), 1, 0.08)
		k.paint(STEEL)
		k.tube(Vector3(s * 0.93, 1.35, 0.26), Vector3(s * 0.93, 0.85, 0.26), 0.055, 0.055, 6)
		k.tube(Vector3(s * 0.93, 0.95, 0.26), Vector3(s * 0.93, 0.62, 0.2), 0.035, 0.035, 6)
		# the pile-driver head
		k.paint(DARK)
		k.slab(Vector3(s * 0.94, 0.7, -0.02), Vector3(0.48, 0.3, 0.56), 1, 0.07)
		k.paint(HAZARD)
		k.box(Vector3(s * 0.94, 0.86, -0.02), Vector3(0.5, 0.05, 0.58))
		k.paint(RUSTY)
		k.box(Vector3(s * 0.94, 0.54, -0.02), Vector3(0.36, 0.06, 0.44))
	else:
		k.bone = first
		k.paint(GREEN)
		k.tube(Vector3(s * 0.42, 1.08, 0), Vector3(s * 0.44, 0.66, 0), 0.19, 0.16, 8)
		k.slab(Vector3(s * 0.44, 0.88, -0.17), Vector3(0.3, 0.36, 0.1), 1, 0.05)
		k.paint(STEEL)
		k.tube(Vector3(s * 0.28, 0.63, 0), Vector3(s * 0.6, 0.63, 0), 0.16, 0.16, 8)
		k.bone = first + 1
		k.paint(GREEN)
		k.slab(Vector3(s * 0.45, 0.38, 0.0), Vector3(0.32, 0.5, 0.36), 1, 0.07)
		k.paint(STEEL)
		k.tube(Vector3(s * 0.45, 0.6, 0.2), Vector3(s * 0.45, 0.2, 0.22), 0.04, 0.04, 6)
		k.bone = first + 2
		k.paint(DARK)
		k.slab(Vector3(s * 0.46, 0.08, -0.08), Vector3(0.42, 0.16, 0.66), 2, 0.05)
		k.paint(RUSTY)
		k.box(Vector3(s * 0.46, 0.13, -0.3), Vector3(0.44, 0.08, 0.14))
	if not skinned:
		k.pop()


func actuator_world() -> Vector3:
	return global_transform * ACTUATOR


func shield_world() -> Transform3D:
	return _shield.global_transform if _shield != null else global_transform


## The shield has taken its nth hit: one more crack lights.
func crack(n: int) -> void:
	_cracks = n
	_crack_heat = 1.0


func drop_shield() -> void:
	if _shield != null:
		_shield.queue_free()
		_shield = null


func joint_world(limb: String) -> Vector3:
	return skel.global_transform * skel.get_bone_global_pose(LIMB[limb][0]).origin


func eye_world() -> Vector3:
	return skel.global_transform * (skel.get_bone_global_pose(B.HEAD) * Vector3(0, 0.23, -0.34))


func core_world() -> Vector3:
	return skel.global_transform * (skel.get_bone_global_pose(B.TORSO) * Vector3(0, 0.34, -0.46))


func fist_world(right: bool) -> Vector3:
	return skel.global_transform * (skel.get_bone_global_pose(B.FORE_R if right else B.FORE_L) * Vector3(0, -0.85, 0))


## A limb has been cut: hide it and light the stump.
func cut(limb: String) -> void:
	_cut[limb] = true
	_stump[limb] = 1.0
	skel.set_bone_pose_scale(LIMB[limb][0], Vector3.ONE * 0.001)


func lose_head() -> void:
	_head_off = true
	skel.set_bone_pose_scale(B.HEAD, Vector3.ONE * 0.001)


# -------------------------------------------------------------------- frame

func sync(r: RobotSim, T: Tuning, dt: float) -> void:
	_t += dt
	position = r.pos - Vector3(0, SINK, 0)
	rotation.y = r.yaw
	var st := r.st
	var w := _want
	for key: String in w:
		w[key] = 0.0
	var rate := 9.0
	var crawl := r.crawling()
	# the walk cycle, tied to the ground it has covered
	var stride := 1.3 if st == RobotSim.St.RAM else (0.6 if crawl else 0.95)
	var c := (float(r._step_side) + clampf(r.walk_dist / stride, 0.0, 1.0)) * 0.5 + 0.25
	var sw := sin(c * TAU)
	var moving := clampf(r.speed / 0.8, 0.0, 1.0)
	var angry := 0.0
	if not r.alive:
		_dead_k = minf(_dead_k + dt * 1.6, 1.0)
		var k := 1.0 - pow(1.0 - _dead_k, 3.0)
		w["dy"] = -0.62 * k
		w["lean"] = (1.2 if _seed > 0.4 else -0.9) * k
		w["roll"] = (0.5 - _seed) * 1.2 * k
		w["torso"] = 0.35 * k
		w["head"] = 0.6 * k
		w["arm_l"] = 0.5 * k
		w["arm_r"] = 0.2 * k
		w["leg_l"] = 1.1 * k
		w["leg_r"] = 0.7 * k
		w["knee_l"] = 2.0 * k
		w["knee_r"] = 1.7 * k
		rate = 14.0
	elif crawl:
		var reach := sw * moving
		w["dy"] = -0.6
		w["dz"] = 0.5
		w["lean"] = 1.2
		w["head"] = -1.0
		w["arm_l"] = 2.15 + reach * 0.35
		w["arm_r"] = 2.15 - reach * 0.35
		w["elbow_l"] = 0.2 + maxf(-reach, 0.0) * 0.6
		w["elbow_r"] = 0.2 + maxf(reach, 0.0) * 0.6
		w["leg_l"] = -0.25
		w["leg_r"] = -0.25
		w["roll"] = reach * 0.08
		if st == RobotSim.St.WINDUP:
			var k2 := r.windup_k()
			w["lean"] = 1.2 - 0.5 * k2
			w["arm_l"] = 2.15 + 0.9 * k2
			w["arm_r"] = 2.15 + 0.9 * k2
			w["head"] = -1.0 - 0.3 * k2
			angry = k2
		elif st == RobotSim.St.SLAM:
			w["lean"] = 1.35
			w["arm_l"] = 1.7
			w["arm_r"] = 1.7
			rate = 30.0
			angry = 1.0
		elif st == RobotSim.St.STAGGER:
			w["lean"] = 1.35
			w["head"] = -0.3
			w["roll"] = 0.25 * sin(_t * 9.0)
	else:
		match st:
			RobotSim.St.WINDUP:
				var k3 := r.windup_k()
				var e := 1.0 - pow(1.0 - k3, 2.0)
				w["arm_l"] = 0.2 + 2.75 * e
				w["arm_r"] = 0.2 + 2.75 * e
				w["elbow_l"] = 0.35 * e
				w["elbow_r"] = 0.35 * e
				w["torso"] = -0.3 * e
				w["dy"] = -0.1 * e
				w["head"] = 0.35
				w["spread"] = 0.12 * e
				angry = k3
				rate = 12.0
			RobotSim.St.SLAM:
				w["arm_l"] = 1.05
				w["arm_r"] = 1.05
				w["torso"] = 0.75
				w["lean"] = 0.2
				w["dy"] = -0.22
				w["head"] = -0.3
				rate = 38.0
				angry = 1.0
			RobotSim.St.RECOVER:
				var k4 := clampf(1.0 - r.st_t / T.robot_recover, 0.0, 1.0)
				w["arm_l"] = 1.05 * k4
				w["arm_r"] = 1.05 * k4
				w["torso"] = 0.75 * k4
				w["dy"] = -0.22 * k4
				rate = 5.0
			RobotSim.St.STAGGER:
				var k5 := clampf(1.0 - r.st_t / (T.shield_stagger if kind == "carrier" else T.robot_stagger), 0.0, 1.0)
				w["torso"] = -0.5 * k5
				w["lean"] = -0.12 * k5
				w["twist"] = 0.5 * k5 * (1.0 if _seed > 0.5 else -1.0)
				w["arm_l"] = -0.7 * k5
				w["arm_r"] = -0.4 * k5
				w["spread"] = 0.5 * k5
				w["head"] = -0.4 * k5
				w["leg_l"] = -0.3 * k5
				w["knee_r"] = 0.4 * k5
				rate = 16.0
			RobotSim.St.AIM:
				var ka := r.windup_k()
				w["arm_r"] = 1.5
				w["elbow_r"] = 0.05
				w["torso"] = 0.12
				w["dy"] = -0.12
				w["head"] = 0.1
				angry = ka
				rate = 10.0
			RobotSim.St.RAM_WINDUP:
				var k7 := r.windup_k()
				w["torso"] = 0.5 * k7
				w["lean"] = 0.2 * k7
				w["dy"] = -0.18 * k7
				w["head"] = -0.5 * k7
				w["leg_r"] = -0.5 * maxf(sin(_t * 9.0), 0.0) * k7
				w["knee_r"] = 0.6 * maxf(sin(_t * 9.0), 0.0) * k7
				angry = k7
			_:
				var run := st == RobotSim.St.RAM
				var amp := (0.75 if run else 0.48) * moving
				w["leg_l"] = sw * amp
				w["leg_r"] = -sw * amp
				w["knee_l"] = maxf(cos(c * TAU), 0.0) * (1.1 if run else 0.75) * moving
				w["knee_r"] = maxf(-cos(c * TAU), 0.0) * (1.1 if run else 0.75) * moving
				w["dy"] = -absf(sw) * 0.06 * moving
				w["roll"] = sw * 0.05 * moving
				w["twist"] = -sw * 0.12 * moving
				w["arm_l"] = -sw * 0.28 * moving
				w["arm_r"] = sw * 0.28 * moving
				w["elbow_l"] = 0.15
				w["elbow_r"] = 0.15
				w["torso"] = 0.55 if run else 0.06
				w["lean"] = 0.2 if run else 0.0
				w["head"] = -0.4 if run else 0.0
				angry = 1.0 if run else 0.0
				rate = 14.0
	if kind == "carrier" and r.alive:
		# it carries its shield out in front on its left arm and its gun low on its right
		if r.shield:
			w["arm_l"] = 1.2 + r.shield_open * 0.5
			w["elbow_l"] = 0.25
			w["spread"] = r.shield_open * 0.5
		if st != RobotSim.St.AIM and st != RobotSim.St.WINDUP and st != RobotSim.St.SLAM:
			w["arm_r"] = 1.05
			w["elbow_r"] = 0.35
	var blend := 1.0 - exp(-dt * rate)
	for key2: String in _p:
		_p[key2] = lerpf(_p[key2], w[key2], blend)
	_pose(angry if r.alive else 0.0)
	# lights: the eye, the core, the cooling stumps, the white of a hit
	var shake := 0.0
	if r.alive and angry > 0.7:
		shake = sin(_t * 60.0) * 0.012 * angry
	skel.position = Vector3(shake, 0, 0)
	eye_color = EYE_CALM.lerp(EYE_ANGRY, clampf(angry * 1.4, 0.0, 1.0))
	eye_power = 0.0
	if r.alive and not _head_off:
		eye_power = 1.0 + angry * (0.9 + 0.6 * sin(_t * 30.0))
		if r.st == RobotSim.St.STAGGER:
			eye_power *= 0.5 + 0.5 * signf(sin(_t * 37.0))
	lit.set_glow(1, eye_color, eye_power)
	lit.set_glow(2, Color(1.0, 0.45, 0.12), (0.5 + 0.2 * sin(_t * 3.0 + _seed * 6.0) + angry * 0.6) if r.alive else maxf(0.6 - _dead_k * 2.0, 0.0))
	for limb: String in LIMB:
		var heat: float = _stump.get(limb, 0.0)
		if heat > 0.0:
			_stump[limb] = maxf(heat - dt / 6.0, 0.0)
		lit.set_glow(LIMB[limb][1], Color(1.0, 0.5, 0.12).lerp(Color(1.0, 0.9, 0.7), heat * heat), heat * 1.6)
	if kind == "carrier":
		# the joint: amber while it holds a shield, brighter while the shield is knocked aside
		lit.set_glow(5, Color(1.0, 0.6, 0.15), (0.9 + 0.5 * sin(_t * 6.0) + r.shield_open * 1.2) if r.shield and r.alive else 0.0)
	lit.push_glow()
	lit.put(&"flash", r.flash * 0.75)
	if _shield != null:
		if not r.shield:
			drop_shield()
		else:
			_shield.rotation.y = r.shield_open * 1.2
			_shield.position = SHIELD_HINGE + Vector3(0, float(_p["dy"]), 0)
			_crack_heat = maxf(_crack_heat - dt * 0.8, 0.0)
			for i in 3:
				var on := 1.0 if i < _cracks else 0.0
				var fresh := _crack_heat if i == _cracks - 1 else 0.0
				_shield_lit.set_glow(i + 1, Color(0.55, 0.85, 1.0).lerp(Color.WHITE, fresh), on * (0.9 + 1.6 * fresh))
			_shield_lit.push_glow()
			_shield_lit.put(&"flash", r.flash * 0.75)


func _pose(angry: float) -> void:
	var p := _p
	skel.set_bone_pose_position(B.PELVIS, JOINT[B.PELVIS] + Vector3(0, p["dy"], p["dz"]))
	_rot(B.PELVIS, -p["lean"], 0.0, p["roll"])
	_rot(B.TORSO, -p["torso"], p["twist"], 0.0)
	_rot(B.HEAD, -p["head"], p["head_yaw"], 0.0)
	_rot(B.ARM_L, p["arm_l"], 0.0, -p["spread"] - 0.04)
	_rot(B.ARM_R, p["arm_r"], 0.0, p["spread"] + 0.04)
	_rot(B.FORE_L, p["elbow_l"], 0.0, 0.0)
	_rot(B.FORE_R, p["elbow_r"], 0.0, 0.0)
	_rot(B.THIGH_L, p["leg_l"], 0.0, 0.0)
	_rot(B.THIGH_R, p["leg_r"], 0.0, 0.0)
	_rot(B.SHIN_L, -p["knee_l"], 0.0, 0.0)
	_rot(B.SHIN_R, -p["knee_r"], 0.0, 0.0)
	# feet stay flat on the floor
	var flat := float(p["lean"])
	_rot(B.FOOT_L, p["knee_l"] - p["leg_l"] + flat, 0.0, -p["roll"])
	_rot(B.FOOT_R, p["knee_r"] - p["leg_r"] + flat, 0.0, -p["roll"])


func _rot(bone: int, x: float, y: float, z: float) -> void:
	skel.set_bone_pose_rotation(bone, Quaternion.from_euler(Vector3(x, y, z)))
