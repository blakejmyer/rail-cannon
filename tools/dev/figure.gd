extends Node3D
## The Tanker by herself, to check the rig: one pose seen from several sides
## in a row, under plain bright light.
##
##   SCENE=res://tools/dev/figure.tscn tools/dev/look.sh pose=walking t=0.4 turns=0,90,180,225 out=/tmp/f.png
##
## pose: rest (the T-pose), or the name of any clip in the kit; t is the time
## into it. grip=1 also closes the hands. Not part of the game.

var _frames := 0
var _lights := Lights.new()
var _figs: Array[Tanker] = []


func _ready() -> void:
	Shaders.setup()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.32, 0.35)
	add_child(env)
	_lights.ambient = Color(0.95, 0.95, 0.95)
	_lights.shafts = 0.0
	_lights.fog_range = Vector4(900, 1000, 900, 1000)
	var turns := (G.arg("turns") if G.arg("turns") != "" else "0,90,180,225").split(",")
	var gap := float(G.arg("gap")) if G.arg("gap") != "" else 2.1
	var pose := G.arg("pose") if G.arg("pose") != "" else "rest"
	var t := float(G.arg("t")) if G.arg("t") != "" else 0.0
	if G.arg("show") == "cannon":
		# the rail cannon by itself instead
		var look := Lit.new("cannon")
		for i in turns.size():
			var holder := Node3D.new()
			add_child(holder)
			holder.position = Vector3((i - (turns.size() - 1) * 0.5) * gap, 1.0, 0)
			holder.rotation.y = deg_to_rad(float(turns[i]))
			for part: String in ["body", "hatch", "cassette"]:
				var mi := MeshInstance3D.new()
				mi.mesh = load("res://assets/models/cannon_%s.res" % part)
				mi.position.z = 0.3
				look.dress(mi)
				holder.add_child(mi)
		turns.clear()
	for i in turns.size():
		var f := Tanker.new()
		add_child(f)
		f.position = Vector3((i - (turns.size() - 1) * 0.5) * gap, 0, 0)
		f.rotation.y = deg_to_rad(float(turns[i]))
		f.begin()
		if pose != "rest":
			f.load_clip(pose)
			f.blend(pose, t, 1.0)
		f.apply()
		if G.arg("grip") != "":
			f.curl("Left", float(G.arg("grip")))
			f.curl("Right", float(G.arg("grip")))
		_figs.append(f)
	if not _figs.is_empty():
		print("tris ", _figs[0].tris)
	var cam := Camera3D.new()
	cam.fov = 20.0
	add_child(cam)
	var width := gap * maxi(turns.size(), int(G.arg("count")) if G.arg("count") != "" else 1)
	var size := get_viewport().get_visible_rect().size
	var dist := maxf(width / size.aspect(), 2.25) * 0.5 / tan(deg_to_rad(10.0)) * 1.04
	var mid := float(G.arg("mid")) if G.arg("mid") != "" else 1.0
	if G.arg("zoom") != "":
		dist /= float(G.arg("zoom"))
	cam.look_at_from_position(Vector3(0, mid + float(G.arg("high") if G.arg("high") != "" else "0.0"), dist), Vector3(0, mid, 0))
	_lights.point(Lights.SPARE, Vector3(4, 5, 8), 40.0, Color(1, 1, 1), 0.55)


func _process(_dt: float) -> void:
	RenderingServer.render_loop_enabled = _frames >= 1
	_lights.apply()
	_frames += 1
	if _frames == 6:
		var out := G.arg("out") if G.arg("out") != "" else "/tmp/figure.png"
		get_viewport().get_texture().get_image().save_png(out)
		print("saved ", out)
		get_tree().quit()
