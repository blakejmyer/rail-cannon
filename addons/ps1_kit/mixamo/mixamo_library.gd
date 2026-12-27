class_name MixamoLibrary
extends RefCounted
## Loads Mixamo FBX clips into an AnimationLibrary, one clip per file, named
## after the file. Every clip in mixamo/female and mixamo/male shares the one
## Mixamo skeleton, so any mesh rigged by Mixamo (or skinned onto
## mixamo/female/idle.fbx by tools/bake_skin.gd) can play all of them.
##
##   var lib := MixamoLibrary.load_dir(MixamoLibrary.FEMALE, ["idle", "walking"])
##   anim_player.add_animation_library("", lib)

const FEMALE := "res://addons/ps1_kit/mixamo/female/"
const MALE := "res://addons/ps1_kit/mixamo/male/"
## The rigged base figure: the one female clip exported with its skin.
const BASE := FEMALE + "idle.fbx"
## Mixamo reads a metre-scale OBJ as centimetres: scale an imported figure by this.
const FBX_SCALE := 100.0


## Every FBX in dir as a clip. Clips named in loops loop; clips in loops or
## pinned have the hips held over the origin (the game moves the body, not the
## animation). before_pin(clip_name, anim), if given, sees each clip before
## pinning, e.g. to read root travel with hips_track().
static func load_dir(dir: String, loops: Array = [], pinned: Array = [], pin_all := false,
		before_pin := Callable()) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	for f in DirAccess.get_files_at(dir):
		# exported builds list the .import stubs rather than the source files
		f = f.trim_suffix(".import")
		if not f.ends_with(".fbx") or lib.has_animation(f.get_basename()):
			continue
		var clip := f.get_basename()
		var anim := load_clip(dir + f)
		if anim == null:
			continue
		if clip in loops or pin_all:
			anim.loop_mode = Animation.LOOP_LINEAR
		if before_pin.is_valid():
			before_pin.call(clip, anim)
		if clip in loops or clip in pinned or pin_all:
			pin_hips(anim)
		lib.add_animation(clip, anim)
	return lib


## The first animation in one FBX, as a fresh copy (null if it has none).
static func load_clip(path: String, loop := false, pin := false) -> Animation:
	var src: Node = (load(path) as PackedScene).instantiate()
	var ap: AnimationPlayer = src.find_child("AnimationPlayer", true, false)
	var anim: Animation = null
	if ap and ap.get_animation_list().size() > 0:
		anim = ap.get_animation(ap.get_animation_list()[0]).duplicate()
		if loop:
			anim.loop_mode = Animation.LOOP_LINEAR
		if pin:
			pin_hips(anim)
	src.free()
	return anim


## Hold the hips over the origin in the ground plane (keeps the bob).
static func pin_hips(anim: Animation) -> void:
	for t in anim.get_track_count():
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D and String(anim.track_get_path(t)).ends_with("Hips"):
			for k in anim.track_get_key_count(t):
				var v: Vector3 = anim.track_get_key_value(t, k)
				anim.track_set_key_value(t, k, Vector3(0.0, v.y, 0.0))


## (time, forward travel along +Z) of the hips, read before pinning: how far a
## one-shot such as a roll carries the body, so the game can move it to match.
static func hips_track(anim: Animation) -> PackedVector2Array:
	var out := PackedVector2Array()
	for t in anim.get_track_count():
		if anim.track_get_type(t) == Animation.TYPE_POSITION_3D and String(anim.track_get_path(t)).ends_with("Hips"):
			for k in anim.track_get_key_count(t):
				var v: Vector3 = anim.track_get_key_value(t, k)
				out.append(Vector2(anim.track_get_key_time(t, k), v.z))
	return out


## A node riding on a hand bone, turned so a prop modelled barrel +X, top +Y
## points along the fingers with its top to the thumb. Props parented to it
## are in metres (the bone is in the FBX's centimetres).
static func hand_grip(skeleton: Skeleton3D, bone := "mixamorig_RightHand") -> Node3D:
	var hand := BoneAttachment3D.new()
	hand.bone_name = bone
	skeleton.add_child(hand)
	var grip := Node3D.new()
	hand.add_child(grip)
	# In the T-pose the right hand's fingers point along -X with the thumb forward (+Z).
	var rest := skeleton.get_bone_global_rest(skeleton.find_bone(bone)).basis.orthonormalized()
	var want := Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0))
	grip.basis = (rest.inverse() * want).scaled(Vector3.ONE * 0.01)
	return grip
