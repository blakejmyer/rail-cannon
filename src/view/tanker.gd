class_name Tanker
extends Node3D
## The player's figure: the Tanker in her armoured suit, on the kit's skeleton.
##
## The sculpt came with no bones. tools/models/tanker.py reduced it, gave it
## one texture and worked out its skin weights; this builds the skeleton it
## was weighted for: the kit's bones, each keeping the direction it has in the
## kit but moved to where that joint is in her suit. Because the directions
## match, every Mixamo clip in the kit plays on her unchanged. Only the height
## of the hips is rescaled, since her legs are a little shorter.
##
## Poses are blended here by hand so the walk can be locked to the ground she
## covers, and so the spine, arms and hands can be placed afterwards.
## She faces +Z with her left arm along +X, in metres.

const MESH := "res://assets/models/tanker.res"
const CLIP_DIR := "res://addons/ps1_kit/mixamo/female/"
## The kit's skeleton counts in hundredths of these units.
const KIT_UNIT := 100.0
const ONCE := ["standing_react_death_right", "hit_reaction", "stand_to_roll"]

var skel: Skeleton3D
var body: MeshInstance3D
var look: Lit
var tris := 0
## Natural length of one step of the walking clip, in metres.
var step_length := 0.7
## Where in the walking clip the left foot lands.
var strike := 0.0

var _b := {}
var _clips := {}
var _rest_q: Array[Quaternion] = []
var _rest_global: Array[Basis] = []
var _q: Array[Quaternion] = []
var _hips := Vector3.ZERO
var _rest_hips := Vector3.ZERO
var _kit_hips := Vector3.ZERO
var _leg_scale := 1.0


func _ready() -> void:
	var mesh: ArrayMesh = load(MESH)
	var info: Dictionary = mesh.get_meta(&"info")
	_build_skeleton(info["joints"])
	body = MeshInstance3D.new()
	body.mesh = mesh
	skel.add_child(body)
	body.skin = skel.create_skin_from_rest_transforms()
	body.skeleton = NodePath("..")
	look = Lit.new("tanker")
	look.put(&"wrap", 0.3)
	look.dress(body, 4.0)
	tris = (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func _build_skeleton(joints: Dictionary) -> void:
	var src: Node3D = (load(MixamoLibrary.BASE) as PackedScene).instantiate()
	var kit: Skeleton3D = src.find_child("Skeleton3D", true, false)
	skel = Skeleton3D.new()
	add_child(skel)
	var globals: Array[Transform3D] = []
	for i in kit.get_bone_count():
		var bone := kit.get_bone_name(i)
		var parent := kit.get_bone_parent(i)
		skel.add_bone(bone)
		skel.set_bone_parent(i, parent)
		var at: Array = joints[bone]
		var g := Transform3D(kit.get_bone_global_rest(i).basis.orthonormalized(), Vector3(at[0], at[1], at[2]))
		globals.append(g)
		var local := g if parent < 0 else globals[parent].affine_inverse() * g
		skel.set_bone_rest(i, local)
		skel.set_bone_pose_position(i, local.origin)
		skel.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())
		_b[bone.trim_prefix("mixamorig_")] = i
		_rest_q.append(local.basis.get_rotation_quaternion())
		_rest_global.append(g.basis)
		_q.append(_rest_q[i])
	_rest_hips = skel.get_bone_rest(_b["Hips"]).origin
	_kit_hips = kit.get_bone_rest(_b["Hips"]).origin * KIT_UNIT
	var kit_leg := (kit.get_bone_global_rest(_b["LeftUpLeg"]).origin.y - kit.get_bone_global_rest(_b["LeftFoot"]).origin.y) * KIT_UNIT
	_leg_scale = (globals[_b["LeftUpLeg"]].origin.y - globals[_b["LeftFoot"]].origin.y) / kit_leg
	_hips = _rest_hips
	src.free()


func bone(name: String) -> int:
	return _b[name]


# ------------------------------------------------------------------- clips

func load_clip(name: String) -> void:
	var anim := MixamoLibrary.load_clip(CLIP_DIR + name + ".fbx")
	var rot := {}
	var hips := -1
	for t in anim.get_track_count():
		var path := anim.track_get_path(t)
		if path.get_subname_count() == 0:
			continue
		var b := skel.find_bone(path.get_subname(0))
		if b < 0:
			continue
		if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			rot[b] = t
		elif anim.track_get_type(t) == Animation.TYPE_POSITION_3D and b == _b["Hips"]:
			hips = t
	anim.loop_mode = Animation.LOOP_NONE if name in ONCE else Animation.LOOP_LINEAR
	var start := Vector3.ZERO
	if hips >= 0:
		start = anim.position_track_interpolate(hips, 0.0) * KIT_UNIT
	_clips[name] = {"anim": anim, "rot": rot, "hips": hips, "len": anim.length, "start": start, "travel": name == "standing_react_death_right"}


func clip_length(name: String) -> float:
	return _clips[name]["len"]


## Back to the T-pose she was weighted in; blends are laid over this.
func begin() -> void:
	for i in _q.size():
		_q[i] = _rest_q[i]
	_hips = _rest_hips


