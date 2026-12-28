extends SceneTree
## Writes the kit skeleton's bones (name, parent, rest pose in metres) to
## tools/models/kit_skeleton.json, for the Python tools that fit a new figure
## to it:
##
##   godot --headless --path . --script tools/models/dump_skeleton.gd

func _init() -> void:
	var scene: Node3D = (load("res://addons/ps1_kit/mixamo/female/idle.fbx") as PackedScene).instantiate()
	var sk: Skeleton3D = scene.find_child("Skeleton3D", true, false)
	var bones: Array = []
	for i in sk.get_bone_count():
		var g := sk.get_bone_global_rest(i)
		var b := g.basis.orthonormalized()
		var o := g.origin * 100.0      # the skeleton's unit is a centimetre drawn as a metre
		bones.append({
			"name": sk.get_bone_name(i), "parent": sk.get_bone_parent(i),
			"origin": [o.x, o.y, o.z],
			"x": [b.x.x, b.x.y, b.x.z], "y": [b.y.x, b.y.y, b.y.z], "z": [b.z.x, b.z.y, b.z.z],
		})
	var f := FileAccess.open("res://tools/models/kit_skeleton.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"bones": bones}, "\t"))
	f.close()
	print("wrote ", bones.size(), " bones")
	scene.free()
	quit()
