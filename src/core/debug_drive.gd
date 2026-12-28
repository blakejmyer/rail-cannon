class_name DebugDrive
extends RefCounted
## Options for testing, from the page address or the command line. None of
## them is on unless asked for:
##   skip        go straight into the fight
##   god         she takes no damage
##   nowaves     no robots come out of the pipes
##   still       robots do not walk
##   dummy=7     put one robot 7 m in front of her (dummy=7,2 for two; cut=arm_l+leg_r to remove limbs)
##   mag=1,0     start with this many rounds loaded and spare
##   carrier     the dummies are shield carriers
##   calm        the dummies stand still and do nothing
##   off=0.58    move the dummies this far to her right (under the reticle of the right shoulder)
##   at=5,5.3,0  put her at x, z facing this many degrees left of north
##   set=vent_rate:6,walk_speed:3     tuning values for this visit only (not saved)
##   play=30-150:trig,0-999:aim     hold controls between frames of the fight
##               (trig aim reload precision sprint swap fwd back left right lookl lookr lookup lookdown)
##   shot=/tmp/a.png frames=200     desktop only: save a picture at that frame and quit
##   lines=448   keep the picture at this many lines

var skip_title := false

var _main: Node
var _god := false
var _plan: Array = []
var _frame := 0
var _shot := ""
var _shot_frame := 0
var _dummy := ""
var _on := false


func _init(main: Node) -> void:
	_main = main
	skip_title = G.arg("skip") != "" or (G.arg("shot") != "" and G.arg("title") == "")
	_god = G.arg("god") != ""
	_dummy = G.arg("dummy")
	_shot = G.arg("shot")
	_shot_frame = int(G.arg("frames")) if G.arg("frames") != "" else 120
	if G.arg("lines") != "":
		_main.view.set_height(int(G.arg("lines")))
	for part in G.arg("play").split(",", false):
		var bits := part.split(":")
		var span := bits[0].split("-")
		if bits.size() == 2 and span.size() == 2:
			_plan.append([int(span[0]), int(span[1]), bits[1]])
	_on = skip_title or _god or _dummy != "" or not _plan.is_empty() or G.arg("nowaves") != "" or G.arg("mag") != "" \
		or G.arg("still") != "" or G.arg("set") != "" or G.arg("at") != ""
	if _shot != "":
		RenderingServer.render_loop_enabled = false


func on_begin() -> void:
	if not _on:
		return
	var sim: Sim = _main.sim
	_frame = 0
	if G.arg("nowaves") != "":
		sim.waves_on = false
		sim.phase = Sim.Phase.FIGHT
	if G.arg("still") != "":
		sim.T.robot_speed = 0.0
		sim.T.robot_crawl = 0.0
		sim.T.robot_drag = 0.0
	if G.arg("mag") != "":
		var m := G.arg("mag").split(",")
		sim.mag = int(m[0])
		if m.size() > 1:
			sim.reserve = int(m[1])
		if sim.mag == 0:
			sim.wstate = Sim.Weapon.EMPTY
	for pair in G.arg("set").split(",", false):
		var kv := pair.split(":")
		if kv.size() == 2:
			sim.T.set(kv[0], float(kv[1]))
	if G.arg("at") != "":
		var a := G.arg("at").split(",")
		sim.pos = Vector3(float(a[0]), 0, float(a[1]))
		sim.hull_yaw = deg_to_rad(float(a[2])) if a.size() > 2 else 0.0
		sim.turret_yaw = sim.hull_yaw
		sim.cam_yaw = sim.hull_yaw
	if _dummy != "":
		sim.waves_on = false
		sim.phase = Sim.Phase.FIGHT
		var dists := _dummy.split(",")
		for i in dists.size():
			var r := RobotSim.new(sim, sim.next_id, 0, 0.0, "carrier" if G.arg("carrier") != "" else "scout")
			sim.next_id += 1
			var side := (i - (dists.size() - 1) * 0.5) * 2.6 + (float(G.arg("off")) if G.arg("off") != "" else 0.0)
			r.pos = sim.pos + Sim.dir_of(sim.hull_yaw) * float(dists[i]) + Sim.right_of(sim.hull_yaw) * side
			r.pos.y = 0.0
			r.yaw = sim.hull_yaw + PI
			r.st = RobotSim.St.WALK
			r.frozen = G.arg("calm") != ""
			for limb in G.arg("cut").split("+", false):
				r.has[limb] = false
			sim.robots.append(r)
			sim.wave_live = true


func drive(c: Controls) -> void:
	if not _on:
		return
	var sim: Sim = _main.sim
	_frame += 1
	if _god:
		sim.hp = sim.T.health
	for p: Array in _plan:
		if _frame < p[0] or _frame > p[1]:
			continue
		var first: bool = _frame == p[0]
		match p[2]:
			"trig": c.trigger = 1.0
			"aim": c.aim = true
			"reload": c.reload = first
			"precision": c.precision = first
			"sprint": c.sprint = first
			"swap": c.swap = first
			"fwd": c.move.y = 1.0
			"back": c.move.y = -1.0
			"left": c.move.x = -1.0
			"right": c.move.x = 1.0
			"lookl": c.look.x = -1.0
			"lookr": c.look.x = 1.0
			"lookup": c.look.y = 1.0
			"lookdown": c.look.y = -1.0


func frame() -> void:
	if _shot == "":
		return
	if _main.mode != _main.Mode.PLAY:
		_frame += 1
	# menu=TUNING opens a page of the menu shortly before the picture is taken
	if _frame == _shot_frame - 40 and G.arg("menu") != "":
		var page: int = Menu.Page[G.arg("menu")]
		if page != Menu.Page.CLEAR and page != Menu.Page.TITLE:
			_main._pause("")
		else:
			_main.mode = _main.Mode.CLEAR
			_main.hud.want_show = false
			_main.menu.stats = {"time": 83.4, "shots": 14, "multi": 2, "limbs": 3, "shields": 2}
		_main.menu.open(page)
		_main.menu._sel = int(G.arg("sel")) if G.arg("sel") != "" else 0
	if _frame >= _shot_frame - 5:
		RenderingServer.render_loop_enabled = true
	if _frame >= _shot_frame:
		var img := _main.get_viewport().get_texture().get_image()
		img.save_png(_shot)
		print("saved ", _shot, "  ", _main.view.stats())
		_main.get_tree().quit()
