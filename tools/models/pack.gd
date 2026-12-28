extends SceneTree
## Packs a mesh written by the Python model tools (an .rcm file) into a Godot
## mesh resource:
##
##   godot --headless --path . --script tools/models/pack.gd -- in=/tmp/m/tanker.rcm out=res://assets/models/tanker.res
##
## The header's "meta" is kept on the mesh as metadata "info".

func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var f := FileAccess.open(args["in"], FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "RCM1":
		push_error("not an .rcm file: %s" % args.get("in", ""))
		quit(1)
		return
	var head: Dictionary = JSON.parse_string(f.get_buffer(f.get_32()).get_string_from_utf8())
	var start := f.get_position()
	var raw := {}
	for key: String in head["arrays"]:
		var d: Dictionary = head["arrays"][key]
		f.seek(start + int(d["offset"]))
		var bytes := f.get_buffer(int(d["bytes"]))
		raw[key] = bytes.to_float32_array() if d["kind"] == "f" else bytes.to_int32_array()
	var n: int = raw["pos"].size() / 3
	var pos := PackedVector3Array()
	var normal := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var colour := PackedColorArray()
	pos.resize(n)
	normal.resize(n)
	uv.resize(n)
	uv2.resize(n)
	colour.resize(n)
	var p: PackedFloat32Array = raw["pos"]
	var nn: PackedFloat32Array = raw["normal"]
	var st: PackedFloat32Array = raw["uv"]
	var glow: PackedFloat32Array = raw.get("glow", PackedFloat32Array())
	var tint: PackedFloat32Array = raw.get("colour", PackedFloat32Array())
	for i in n:
		pos[i] = Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2])
		normal[i] = Vector3(nn[i * 3], nn[i * 3 + 1], nn[i * 3 + 2])
		uv[i] = Vector2(st[i * 2], st[i * 2 + 1])
		uv2[i] = Vector2(glow[i * 2], glow[i * 2 + 1]) if not glow.is_empty() else Vector2.ZERO
		colour[i] = Color(tint[i * 3], tint[i * 3 + 1], tint[i * 3 + 2]) if not tint.is_empty() else Color.WHITE
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = normal
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = colour
	# the tools wind triangles anticlockwise, as glTF does; Godot's fronts are clockwise
	var index: PackedInt32Array = raw["index"]
	for i in range(0, index.size(), 3):
		var swap := index[i + 1]
		index[i + 1] = index[i + 2]
		index[i + 2] = swap
	arr[Mesh.ARRAY_INDEX] = index
	if raw.has("bones"):
		arr[Mesh.ARRAY_BONES] = raw["bones"]
		arr[Mesh.ARRAY_WEIGHTS] = raw["weights"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.set_meta(&"info", head.get("meta", {}))
	var out: String = args["out"]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out.get_base_dir()))
	var err := ResourceSaver.save(mesh, out, ResourceSaver.FLAG_COMPRESS)
	print("packed ", out, ": ", n, " vertices, ", raw["index"].size() / 3, " triangles", "" if err == OK else " FAILED %d" % err)
	quit(0 if err == OK else 1)
