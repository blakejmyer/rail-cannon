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


var sim: Sim
var ctl := Controls.new()
var astro: AstronautView


func _make_astro() -> void:
	sim = Sim.new(G.tuning, 1)
	sim.waves_on = false
	if G.arg("pos") != "":
		sim.pos = _v3(G.arg("pos"), sim.pos)
	if G.arg("yaw") != "":
		sim.hull_yaw = deg_to_rad(float(G.arg("yaw")))
		sim.turret_yaw = sim.hull_yaw
		sim.cam_yaw = sim.hull_yaw + deg_to_rad(float(G.arg("camyaw")) if G.arg("camyaw") != "" else 0.0)
	sim.phase = Sim.Phase.FIGHT
	sim.need_release = false
	sim.assist_profile = Sim.Assist.MANUAL
	if G.arg("pitch") != "":
		sim.cam_pitch = deg_to_rad(float(G.arg("pitch")))
	ctl.aim = G.arg("aim") != ""
	# trig=30 presses the trigger on that frame; reload=30 asks for a reload then
	var trig_at := int(G.arg("trig")) if G.arg("trig") != "" else -1
	var reload_at := int(G.arg("reload")) if G.arg("reload") != "" else -1
	ctl.sprint_hold = G.arg("sprint") != ""
	if G.arg("move") != "":
		var m := G.arg("move").split(",")
		ctl.move = Vector2(float(m[0]), float(m[1]))
	astro = AstronautView.new()
	add_child(astro)
	print("astro tris ", astro.tris, " cannon ", astro.cannon.tris, " step ", astro.step_length)
	_parts.append(func(dt: float) -> void:
		ctl.trigger = 1.0 if _frames == trig_at else 0.0
		ctl.reload = _frames == reload_at
		sim.advance(dt, ctl)
		for e in sim.events:
			if e["t"] == "latch":
				astro.cannon.latch()
		sim.events.clear()
		astro.sync(sim, dt)
		if G.arg("rel") != "":
			var f := Sim.dir_of(sim.hull_yaw)
			var r := Sim.right_of(sim.hull_yaw)
			var o := _v3(G.arg("rel"), Vector3(1.5, 1.2, -2.5))
			var cam := sim.pos + r * o.x + Vector3.UP * o.y + f * o.z
			var look := _v3(G.arg("relat"), Vector3(0, 1.0, 0))
			_cam.look_at_from_position(cam, sim.pos + r * look.x + Vector3.UP * look.y + f * look.z)
			_lights.lamp_dir = Sim.dir_of(sim.turret_yaw, sim.cannon_pitch * 0.5 - 0.1)
			_lights.point(Lights.LAMP, astro.lamp_world(), 17.0, Color(1.0, 0.92, 0.78), 1.4)
			if G.arg("fill") != "":
				_lights.point(Lights.SPARE, cam + Vector3(0, 0.5, 0), 9.0, Color(1, 1, 1), float(G.arg("fill"))))


func _make_robot() -> void:
	if sim == null:
		sim = Sim.new(G.tuning, 1)
		sim.waves_on = false
	var kind := "carrier" if G.arg("carrier") != "" else "scout"
	var r := RobotSim.new(sim, 1, 0, 0.0, kind)
	r.fractures = int(G.arg("cracks")) if G.arg("cracks") != "" else 0
	r.shield_open = float(G.arg("open")) if G.arg("open") != "" else 0.0
	r.pos = _v3(G.arg("rpos"), Vector3(-4, 0, 6))
	r.yaw = deg_to_rad(float(G.arg("ryaw")) if G.arg("ryaw") != "" else 0.0)
	var states := {"walk": RobotSim.St.WALK, "windup": RobotSim.St.WINDUP, "slam": RobotSim.St.SLAM, "stagger": RobotSim.St.STAGGER,
		"aim": RobotSim.St.AIM, "ram": RobotSim.St.RAM, "ramwind": RobotSim.St.RAM_WINDUP, "dead": RobotSim.St.DEAD}
	var st: String = G.arg("rst") if G.arg("rst") != "" else "walk"
	var view := RobotView.new(1, kind)
	add_child(view)
	view.crack(r.fractures)
	print("robot tris ", view.tris)
	for limb in G.arg("cut").split("+", false):
		r.has[limb] = false
		view.cut(limb)
	var t := float(G.arg("rt")) if G.arg("rt") != "" else 0.5
	_parts.append(func(dt: float) -> void:
		r.st = states[st]
		r.st_t = t
		r.alive = st != "dead"
		r.speed = 1.6 if (st == "walk" or st == "ram") else 0.0
		r.walk_dist = t * 0.95 if st == "walk" else 0.3
		view.sync(r, sim.T, dt)
		if G.arg("rlook") != "":
			var o := _v3(G.arg("rlook"), Vector3(2.5, 1.8, -4))
			_cam.look_at_from_position(r.pos + o, r.pos + Vector3(0, 1.3, 0))
			_lights.lamp_dir = (r.pos + Vector3(0, 1.3, 0) - (r.pos + o)).normalized()
			_lights.point(Lights.LAMP, r.pos + o + Vector3(0, 0.3, 0), 17.0, Color(1.0, 0.92, 0.78), 1.3))


func _v3(s: String, d: Vector3) -> Vector3:
	if s == "":
		return d
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _process(dt: float) -> void:
	# nothing is drawn until the last few frames: there is no GPU where this
	# runs. Needs --fixed-fps (look.sh passes it).
	RenderingServer.render_loop_enabled = _frames >= _wait - 5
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
