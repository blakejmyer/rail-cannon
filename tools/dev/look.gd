extends Node3D
## A quick look at one piece of the game while it is being built:
##   godot --path . res://tools/dev/look.tscn -- what=room cam=0,3,12 at=0,2,0 out=/tmp/x.png
## what: room, astro, robot (several may be joined with +). Not part of the game.

var _frames := 0
var _wait := 4
var _out := "/tmp/look.png"
var _lights := Lights.new()
var _cam: Camera3D
var _parts: Array = []
var _t := 0.0


func _ready() -> void:
	Shaders.setup()
	var what := G.arg("what").split("+")
	_out = G.arg("out") if G.arg("out") != "" else _out
	_wait = int(G.arg("frames")) if G.arg("frames") != "" else 4
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = _lights.fog
	add_child(env)
	_cam = Camera3D.new()
	_cam.fov = float(G.arg("fov")) if G.arg("fov") != "" else 60.0
	_cam.far = 150.0
	add_child(_cam)
	var cam := _v3(G.arg("cam"), Vector3(-11, 2.2, 13))
	var at := _v3(G.arg("at"), Vector3(0, 3, -4))
	_cam.look_at_from_position(cam, at)
	var lamp := _v3(G.arg("lamp"), cam + Vector3(0, -0.5, 0))
	_lights.lamp_dir = (at - lamp).normalized()
	_lights.point(Lights.LAMP, lamp, 18.0, Color(1.0, 0.92, 0.78), float(G.arg("lampk")) if G.arg("lampk") != "" else 1.4)
	if what.has("room"):
		var room := RoomView.new()
		add_child(room)
		room.build(World.new())
		print("room tris ", room.tris)
	for w in what:
		if has_method("_make_" + w):
			call("_make_" + w)


func _v3(s: String, d: Vector3) -> Vector3:
	if s == "":
		return d
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _process(dt: float) -> void:
	_t += dt
	_lights.time = _t
	_lights.apply()
	for p: Variant in _parts:
		if p is Callable:
			(p as Callable).call(1.0 / 60.0)
	_frames += 1
	if _frames == _wait:
		get_viewport().get_texture().get_image().save_png(_out)
		print("saved ", _out)
		get_tree().quit()