## Lays a clip over the pose so far at a strength from 0 to 1. part picks the
## bones: 0 all, 1 hips and legs, 2 everything above the hips.
func blend(name: String, time: float, w: float, part := 0) -> void:
	if w <= 0.001:
		return
	var c: Dictionary = _clips[name]
	var anim: Animation = c["anim"]
	var t := fposmod(time, c["len"]) if anim.loop_mode == Animation.LOOP_LINEAR else clampf(time, 0.0, float(c["len"]) - 0.001)
	var rot: Dictionary = c["rot"]
	var first_leg: int = _b["LeftUpLeg"]
	for b: int in rot:
		var upper := b > 0 and b < first_leg
		if (part == 1 and upper) or (part == 2 and not upper):
			continue
		var q := anim.rotation_track_interpolate(rot[b], t)
		_q[b] = q if w >= 0.999 else _q[b].slerp(q, w)
	if int(c["hips"]) >= 0 and part != 2:
		# her legs are shorter than the kit's: the hips rise and fall, and
		# travel, in proportion
		var p := anim.position_track_interpolate(c["hips"], t) * KIT_UNIT
		var from: Vector3 = c["start"]
		var out := Vector3(0, _rest_hips.y + (p.y - _kit_hips.y) * _leg_scale, 0)
		if c["travel"]:
			out.x = (p.x - from.x) * _leg_scale
			out.z = (p.z - from.z) * _leg_scale
		_hips = out if w >= 0.999 else _hips.lerp(out, w)


## Puts a bone back to the T-pose (before IK, so that it starts steady).
func rest(name: String) -> void:
	_q[_b[name]] = _rest_q[_b[name]]


## Writes the blended pose to the skeleton.
func apply() -> void:
	for i in _q.size():
		skel.set_bone_pose_rotation(i, _q[i])
	skel.set_bone_pose_position(_b["Hips"], _hips)


## Finds where in the walking clip the left foot lands, and how long a step is.
func measure_walk(clip := "walking") -> void:
	var c: Dictionary = _clips[clip]
	var best := -1.0e9
	var lo := 1.0e9
	var n := 48
	for i in n:
		var t: float = float(c["len"]) * i / n
		begin()
		blend(clip, t, 1.0)
		apply()
		var z := skel.get_bone_global_pose(_b["LeftFoot"]).origin.z
		if z > best:
			best = z
			strike = t
		lo = minf(lo, z)
	step_length = best - lo


# ------------------------------------------------------------ after the clips

## Turns a bone about the figure's upright axis, then leans it forward.
func turn(name: String, yaw: float, pitch: float) -> void:
	var b: int = _b[name]
	var g := skel.get_bone_global_pose(b)
	g.basis = (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * g.basis).orthonormalized()
	skel.set_bone_global_pose(b, g)


## Holds a bone at the angle it has in the T-pose, turned by extra (a turn in
## the figure's own space), whatever its parents are doing.
func hold(name: String, extra := Basis.IDENTITY) -> void:
	var b: int = _b[name]
	var parent := skel.get_bone_global_pose(skel.get_bone_parent(b)).basis.orthonormalized()
	var parent_rest := _rest_global[skel.get_bone_parent(b)]
	# the parent's turn away from its T-pose, carried over, then the extra
	var g := parent * parent_rest.inverse() * extra * _rest_global[b]
	skel.set_bone_pose_rotation(b, (parent.inverse() * g).get_rotation_quaternion())


## Two-bone IK: puts one wrist at a point in the world, the elbow toward
## pole, the fingers along fingers and the palm facing palm. Returns how far
## short of the point the arm fell, in metres (0 when it reached).
func reach(side: String, wrist: Vector3, pole: Vector3, fingers: Vector3, palm: Vector3) -> float:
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
	pm = (pm - f * pm.dot(f)).normalized()
	var m: Basis
	if side == "Right":
		m = Basis(-f, -pm, f.cross(pm))
	else:
		m = Basis(f, -pm, pm.cross(f))
	var g := skel.get_bone_global_pose(hand)
	g.basis = (m * _rest_global[hand]).orthonormalized()
	skel.set_bone_global_pose(hand, g)
	return maxf(to.length() - d, 0.0)


## Swings a bone so that its child lies toward a point.
func _aim(b: int, child: int, target: Vector3) -> void:
	var g := skel.get_bone_global_pose(b)
	var cur := (skel.get_bone_global_pose(child).origin - g.origin).normalized()
	var want := (target - g.origin).normalized()
	if cur.dot(want) > 0.999999:
		return
	g.basis = (Basis(Quaternion(cur, want)) * g.basis).orthonormalized()
	skel.set_bone_global_pose(b, g)


## Closes a hand: 0 is flat, 1 a fist. The three fingers share one chain of
## bones and curl together; the thumb folds under the palm.
func curl(side: String, amount: float) -> void:
	var s := -1.0 if side == "Left" else 1.0
	var bend := Basis(Vector3(0, 0, 1), s * amount * 1.25)
	for i in 3:
		_local_turn(_b["%sHandIndex%d" % [side, i + 1]], bend)
	_local_turn(_b[side + "HandThumb1"], Basis(Vector3(1, 0, 0), amount * 0.9))
	_local_turn(_b[side + "HandThumb2"], Basis(Vector3(0, 0, 1), s * amount * 0.5))


## Sets a bone's pose to its T-pose turned by a turn given in the figure's
## space, as if its parents were all still in the T-pose.
func _local_turn(b: int, turn_by: Basis) -> void:
	var g := _rest_global[b]
	var local := g.inverse() * turn_by * g
	skel.set_bone_pose_rotation(b, _rest_q[b] * local.get_rotation_quaternion())


## A bone's place and facing in the world.
func bone_world(name: String) -> Transform3D:
	return skel.global_transform * skel.get_bone_global_pose(_b[name])


## A point given in the T-pose (metres, her own space), carried along by a bone.
func carried(name: String, at: Vector3) -> Vector3:
	var b: int = _b[name]
	var bind := Transform3D(_rest_global[b], skel.get_bone_global_rest(b).origin)
	return skel.global_transform * skel.get_bone_global_pose(b) * bind.affine_inverse() * at
