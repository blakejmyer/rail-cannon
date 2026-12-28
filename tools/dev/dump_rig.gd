extends SceneTree
func _init() -> void:
	var scene: Node3D = (load("res://addons/ps1_kit/mixamo/female/idle.fbx") as PackedScene).instantiate()
	_tree(scene, 0)
	var sk: Skeleton3D = scene.find_child("Skeleton3D", true, false)
	print("skeleton xform ", sk.transform, " parent ", sk.get_parent().name, " ", (sk.get_parent() as Node3D).transform)
	for i in sk.get_bone_count():
		var g := sk.get_bone_global_rest(i)
		print(i, " ", sk.get_bone_name(i), " parent=", sk.get_bone_parent(i), " pos=", g.origin, " x=", g.basis.x.normalized().snapped(Vector3.ONE*0.01), " y=", g.basis.y.normalized().snapped(Vector3.ONE*0.01), " z=", g.basis.z.normalized().snapped(Vector3.ONE*0.01))
	var mi: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	print("mesh ", mi.name, " xf ", mi.transform, " aabb ", mi.mesh.get_aabb(), " skin ", mi.skin, " skel path ", mi.skeleton)
	var skin: Mesh = load("res://addons/ps1_kit/body/base/base_skin.res")
	print("base skin aabb ", skin.get_aabb(), " surfaces ", skin.get_surface_count())
	for s in skin.get_surface_count():
		var arr := skin.surface_get_arrays(s)
		print(" surf ", s, " verts ", (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), " idx ", (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if arr[Mesh.ARRAY_INDEX] != null else -1, " mat ", skin.surface_get_material(s), " name ", skin.surface_get_name(s))
	if mi.skin:
		for b in mi.skin.get_bind_count():
			if b < 4:
				print(" bind ", b, " ", mi.skin.get_bind_name(b), " bone ", mi.skin.get_bind_bone(b), " ", mi.skin.get_bind_pose(b))
	for clip in ["walking", "idle", "fast_run", "pistol_walk", "pistol_aim_idle", "firing_rifle", "hit_reaction", "standing_react_death_right", "crouching_idle", "sneak_walk", "crouching_walk"]:
		var a := MixamoLibrary.load_clip("res://addons/ps1_kit/mixamo/female/" + clip + ".fbx")
		var ht := MixamoLibrary.hips_track(a)
		print(clip, " len=", a.length, " tracks=", a.get_track_count(), " hips z first/last ", ht[0] if ht.size() else Vector2.ZERO, ht[ht.size()-1] if ht.size() else Vector2.ZERO)
	quit()

func _tree(n: Node, d: int) -> void:
	print("  ".repeat(d), n.name, " [", n.get_class(), "]", (" " + str((n as Node3D).transform)) if n is Node3D else "")
	if n is Skeleton3D:
		return
	for c in n.get_children():
		_tree(c, d + 1)
